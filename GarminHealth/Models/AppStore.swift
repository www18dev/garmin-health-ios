import Foundation
import SwiftUI
import BackgroundTasks
import WidgetKit
import HealthKit

public enum AppTab: Hashable { case health, workout, device, me }

@MainActor
final class AppStore: ObservableObject {
    static let bgTaskID = "com.garmin.health.sync"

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
    /// 同步结果提示（自动消失）
    @Published var toast: String?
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
    @Published var syncDays: Int = 7 {
        didSet { UserDefaults.standard.set(syncDays, forKey: "syncDays") }
    }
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
        Set(HealthMetric.allCases.filter { !$0.garminAlreadyWrites })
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
        syncDays = UserDefaults.standard.object(forKey: "syncDays") as? Int ?? 7
        autoSyncHour = UserDefaults.standard.object(forKey: "autoSyncHour") as? Int ?? 8
        autoSyncEnabled = UserDefaults.standard.object(forKey: "autoSyncEnabled") as? Bool ?? true
        if let raw = UserDefaults.standard.stringArray(forKey: "enabledMetrics"), !raw.isEmpty {
            // 过滤掉旧版本存下的只读类型，避免再次触发崩溃
            enabledMetrics = Set(raw.compactMap(HealthMetric.init(rawValue:)).filter { $0.canWrite })
        }
        // 任何一步都不能让 App 起不来
        loadTokens()
        loadCache()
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
        // 正在同步时，直接返回（下拉刷新会立刻结束，不会报错）
        guard !isSyncing else { CrashLogger.log("SYNC: 已在同步中，跳过"); return }
        guard let client else {
            lastError = "未登录"
            return
        }
        isSyncing = true
        lastError = nil
        defer { isSyncing = false }

        CrashLogger.log("SYNC: 开始，天数=\(syncDays)")
        // 第一步就探测 HealthKit，结果立刻显示，避免崩溃时什么都看不到
        await probeHealth()
        CrashLogger.log("SYNC: probe=\(lastProbe ?? "-")")

        do {
            let days = max(1, min(syncDays, 60))
            var results: [DayData] = []
            // 逐天拉取，失败不中断
            for i in 1...days {
                let date = GarminClient.ymd(-i)
                if let d = await client.fetchDay(date) { results.append(d) }
            }
            async let vo2 = client.fetchVO2Max()
            async let acts = client.fetchActivities()
            async let devs = client.fetchDevices()
            async let name = client.fetchUserName()
            let snap = SyncSnapshot(
                pulledAt: Date(),
                days: results,
                vo2max: await vo2,
                activities: await acts,
                device: await devs.first,
                userName: await name
            )
            // 关键：拉空时不要覆盖已有数据，否则界面会变成"暂无数据"
            if snap.days.isEmpty {
                CrashLogger.log("SYNC: 拉取结果为空，保留原有数据")
                lastError = "同步失败：Garmin 未返回数据（可能被限流），请稍后重试"
                return
            }
            snapshot = snap
            saveCache(snap)
            if let fresh = await client.currentTokens { persistTokens(fresh) }
            CrashLogger.log("SYNC: 拉取完成 days=\(snap.days.count) acts=\(snap.activities.count)，准备写健康")
            await writeToHealth(snap)
            CrashLogger.log("SYNC: 写健康完成")
            flash(successMessage())
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            lastError = error.localizedDescription
            flash("同步失败：\(error.localizedDescription)")
        }
    }

    /// 单独探测 HealthKit 可用性，结果写入 lastProbe
    func probeHealth() async {
        signatureCheck = HealthKitService.embeddedEntitlements()
        #if targetEnvironment(simulator)
        lastProbe = "模拟器"
        #else
        guard HKHealthStore.isHealthDataAvailable() else {
            lastProbe = "❌ 设备不支持健康数据"
            return
        }
        let p = await HealthKitService.shared.probeEntitlement()
        lastProbe = p.ok ? "✅ \(p.detail)" : "❌ \(p.detail)"
        #endif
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

    private func writeToHealth(_ snap: SyncSnapshot) async {
        CrashLogger.log("WRITE: 进入，enabled=\(enabledMetrics.map(\.rawValue).sorted())")
        guard !enabledMetrics.isEmpty else { return }
        guard lastProbe?.hasPrefix("✅") == true else { return }

        do {
            lastProbe = "请求授权中…"
            try await HealthKitService.shared.requestAuthorization(metrics: enabledMetrics)
            lastProbe = "✅ 已授权"
        } catch {
            lastProbe = "❌ 授权失败"
            lastError = "健康授权失败：\(error.localizedDescription)"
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
            samples += snap.vo2max.compactMap { SamplePlanner.plan(vo2: $0) }
        }
        lastReport = await HealthKitService.shared.write(samples, sleep: sleeps)
    }

    /// 只写某一天（用于详情页单日补写）
    func writeOnly(day: DayData) async {
        let (s, sl) = SamplePlanner.plan(day, enabled: enabledMetrics)
        do {
            try await HealthKitService.shared.requestAuthorization(metrics: enabledMetrics)
            lastReport = await HealthKitService.shared.write(s, sleep: sl)
        } catch { lastError = error.localizedDescription }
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
    private static let service = "com.garmin.health"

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
