import Foundation

// MARK: - 令牌

struct GarminTokens: Codable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var username: String
    /// 记住成功换取令牌时用的 client_id，续期时复用
    var clientID: String?
}

enum GarminError: LocalizedError {
    case invalidCredentials
    case mfaRequired
    case tokenExchangeFailed(String)
    case notLoggedIn
    case refreshFailed
    case api(String)

    var errorDescription: String? {
        switch self {
        case .invalidCredentials: return "账号或密码错误"
        case .mfaRequired: return "该账号开启了两步验证，请在 Garmin 官网关闭后重试"
        case .tokenExchangeFailed(let m): return "换取令牌失败：\(m)"
        case .notLoggedIn: return "未登录，请先添加 Garmin 账号"
        case .refreshFailed: return "登录已过期，请重新登录"
        case .api(let m): return "接口错误：\(m)"
        }
    }
}

// MARK: - 客户端

/// Garmin 中国大陆区客户端。
///
/// Garmin 已废弃 OAuth1，现使用 DI（Device Identity）Bearer Token：
///   1. POST sso.garmin.cn/mobile/api/login  → serviceTicketId
///   2. POST diauth.garmin.cn/di-oauth2-service/oauth/token → access_token + refresh_token
///   3. 之后所有请求带 `Authorization: Bearer` 与 `DI-Backend: connectapi.garmin.cn`
actor GarminClient {
    static let domain = "garmin.cn"
    static let ssoBase = "https://sso.\(domain)"
    static let apiBase = "https://connectapi.\(domain)"
    static let diAuthURL = "https://diauth.\(domain)/di-oauth2-service/oauth/token"
    static let ssoClientID = "GCM_IOS_DARK"
    static let serviceURL = "https://mobile.integration.\(domain)/gcm/ios"
    /// 关键：grant_type 必须使用 .com 域名，写成 .cn 会返回 unsupported_grant_type
    static let grantType = "https://connectapi.garmin.com/di-oauth2-service/oauth/grant/service_ticket"
    /// 中国区可用：实测 2025Q2/2024Q4 均 401，其余按顺序回退
    static let diClientIDs = [
        "GARMIN_CONNECT_MOBILE_ANDROID_DI",
        "GARMIN_CONNECT_MOBILE_IOS_DI",
    ]

    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"

    private var tokens: GarminTokens?
    private let session: URLSession
    private var refreshing: Task<GarminTokens, Error>?

    init(tokens: GarminTokens?) {
        self.tokens = tokens
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 25
        cfg.httpCookieStorage = HTTPCookieStorage()   // 独立 cookie，避免污染
        cfg.httpShouldSetCookies = true
        self.session = URLSession(configuration: cfg)
    }

    var currentTokens: GarminTokens? { tokens }

    // MARK: 登录

    func login(username: String, password: String) async throws -> GarminTokens {
        let qs = "clientId=\(Self.ssoClientID)&service=\(Self.serviceURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? Self.serviceURL)"
        var req = URLRequest(url: URL(string: "\(Self.ssoBase)/mobile/api/login?\(qs)&locale=zh-CN")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue(Self.ssoBase, forHTTPHeaderField: "Origin")
        req.setValue("\(Self.ssoBase)/mobile/sso/zh-CN/sign-in?\(qs)", forHTTPHeaderField: "Referer")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "username": username, "password": password, "rememberMe": true,
        ])

        let (data, resp) = try await session.data(for: req)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GarminError.tokenExchangeFailed("响应解析失败 (HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0))")
        }
        let status = (obj["responseStatus"] as? [String: Any])?["type"] as? String ?? ""
        switch status {
        case "SUCCESSFUL":
            guard let ticket = obj["serviceTicketId"] as? String else {
                throw GarminError.tokenExchangeFailed("缺少 serviceTicketId")
            }
            do {
                return try await exchange(ticket: ticket, username: username)
            } catch {
                throw GarminError.tokenExchangeFailed("登录成功但换票失败：\(error.localizedDescription)")
            }
        case "INVALID_USERNAME_PASSWORD":
            throw GarminError.invalidCredentials
        case "MFA_REQUIRED":
            throw GarminError.mfaRequired
        default:
            throw GarminError.tokenExchangeFailed(status.isEmpty ? "未知状态" : status)
        }
    }

    /// percent 编码：保留 RFC3986 unreserved 字符
    private static func enc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// 调用 DI 令牌端点
    private func diTokenRequest(pairs: [(String, String)], clientID: String) async throws -> (Int, Data) {
        let body = pairs
            .map { "\(Self.enc($0.0))=\(Self.enc($0.1))" }
            .joined(separator: "&")
            .data(using: .utf8)

        var req = URLRequest(url: URL(string: Self.diAuthURL)!)
        req.httpMethod = "POST"
        let basic = Data("\(clientID):".utf8).base64EncodedString()
        req.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json,text/html;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.httpBody = body

        let (data, resp) = try await session.data(for: req)
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    /// 最近一次换票的原始响应，供 UI 展示排查
    private(set) var lastExchangeDebug: String = ""

    /// 单独暴露给 UI：调用登录并返回调试文本
    func debugLogin(username: String, password: String) async -> String {
        do { _ = try await login(username: username, password: password); return "成功" }
        catch { return lastExchangeDebug.isEmpty ? error.localizedDescription : lastExchangeDebug }
    }

    /// 用 service ticket 换 access token，逐个 client_id 尝试
    private func exchange(ticket: String, username: String) async throws -> GarminTokens {
        var lastError = ""
        for clientID in Self.diClientIDs {
            let pairs: [(String, String)] = [
                ("client_id", clientID),
                ("service_ticket", ticket),
                ("grant_type", Self.grantType),
                ("service_url", Self.serviceURL),
            ]
            let (code, data) = try await diTokenRequest(pairs: pairs, clientID: clientID)
            let raw = String(data: data, encoding: .utf8) ?? "<binary>"
            lastExchangeDebug = "[\(clientID)] HTTP \(code) → \(raw.prefix(160))"
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let at = obj["access_token"] as? String else {
                lastError = "\(clientID): HTTP \(code) \(raw.prefix(80))"
                continue
            }
            let expiresIn: Double = (obj["expires_in"] as? Double)
                ?? (obj["expires_in"] as? Int).map(Double.init)
                ?? 3600
            let t = GarminTokens(
                accessToken: at,
                refreshToken: obj["refresh_token"] as? String,
                expiresAt: Date().addingTimeInterval(expiresIn),
                username: username,
                clientID: clientID
            )
            tokens = t
            return t
        }
        throw GarminError.tokenExchangeFailed(lastError.isEmpty ? "所有 client_id 均失败" : lastError)
    }

    // MARK: 令牌续期

    private func validToken() async throws -> String {
        guard let t = tokens else { throw GarminError.notLoggedIn }
        if t.expiresAt.timeIntervalSinceNow > 300, !Self.isExpired(t.accessToken) {
            return t.accessToken
        }
        if let refreshing { return try await refreshing.value.accessToken }
        let task = Task<GarminTokens, Error> { [self] in
            guard let rt = t.refreshToken else { throw GarminError.refreshFailed }
            let cid = t.clientID ?? Self.diClientIDs[0]
            let (code, data) = try await diTokenRequest(
                pairs: [("grant_type", "refresh_token"), ("client_id", cid), ("refresh_token", rt)],
                clientID: cid
            )
            guard code == 200,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let at = obj["access_token"] as? String else {
                throw GarminError.refreshFailed
            }
            let expiresIn: Double = (obj["expires_in"] as? Double)
                ?? (obj["expires_in"] as? Int).map(Double.init)
                ?? 3600
            return GarminTokens(
                accessToken: at,
                refreshToken: obj["refresh_token"] as? String ?? rt,
                expiresAt: Date().addingTimeInterval(expiresIn),
                username: t.username,
                clientID: cid
            )
        }
        refreshing = task
        defer { refreshing = nil }
        let fresh = try await task.value
        tokens = fresh
        return fresh.accessToken
    }

    private static func isExpired(_ jwt: String) -> Bool {
        let parts = jwt.split(separator: ".")
        guard parts.count == 3 else { return false }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exp = json["exp"] as? Double else { return false }
        return exp - Date().timeIntervalSince1970 < 300
    }

    // MARK: 通用 GET

    func get<T: Decodable>(_ path: String, as type: T.Type = T.self) async throws -> T? {
        let decoder = JSONDecoder()
        let token = try await validToken()
        var req = URLRequest(url: URL(string: Self.apiBase + path)!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        // 中国区必须带这个头，否则 404
        req.setValue("connectapi.\(Self.domain)", forHTTPHeaderField: "DI-Backend")
        req.setValue("GCM-iOS-5.7.2.1", forHTTPHeaderField: "User-Agent")
        var lastCode = 0
        for attempt in 0..<3 {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            lastCode = code
            if code == 204 || data.isEmpty { return nil }
            // 429 / 5xx：指数退避重试，避免连刷时把 7 天数据全打成空
            if code == 429 || (500..<600).contains(code) {
                CrashLogger.log("API 限流/错误 \(code) \(path.prefix(50))，第 \(attempt + 1) 次重试")
                try? await Task.sleep(nanoseconds: UInt64(800_000_000 << attempt))
                continue
            }
            if !(200..<300).contains(code) {
                if code == 401 { tokens = nil }
                CrashLogger.log("API \(code) \(path.prefix(60))")
                return nil
            }
            do { return try decoder.decode(T.self, from: data) } catch {
                CrashLogger.log("解码失败 \(T.self): \(error.localizedDescription.prefix(80))")
                return nil
            }
        }
        CrashLogger.log("API 重试耗尽 \(lastCode) \(path.prefix(50))")
        return nil
    }
}
