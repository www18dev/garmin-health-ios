import Foundation
import SwiftUI
import BackgroundTasks
import WidgetKit
import HealthKit

public enum AppTab: Hashable { case health, workout, device, me }

@MainActor
final class AppStore: ObservableObject {
    static let bgTaskID = "com.healthbridge.sync"

    /// 后台任务回调时使用（由 App 启动时赋值）
    static var sharedForBackground: AppStore?

    init() {
        AppStore.sharedForBackground = self
    }

    // MARK: 状态
    @Published var tab: AppTab = .health
    @Published var showLogin = false
    @Published var snapshot: SyncSnapshot?
    @Published var isSyncing = false
    @Published var lastError: String?
    /// HealthKit 探测结果，显示在设备页
    @Published var lastProbe: String?
    /// 完整诊断结果，便于区分动态容器、被拒绝和签名问题
    @Published var healthDiagnostic: HealthKitDiagnostic?
    /// 同步结果提示（自动消失）
    @Published var toast: String?
    /// 同步前先清空本 App 写入的旧数据
    @Published var clearBeforeSync: Bool = false {
        didSet { UserDefaults.standard.set(clearBeforeSync, forKey: "clearBeforeSync") }
    }
    /// 正在清除
    @Published var isClearing = false
    /// 运行时读取自身签名的结果
    @Published var signatureCheck: String?
    @Published var lastReport: WriteReport?
    @Published var loggedIn = false
    @Published var username: String?

    /// 每一项写入 HealthKit 的独立开关
    @Published var enabledMetrics: Set<HealthMetric> = AppStore.defaultMetrics {
        didSet { savePrefs() }
    }
    /// 同步天数（回溯）
    /// 同步时间范围
    enum SyncRange: String, CaseIterable, Identifiable {
        case last7, last30, last90, last365, all

        var id: String { rawValue }

        var label: String {
            switch self {
            case .last7: return "最近 7 天"
            case .last30: return "最近 30 天"
            case .last90: return "最近 90 天"
            case .last365: return "最近 1 年"
            case .all: return "全部历史"
            }
        }

        var subtitle: String {
            switch self {
            case .last7: return "最快，日常推荐"
            case .last30: return "约 1 分钟"
            case .last90: return "约 3 分钟"
            case .last365: return "约 15 分钟"
            case .all: return "约 15 分钟（约 1 年数据）"
            }
        }

        /// 返回要拉取的天偏移量（负数）
        func dayOffsets() -> [Int] {
            switch self {
            case .last7: return Array(0..<7).map { -($0 + 1) }
            case .last30: return Array(0..<30).map { -($0 + 1) }
            case .last90: return Array(0..<90).map { -($0 + 1) }
            case .last365: return Array(0..<365).map { -($0 + 1) }
            case .all: return Array(0..<400).map { -($0 + 1) }
            }
        }
    }

    @Published var syncRange: SyncRange = .last7 {
        didSet { UserDefaults.standard.set(syncRange.rawValue, forKey: "syncRange") }
    }
    /// 同步进度（"12/90"）
    @Published var syncProgress: String?
    /// 已从云端取过的日期，避免重复请求
    private var hydratedDays: Set<String> = []

    @Published var autoSyncHour: Int = 8 {
        didSet { UserDefaults.standard.set(autoSyncHour, forKey: "autoSyncHour") }
    }
    @Published var autoSyncEnabled: Bool = true {
        didSet { savePrefs() }
    }

    private var client: GarminClient?
    private let cacheKey = "snapshot.json"
    private let tokenKey = "garmin.tokens"

    /// Garmin 已写入的默认关闭，避免重复
    static var defaultMetrics: Set<HealthMetric> {
        Set(HealthMetric.allCases.filter { !$0.upstreamAlreadyWrites })
    }

    // MARK: 后台任务

    /// 必须在 App 启动完成前调用（放在 App.init 里）
    static func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: bgTaskID, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false); return
            }
            Task { @MainActor in
                let store = AppStore.sharedForBackground
                refresh.expirationHandler = { refresh.setTaskCompleted(success: false) }
                if let store {
                    await store.sync()
                    store.scheduleBackgroundSync()
                }
                refresh.setTaskCompleted(success: true)
            }
        }
    }

    // MARK: 启动
    func bootstrap() async {
        if let r = UserDefaults.standard.string(forKey: "syncRange"),
           let range = SyncRange(rawValue: r) {
            syncRange = range
        }
        autoSyncHour = UserDefaults.standard.object(forKey: "autoSyncHour") as? Int ?? 8
        autoSyncEnabled = UserDefaults.standard.object(forKey: "autoSyncEnabled") as? Bool ?? true
        clearBeforeSync = UserDefaults.standard.bool(forKey: "clearBeforeSync")
        if let raw = UserDefaults.standard.stringArray(forKey: "enabledMetrics"), !raw.isEmpty {
            // 过滤掉旧版本存下的只读类型，避免再次触发崩溃
            enabledMetrics = Set(raw.compactMap(HealthMetric.init(rawValue:)))
        }
        // 任何一步都不能让 App 起不来
        loadTokens()
        loadCache()
        hydratedDays = Set(snapshot?.days.map(\.date) ?? [])
        // 启动即探测，界面上随时能看到签名状态
        await probeHealth()
        // 首次启动不自动拉数据，避免一进来就崩溃且无从救援
        if !loggedIn { showLogin = true }
    }

    // MARK: 令牌持久化（存 Keychain）
    private func loadTokens() {
        guard let data = Keychain.read(tokenKey),
              let t = try? JSONDecoder().decode(GarminTokens.self, from: data) else { return }
        client = GarminClient(tokens: t)
        loggedIn = true
        username = t.username
    }

    private func persistTokens(_ t: GarminTokens) {
        if let data = try? JSONEncoder().encode(t) { Keychain.write(data, account: tokenKey) }
        client = GarminClient(tokens: t)
        loggedIn = true
        username = t.username
    }

    func logout() {
        Keychain.delete(tokenKey)
        client = nil
        loggedIn = false
        username = nil
        snapshot = nil
        UserDefaults.standard.removeObject(forKey: cacheKey)
    }

    // MARK: 登录
    func login(username: String, password: String) async throws {
        let c = client ?? GarminClient(tokens: nil)
        let t = try await c.login(username: username, password: password)
        persistTokens(t)
        client = c
        showLogin = false
        await sync()
    }

    // MARK: 同步
    func sync() async {
        guard !isSyncing else { CrashLogger.log("SYNC: 已在同步中，跳过"); return }
        guard let client else { lastError = "未登录"; return }

        isSyncing = true
        lastError = nil
        syncProgress = nil
        defer { isSyncing = false; syncProgress = nil }

        await probeHealth()
        CrashLogger.log("SYNC: 开始，范围=\(syncRange.label) probe=\(lastProbe ?? "-")")

        do {
            let days = syncRange.dayOffsets()
            CrashLogger.log("SYNC: 计划拉取 \(days.count) 天")

            var results: [DayData] = []
            var done = 0
            for off in days {
                let date = GarminClient.ymd(off)
                // 已同步过且已有缓存就直接复用，避免重复请求
                if let cached = snapshot?.days.first(where: { $0.date == date }),
                   hydratedDays.contains(date) {
                    results.append(cached)
                } else if let d = await client.fetchDay(date) {
                    results.append(d)
                }
                done += 1
                if done % 5 == 0 || done == days.count {
                    syncProgress = "\(done)/\(days.count)"
                }
                // 每 20 天落盘一次，长任务中断也不丢
                if results.count % 20 == 0, !results.isEmpty {
                    persistPartial(results)
                }
            }

            async let vo2 = client.fetchVO2Max(days: 365)
            async let acts = client.fetchActivities(limit: 50)
            async let devs = client.fetchDevices()
            async let name = client.fetchUserName()

            let snap = SyncSnapshot(
                pulledAt: Date(),
                days: results.sorted { $0.date > $1.date },
                vo2max: await vo2,
                activities: await acts,
                device: await devs.first,
                userName: await name
            )

            guard !snap.days.isEmpty else {
                CrashLogger.log("SYNC: 拉取为空，保留原有数据")
                lastError = "同步失败：未返回数据（可能被限流），请稍后重试"
                flash("同步失败，可能被限流")
                return
            }

            snapshot = snap
            saveCache(snap)
            hydratedDays = Set(snap.days.map(\.date))
            if let fresh = await client.currentTokens { persistTokens(fresh) }

            if clearBeforeSync {
                CrashLogger.log("SYNC: 清除旧数据后重新写入")
                let r = await HealthKitService.shared.deleteAllEnabled(enabledMetrics)
                CrashLogger.log("SYNC: 已清除 \(r.deleted) 条")
            }
            await writeToHealth(snap)
            CrashLogger.log("SYNC: 完成")
            flash(successMessage())
        } catch {
            lastError = error.localizedDescription
            flash("同步失败：\(error.localizedDescription)")
        }
    }

    /// 长任务中途落盘
    private func persistPartial(_ days: [DayData]) {
        guard let old = snapshot else { return }
        let snap = SyncSnapshot(pulledAt: Date(), days: days.sorted { $0.date > $1.date },
                                vo2max: old.vo2max, activities: old.activities,
                                device: old.device, userName: old.userName)
        snapshot = snap
        saveCache(snap)
        hydratedDays = Set(days.map(\.date))
    }

    /// 手动清除本 App 写入的全部健康数据
    func clearAllWritten() async {
        guard !isClearing else { return }
        isClearing = true
        defer { isClearing = false }
        do {
            try await HealthKitService.shared.requestAuthorization(metrics: enabledMetrics)
        } catch {
            let message = HealthKitService.describeAuthorizationError(error)
            lastError = message.detail
            flash("清除失败：\(message.title)")
            return
        }
        let r = await HealthKitService.shared.deleteAllEnabled(enabledMetrics)
        if r.errors.isEmpty {
            flash("已清除 \(r.deleted) 条数据")
        } else {
            flash("清除 \(r.deleted) 条，\(r.errors.count) 项失败")
        }
    }

    /// 弹出提示，2.5 秒后自动消失
    func flash(_ msg: String) {
        toast = msg
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if toast == msg { toast = nil }
        }
    }

    private func successMessage() -> String {
        guard let r = lastReport else { return "同步完成" }
        let saved = r.saved.values.reduce(0, +)
        let items = r.saved.count
        return "同步完成 · 写入 \(saved) 条 / \(items) 类"
    }

    /// 探测 HealthKit 可用性，结果写入设备页。
    func probeHealth() async {
        let d = await HealthKitService.shared.diagnose()
        healthDiagnostic = d
        signatureCheck = "\(d.declaration) · Bundle ID \(d.runtimeBundleID)"
        let prefix = d.level == .good ? "✅" : (d.level == .warning ? "⚠️" : "❌")
        lastProbe = "\(prefix) \(d.title) · \(d.authorization)"
        CrashLogger.log("HK: diagnose level=\(d.level.rawValue) install=\(d.installation) bundle=\(d.runtimeBundleID) auth=\(d.authorization)")
    }

    /// 请求授权后重新诊断，避免授权页返回后仍显示旧状态。
    func requestHealthAuthorization() async {
        guard !enabledMetrics.isEmpty else {
            lastError = "请至少开启一个写入项目"
            return
        }
        do {
            lastProbe = "请求授权中…"
            try await HealthKitService.shared.requestAuthorization(metrics: enabledMetrics)
            await probeHealth()
        } catch {
            let message = HealthKitService.describeAuthorizationError(error)
            lastProbe = "❌ \(message.title)"
            lastError = message.detail
            CrashLogger.log("HK: 授权失败 \(message.detail)")
        }
    }

    private func writeToHealth(_ snap: SyncSnapshot) async {
        CrashLogger.log("WRITE: 进入，enabled=\(enabledMetrics.map(\.rawValue).sorted())")
        guard !enabledMetrics.isEmpty else { return }
        guard lastProbe?.hasPrefix("✅") == true else { return }

        do {
            lastProbe = "请求授权中…"
            try await HealthKitService.shared.requestAuthorization(metrics: enabledMetrics)
            await probeHealth()
            if healthDiagnostic?.level == .error { return }
        } catch {
            let message = HealthKitService.describeAuthorizationError(error)
            lastProbe = "❌ \(message.title)"
            lastError = message.detail
            CrashLogger.log("HK: 授权失败 \(message.detail)")
            return
        }
        var samples: [PendingSample] = []
        var sleeps: [PendingSleep] = []
        for day in snap.days {
            let (s, sl) = SamplePlanner.plan(day, enabled: enabledMetrics)
            samples += s
            sleeps += sl
        }
        if enabledMetrics.contains(.vo2max) {
            let planned = snap.vo2max.compactMap { SamplePlanner.plan(vo2: $0) }
            CrashLogger.log("WRITE: VO₂max 原始 \(snap.vo2max.count) 条，可写入 \(planned.count) 条")
            if snap.vo2max.isEmpty {
                CrashLogger.log("WRITE: VO₂max 列表为空（接口可能无数据）")
            }
            samples += planned
        }
        lastReport = await HealthKitService.shared.write(samples, sleep: sleeps)
    }

    /// 只写某一天（用于详情页单日补写）
    func writeOnly(day: DayData) async {
        let (s, sl) = SamplePlanner.plan(day, enabled: enabledMetrics)
        do {
            try await HealthKitService.shared.requestAuthorization(metrics: enabledMetrics)
            lastReport = await HealthKitService.shared.write(s, sleep: sl)
        } catch {
            let message = HealthKitService.describeAuthorizationError(error)
            lastError = message.detail
            CrashLogger.log("HK: 单日补写授权失败 \(message.detail)")
        }
    }

    // MARK: 后台任务
    func scheduleBackgroundSync() {
        let req = BGAppRefreshTaskRequest(identifier: Self.bgTaskID)
        var comps = DateComponents()
        comps.hour = autoSyncHour
        comps.minute = 0
        req.earliestBeginDate = Calendar.current.nextDate(after: Date(), matching: comps,
                                                          matchingPolicy: .nextTime) ?? Date().addingTimeInterval(3600)
        try? BGTaskScheduler.shared.submit(req)
    }

    // MARK: 偏好与缓存
    private func savePrefs() {
        UserDefaults.standard.set(enabledMetrics.map(\.rawValue), forKey: "enabledMetrics")
        if autoSyncEnabled { scheduleBackgroundSync() }
    }

    private func saveCache(_ s: SyncSnapshot) {
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }

    private func loadCache() {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return }
        snapshot = try? JSONDecoder().decode(SyncSnapshot.self, from: data)
    }

    // MARK: 派生
    var today: DayData? { snapshot?.days.first }
    var week: [DayData] { Array((snapshot?.days ?? []).prefix(7)).reversed() }
}

// MARK: - Keychain

enum Keychain {
    private static let service = "com.healthbridge.app"

    static func write(_ data: Data, account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func read(_ account: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    static func delete(_ account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}
