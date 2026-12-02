import Foundation

// MARK: - 令牌

struct GarminTokens: Codable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var username: String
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
    /// 中国区只有这个 client_id 有效（2025Q2 / 2024Q4 均不可用）
    static let diClientID = "GARMIN_CONNECT_MOBILE_ANDROID_DI"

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
            return try await exchange(ticket: ticket, username: username)
        case "INVALID_USERNAME_PASSWORD":
            throw GarminError.invalidCredentials
        case "MFA_REQUIRED":
            throw GarminError.mfaRequired
        default:
            throw GarminError.tokenExchangeFailed(status.isEmpty ? "未知状态" : status)
        }
    }

    private func exchange(ticket: String, username: String) async throws -> GarminTokens {
        var form = URLComponents()
        form.queryItems = [
            .init(name: "client_id", value: Self.diClientID),
            .init(name: "service_ticket", value: ticket),
            .init(name: "grant_type", value: Self.grantType),
            .init(name: "service_url", value: Self.serviceURL),
        ]
        let body = (form.percentEncodedQuery ?? "").data(using: .utf8)

        var req = URLRequest(url: URL(string: Self.diAuthURL)!)
        req.httpMethod = "POST"
        // Basic 认证：base64("client_id:")
        let basic = Data("\(Self.diClientID):".utf8).base64EncodedString()
        req.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json,text/html;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.httpBody = body

        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let at = json["access_token"] as? String else {
            throw GarminError.tokenExchangeFailed("HTTP \(code) \(String(data: data, encoding: .utf8)?.prefix(120) ?? "")")
        }
        let expiresIn = json["expires_in"] as? Double ?? 3600
        let t = GarminTokens(
            accessToken: at,
            refreshToken: json["refresh_token"] as? String,
            expiresAt: Date().addingTimeInterval(expiresIn),
            username: username
        )
        tokens = t
        return t
    }

    // MARK: 令牌续期

    private func validToken() async throws -> String {
        guard let t = tokens else { throw GarminError.notLoggedIn }
        if t.expiresAt.timeIntervalSinceNow > 300, !Self.isExpired(t.accessToken) {
            return t.accessToken
        }
        if let refreshing { return try await refreshing.value.accessToken }
        let task = Task<GarminTokens, Error> { [session] in
            guard let rt = t.refreshToken else { throw GarminError.refreshFailed }
            var form = URLComponents()
            form.queryItems = [
                .init(name: "grant_type", value: "refresh_token"),
                .init(name: "client_id", value: Self.diClientID),
                .init(name: "refresh_token", value: rt),
            ]
            var req = URLRequest(url: URL(string: Self.diAuthURL)!)
            req.httpMethod = "POST"
            let basic = Data("\(Self.diClientID):".utf8).base64EncodedString()
            req.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            req.httpBody = (form.percentEncodedQuery ?? "").data(using: .utf8)
            let (data, resp) = try await session.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let at = json["access_token"] as? String else {
                throw GarminError.refreshFailed
            }
            let expiresIn = json["expires_in"] as? Double ?? 3600
            return GarminTokens(
                accessToken: at,
                refreshToken: json["refresh_token"] as? String ?? rt,
                expiresAt: Date().addingTimeInterval(expiresIn),
                username: t.username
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
        let token = try await validToken()
        var req = URLRequest(url: URL(string: Self.apiBase + path)!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        // 中国区必须带这个头，否则 404
        req.setValue("connectapi.\(Self.domain)", forHTTPHeaderField: "DI-Backend")
        req.setValue("GCM-iOS-5.7.2.1", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 204 || data.isEmpty { return nil }
        guard (200..<300).contains(code) else {
            if code == 401 { tokens = nil }
            return nil
        }
        let decoder = JSONDecoder()
        do { return try decoder.decode(T.self, from: data) } catch {
            return nil
        }
    }
}
