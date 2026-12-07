import Foundation
import Security
import HealthKit

// MARK: - 可写入指标（每项独立开关）

public enum HealthMetric: String, CaseIterable, Codable, Identifiable {
    case hrv, restingHR, heartRate, vo2max, respiratoryRate, oxygenSaturation, sleep,
         steps, activeEnergy, basalEnergy, distance, flightsClimbed, bodyTemperature

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .hrv: return "HRV (SDNN)"
        case .restingHR: return "静息心率"
        case .heartRate: return "心率明细"
        case .vo2max: return "VO₂max"
        case .respiratoryRate: return "呼吸率"
        case .oxygenSaturation: return "血氧"
        case .sleep: return "睡眠分期"
        case .steps: return "步数"
        case .activeEnergy: return "活动能量"
        case .basalEnergy: return "静息能量"
        case .distance: return "步行/跑步距离"
        case .flightsClimbed: return "爬楼层数"
        case .bodyTemperature: return "体温"
        }
    }

    /// 设备页使用的统一 SF Symbol 和强调色。
    public var symbol: String {
        switch self {
        case .hrv: return "waveform.path.ecg"
        case .restingHR, .heartRate: return "heart.fill"
        case .vo2max: return "figure.run.circle"
        case .respiratoryRate: return "lungs.fill"
        case .oxygenSaturation: return "drop.fill"
        case .sleep: return "moon.zzz.fill"
        case .steps: return "figure.walk"
        case .activeEnergy: return "flame.fill"
        case .basalEnergy: return "bolt.fill"
        case .distance: return "location.north.line"
        case .flightsClimbed: return "arrow.up.to.line.compact"
        case .bodyTemperature: return "thermometer.medium"
        }
    }

    public var tintHex: UInt32 {
        switch self {
        case .hrv: return 0xA87BFF
        case .restingHR, .heartRate: return 0xFF5B4D
        case .vo2max: return 0xFF70B1
        case .respiratoryRate: return 0x5BA7FF
        case .oxygenSaturation: return 0x3FD6D0
        case .sleep: return 0xA87BFF
        case .steps: return 0x3FD6D0
        case .activeEnergy: return 0xFFC15A
        case .basalEnergy: return 0xFFC15A
        case .distance: return 0x5BA7FF
        case .flightsClimbed: return 0x42D98A
        case .bodyTemperature: return 0xFF70B1
        }
    }

    /// 佳明 App 是否已经写入过健康 —— 已写入的默认关闭，避免重复
    public var upstreamAlreadyWrites: Bool {
        switch self {
        case .respiratoryRate, .oxygenSaturation, .restingHR: return true
        default: return false
        }
    }

    public var detail: String {
        switch self {
        case .hrv: return "官方 App 完全不写，缺口最大"
        case .heartRate: return "每日约 700 个采样"
        case .vo2max: return "跑步体能有氧能力"
        case .sleep: return "深睡 / 浅睡 / REM / 清醒"
        case .respiratoryRate, .oxygenSaturation: return "官方已写入，可选覆盖"
        case .restingHR: return "官方仅零星写入"
        default: return ""
        }
    }

    var quantityType: HKQuantityType? {
        switch self {
        case .hrv: return HKQuantityType(.heartRateVariabilitySDNN)
        case .restingHR: return HKQuantityType(.restingHeartRate)
        case .heartRate: return HKQuantityType(.heartRate)
        case .vo2max: return HKQuantityType(.vo2Max)
        case .respiratoryRate: return HKQuantityType(.respiratoryRate)
        case .oxygenSaturation: return HKQuantityType(.oxygenSaturation)
        case .steps: return HKQuantityType(.stepCount)
        case .activeEnergy: return HKQuantityType(.activeEnergyBurned)
        case .basalEnergy: return HKQuantityType(.basalEnergyBurned)
        case .distance: return HKQuantityType(.distanceWalkingRunning)
        case .flightsClimbed: return HKQuantityType(.flightsClimbed)
        case .bodyTemperature: return HKQuantityType(.bodyTemperature)
        case .sleep: return nil
        }
    }

    var unit: HKUnit {
        switch self {
        case .hrv: return .secondUnit(with: .milli)
        case .restingHR, .heartRate: return .count().unitDivided(by: .minute())
        case .vo2max: return HKUnit(from: "ml/(kg*min)")
        case .respiratoryRate: return .count().unitDivided(by: .minute())
        case .oxygenSaturation: return .percent()
        case .steps, .flightsClimbed: return .count()
        case .activeEnergy, .basalEnergy: return .kilocalorie()
        case .distance: return .meter()
        case .bodyTemperature: return .degreeCelsius()
        default: return .count()
        }
    }
}

// MARK: - 待写入样本

public struct PendingSample {
    public let metric: HealthMetric
    public let start: Date
    public let end: Date
    public let value: Double
}

public struct PendingSleep {
    public let start: Date
    public let end: Date
    public let stage: SleepStage
}

public struct WriteReport {
    public var saved: [HealthMetric: Int] = [:]
    public var skipped: [HealthMetric: Int] = [:]
    public var errors: [String] = []
    public var denied: [HealthMetric] = []
}

/// HealthKit 诊断等级。包内声明存在，不等于当前运行进程可以使用 HealthKit。
public enum HealthDiagnosticLevel: String, Sendable {
    case good, warning, error
}

/// 设备页使用的 HealthKit 诊断结果。
public struct HealthKitDiagnostic: Sendable {
    public let level: HealthDiagnosticLevel
    public let title: String
    public let detail: String
    public let recommendation: String
    public let runtimeBundleID: String
    public let executable: String
    public let installation: String
    public let declaration: String
    public let authorization: String
    public let likelyContainer: Bool
    public let canRequestAuthorization: Bool

    public var icon: String {
        switch level {
        case .good: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    public var copyText: String {
        """
        HealthBridge HealthKit 诊断
        结果：\(title)
        说明：\(detail)
        建议：\(recommendation)
        安装环境：\(installation)
        Bundle ID：\(runtimeBundleID)
        可执行文件：\(executable)
        包内声明：\(declaration)
        授权状态：\(authorization)
        """
    }
}

// MARK: - HealthKit 服务

actor HealthKitService {
    static let shared = HealthKitService()
    private var _store: HKHealthStore?
    private var store: HKHealthStore {
        if let s = _store { return s }
        let s = HKHealthStore()
        _store = s
        return s
    }
    /// 这个值只能表示设备支持 HealthKit，不能冒充签名检查结果。
    static func hasHealthKitEntitlement() -> Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    /// 仅用于显示包内是否编译了 HealthKit 声明；运行时是否有效由 diagnose() 判断。
    static func embeddedEntitlements() -> String {
        guard let url = Bundle.main.executableURL,
              let data = try? Data(contentsOf: url) else {
            return "❌ 无法读取应用二进制"
        }
        let hasTemplate = data.range(of: Data("com.apple.developer.healthkit".utf8)) != nil
        return hasTemplate ? "包内含 HealthKit 声明" : "包内没有 HealthKit 声明"
    }

    /// 识别动态容器、扩展宿主或普通独立安装。
    private static func installationInfo() -> (name: String, likelyContainer: Bool, executable: String) {
        let bundle = Bundle.main
        let executable = bundle.executableURL?.path ?? "?"
        let bundlePath = bundle.bundleURL.path
        let runtimeID = bundle.bundleIdentifier ?? "?"
        let lower = (bundlePath + " " + executable + " " + runtimeID).lowercased()
        if lower.contains("livecontainer") || lower.contains("dynamiccow") {
            return ("动态容器（LiveContainer/DynamicCow）", true, executable)
        }
        // 动态加载时路径不一定包含 LiveContainer，但宿主 Bundle ID 往往会暴露出来。
        if runtimeID != "com.healthbridge.app" && runtimeID != "?" {
            return ("运行时身份不是 HealthBridge（可能是容器宿主）", true, executable)
        }
        if lower.contains("altstore") || lower.contains("sidestore") {
            return ("重签安装（AltStore/SideStore）", false, executable)
        }
        return ("独立安装", false, executable)
    }

    /// 把系统错误转换成用户能执行的提示，并保留原始错误用于日志。
    static func describeAuthorizationError(_ error: Error) -> (title: String, detail: String) {
        let ns = error as NSError
        let raw = ns.localizedDescription.isEmpty ? "未知系统错误" : ns.localizedDescription
        let lower = raw.lowercased()
        let isDenied = lower.contains("denied") || raw.contains("拒绝") || raw.contains("禁止")
        let isCancel = lower.contains("cancel") || raw.contains("取消")
        if isDenied {
            return ("健康权限被拒绝", "系统拒绝了写入权限：\(raw)。请到 设置 → 隐私与安全性 → 健康 → HealthBridge 中打开相应项目。")
        }
        if isCancel {
            return ("健康授权未完成", "授权面板被取消或系统没有完成回调：\(raw)。请重新检测后再请求一次。")
        }
        return ("健康授权失败", "系统返回：\(raw)。如果当前通过 LiveContainer 运行，请改为直接签名安装；如果是普通安装，请查看运行日志。")
    }

    /// 生成可直接显示给用户的诊断结果。不会把“包内有字符串”当成真实签名通过。
    func diagnose() -> HealthKitDiagnostic {
        let info = Self.installationInfo()
        let declaration = Self.embeddedEntitlements()
        let runtimeID = Bundle.main.bundleIdentifier ?? "?"
        guard HKHealthStore.isHealthDataAvailable() else {
            return HealthKitDiagnostic(level: .error, title: "设备不支持 HealthKit",
                                       detail: "当前系统没有可用的健康数据服务。",
                                       recommendation: "请在支持 HealthKit 的 iPhone 上运行。",
                                       runtimeBundleID: runtimeID, executable: info.executable,
                                       installation: info.name, declaration: declaration,
                                       authorization: "不可用", likelyContainer: info.likelyContainer,
                                       canRequestAuthorization: false)
        }

        guard let type = HKObjectType.quantityType(forIdentifier: .heartRate) else {
            return HealthKitDiagnostic(level: .error, title: "无法创建 HealthKit 类型",
                                       detail: "运行时没有得到心率类型，通常表示签名或容器环境不完整。",
                                       recommendation: "删除当前 App，并用普通签名方式重新安装；不要通过 LiveContainer 运行。",
                                       runtimeBundleID: runtimeID, executable: info.executable,
                                       installation: info.name, declaration: declaration,
                                       authorization: "无法读取", likelyContainer: info.likelyContainer,
                                       canRequestAuthorization: false)
        }
        let status = store.authorizationStatus(for: type)
        let statusText: String
        switch status {
        case .notDetermined: statusText = "未决定"
        case .sharingDenied: statusText = "已拒绝"
        case .sharingAuthorized: statusText = "已授权"
        @unknown default: statusText = "未知"
        }

        if info.likelyContainer {
            return HealthKitDiagnostic(level: .error, title: "当前运行在动态容器中",
                                       detail: "HealthKit 授权绑定的是容器宿主身份，不能稳定绑定 HealthBridge。静态包内声明仍可能存在，所以不能仅凭“含 HealthKit 声明”判断可用。",
                                       recommendation: "退出 LiveContainer，使用 SideStore/AltStore 或企业签名直接安装 HealthBridge。",
                                       runtimeBundleID: runtimeID, executable: info.executable,
                                       installation: info.name, declaration: declaration,
                                       authorization: "系统状态：\(statusText)", likelyContainer: true,
                                       canRequestAuthorization: false)
        }

        if status == .sharingDenied {
            return HealthKitDiagnostic(level: .warning, title: "健康写入权限已拒绝",
                                       detail: "系统记录的心率写入状态为“已拒绝”。重新请求不会强制弹出授权页。",
                                       recommendation: "打开 设置 → 隐私与安全性 → 健康 → HealthBridge，打开需要写入的项目。",
                                       runtimeBundleID: runtimeID, executable: info.executable,
                                       installation: info.name, declaration: declaration,
                                       authorization: "心率：\(statusText)", likelyContainer: false,
                                       canRequestAuthorization: true)
        }

        let title = status == .sharingAuthorized ? "HealthKit 可用" : "等待健康授权"
        let level: HealthDiagnosticLevel = status == .sharingAuthorized ? .good : .warning
        let detail = status == .sharingAuthorized
            ? "系统允许当前 App 请求 HealthKit 写入权限。"
            : "当前 App 身份有效，但还没有完成写入授权。"
        let recommendation = status == .sharingAuthorized
            ? "可以请求授权并开始同步。"
            : "点击“请求健康授权”，在系统弹窗中允许需要写入的项目。"
        return HealthKitDiagnostic(level: level, title: title, detail: detail,
                                   recommendation: recommendation, runtimeBundleID: runtimeID,
                                   executable: info.executable, installation: info.name,
                                   declaration: declaration, authorization: "心率：\(statusText)",
                                   likelyContainer: false, canRequestAuthorization: true)
    }

    /// 诊断用：保留旧接口，供启动和日志调用。
    func probeEntitlement() -> (ok: Bool, detail: String) {
        let d = diagnose()
        return (d.level != .error, "\(d.title)：\(d.authorization)")
    }

    /// 写权限 + workaround：必须同时请求读权限才能拿到写权限
    func requestAuthorization(metrics: Set<HealthMetric>) async throws {
        CrashLogger.log("HK: requestAuthorization 开始，指标数=\(metrics.count)")
        guard HKHealthStore.isHealthDataAvailable() else {
            throw NSError(domain: "HK", code: 1, userInfo: [NSLocalizedDescriptionKey: "此设备不支持健康数据"])
        }
        var write: Set<HKSampleType> = []
        var read: Set<HKObjectType> = []
        for m in metrics {
            if let q = m.quantityType {
                write.insert(q)
                read.insert(q)
            }
            if m == .sleep, let s = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) {
                write.insert(s)
                read.insert(s)
            }

        }
        CrashLogger.log("HK: 待授权 write=\(write.count) read=\(read.count)")
        guard !write.isEmpty else { return }

        // 必须用回调版本：async 重载在某些系统版本上不会回调，导致卡死或崩溃
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            CrashLogger.log("HK: 调用系统授权面板")
            store.requestAuthorization(toShare: write, read: read) { ok, error in
                CrashLogger.log("HK: 授权回调 ok=\(ok) err=\(error?.localizedDescription ?? "nil")")
                if let error {
                    cont.resume(throwing: error)
                } else if ok {
                    cont.resume()
                } else {
                    cont.resume(throwing: NSError(domain: "HK", code: 3, userInfo: [
                        NSLocalizedDescriptionKey: "健康授权被拒绝或在后台被取消"
                    ]))
                }
            }
        }
    }

    func authorizationStatus(for m: HealthMetric) -> HKAuthorizationStatus {
        guard let t = m.quantityType else { return .sharingAuthorized }
        return store.authorizationStatus(for: t)
    }

    /// 写入前先查重：同类型、同时间、同值视为已存在
    func write(_ samples: [PendingSample], sleep: [PendingSleep] = []) async -> WriteReport {
        CrashLogger.log("HK: write 开始 samples=\(samples.count) sleep=\(sleep.count)")
        var report = WriteReport()
        // 不能因为个别类型抛异常让整个 UI 崩掉
        await performWrite(&report, samples: samples, sleep: sleep)
        CrashLogger.log("HK: write 结束 saved=\(report.saved) skipped=\(report.skipped) denied=\(report.denied)")
        return report
    }

    private func performWrite(_ report: inout WriteReport, samples: [PendingSample], sleep: [PendingSleep]) async {

        let grouped = Dictionary(grouping: samples, by: { $0.metric })
        CrashLogger.log("HK: 分组=\(grouped.map { "\($0.key.rawValue):\($0.value.count)" }.joined(separator: ","))")
        for (metric, list) in grouped {
            guard let type = metric.quantityType else { continue }
            if store.authorizationStatus(for: type) == .sharingDenied {
                report.denied.append(metric)
                continue
            }
            var toSave: [HKQuantitySample] = []
            for s in list {
                let q = HKQuantity(unit: metric.unit, doubleValue: s.value)
                toSave.append(HKQuantitySample(type: type, quantity: q, start: s.start, end: s.end,
                                               metadata: [HKMetadataKeyExternalUUID: "garmin-\(metric.rawValue)-\(Int(s.start.timeIntervalSince1970))-\(Int(s.value * 10))"]))
            }
            if toSave.isEmpty { continue }

            // 按天批量查重：一次查询取回整天已有样本，避免逐条查询
            let existing = await existingKeys(for: type, unit: metric.unit, in: list)
            if !existing.isEmpty {
                let before = toSave.count
                toSave = toSave.filter {
                    guard let q = $0 as? HKQuantitySample else { return true }
                    return !existing.contains(Self.dupKey($0.startDate, q.quantity.doubleValue(for: metric.unit)))
                }
                let removed = before - toSave.count
                if removed > 0 { report.skipped[metric, default: 0] += removed }
                CrashLogger.log("HK: \(metric.rawValue) 已存在 \(removed) 条，跳过")
                if toSave.isEmpty { continue }
            }

            // 分批写入，单条失败不中断整批
            for chunk in toSave.chunked(into: 400) {
                do {
                    try await store.save(chunk)
                    report.saved[metric, default: 0] += chunk.count
                } catch {
                    // 逐条重试，跳过问题样本（多半是与其他来源时间重叠）
                    var okCount = 0
                    for one in chunk {
                        do {
                            try await store.save([one])
                            okCount += 1
                        } catch {
                            report.skipped[metric, default: 0] += 1
                        }
                    }
                    report.saved[metric, default: 0] += okCount
                }
            }
        }

        if !sleep.isEmpty, let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) {
            if store.authorizationStatus(for: sleepType) == .sharingDenied {
                report.denied.append(.sleep)
            } else {
                var objs: [HKCategorySample] = []
                // 先排序并去掉重叠：HealthKit 拒绝时间区间重叠的样本
                let cleaned = Self.normalizeSleep(sleep)
                for s in cleaned {
                    let v: HKCategoryValueSleepAnalysis
                    switch s.stage {
                    case .awake: v = .awake
                    case .light: v = .asleepCore      // iOS 16+ 三分期；旧系统退化为 asleepUnspecified
                    case .deep: v = .asleepDeep
                    case .rem: v = .asleepREM
                    }
                    objs.append(HKCategorySample(type: sleepType, value: v.rawValue, start: s.start, end: s.end))
                }
                // 睡眠也按天查重
                if let f = cleaned.first?.start, let l = cleaned.last?.end {
                    let p = HKQuery.predicateForSamples(withStart: f.addingTimeInterval(-3600),
                                                        end: l.addingTimeInterval(3600), options: [])
                    let found = (try? await store.samples(of: sleepType, predicate: p, limit: HKObjectQueryNoLimit)) ?? []
                    if !found.isEmpty {
                        let starts = Set(found.map { Int64($0.startDate.timeIntervalSince1970) * 100 + Int64((($0 as? HKCategorySample)?.value ?? 0)) })
                        let before = objs.count
                        objs = objs.filter { !starts.contains(Int64($0.startDate.timeIntervalSince1970) * 100 + Int64($0.value)) }
                        report.skipped[.sleep, default: 0] += before - objs.count
                        CrashLogger.log("HK: 睡眠已存在 \(before - objs.count) 条，跳过")
                    }
                }
                for chunk in objs.chunked(into: 400) {
                    do {
                        try await store.save(chunk)
                        report.saved[.sleep, default: 0] += chunk.count
                    } catch {
                        for one in chunk {
                            do {
                                try await store.save([one])
                                report.saved[.sleep, default: 0] += 1
                            } catch {
                                report.skipped[.sleep, default: 0] += 1
                            }
                        }
                    }
                }
            }
        }
    }

    /// 去重用的键：秒级时间戳
    /// 去重键：秒级时间 + 数值（取一位小数），避免只比时间把不同来源/不同值误判为重复
    static func dupKey(_ d: Date, _ value: Double) -> Int64 {
        Int64(d.timeIntervalSince1970) * 100 + Int64((value * 10).rounded())
    }

    /// 查询已有样本的时间点集合（按天区间一次性拉取）
    private func existingKeys(for type: HKSampleType, unit: HKUnit, in samples: [PendingSample]) async -> Set<Int64> {
        guard let first = samples.map(\.start).min(), let last = samples.map(\.start).max() else { return [] }
        let predicate = HKQuery.predicateForSamples(
            withStart: first.addingTimeInterval(-3600),
            end: last.addingTimeInterval(3600), options: [])
        let found = (try? await store.samples(of: type, predicate: predicate, limit: HKObjectQueryNoLimit)) ?? []
        var set = Set<Int64>()
        set.reserveCapacity(found.count)
        for f in found {
            guard let q = f as? HKQuantitySample else { continue }
            set.insert(Self.dupKey(f.startDate, q.quantity.doubleValue(for: unit)))
        }
        return set
    }

    /// 排序并裁掉重叠区间（后者起点不得早于前一段终点）
    static func normalizeSleep(_ list: [PendingSleep]) -> [PendingSleep] {
        let sorted = list.sorted { $0.start < $1.start }
        var out: [PendingSleep] = []
        for s in sorted {
            guard s.end > s.start else { continue }
            if let last = out.last {
                if s.start < last.end {
                    // 与上一段重叠：从上一段终点开始
                    let start = last.end
                    if s.end > start { out.append(PendingSleep(start: start, end: s.end, stage: s.stage)) }
                    continue
                }
            }
            out.append(s)
        }
        return out
    }

    /// 删除本 App 写入的某类样本，返回删除条数
    @discardableResult
    func deleteAll(metric: HealthMetric) async throws -> Int {
        if metric == .sleep {
            guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return 0 }
            let source = HKSource.default()
            let pred = HKQuery.predicateForObjects(from: source)
            let found = (try? await store.samples(of: sleepType, predicate: pred, limit: HKObjectQueryNoLimit)) ?? []
            if found.isEmpty { return 0 }
            try await store.deleteObjects(of: sleepType, predicate: pred)
            return found.count
        }
        guard let type = metric.quantityType else { return 0 }
        let source = HKSource.default()
        let predicate = HKQuery.predicateForObjects(from: source)
        // 先数一下要删多少（deleteObjects 不返回数量）
        let found = (try? await store.samples(of: type, predicate: predicate, limit: HKObjectQueryNoLimit)) ?? []
        if found.isEmpty { return 0 }
        try await store.deleteObjects(of: type, predicate: predicate)
        return found.count
    }

    /// 清除本 App 写入的全部数据（按当前启用的指标）
    func deleteAllEnabled(_ metrics: Set<HealthMetric>) async -> (deleted: Int, errors: [String]) {
        var total = 0
        var errors: [String] = []
        for m in metrics {
            do {
                let n = try await deleteAll(metric: m)
                total += n
                if n > 0 { CrashLogger.log("DELETE: \(m.title) 删除 \(n) 条") }
            } catch {
                errors.append("\(m.title): \(error.localizedDescription)")
                CrashLogger.log("DELETE: \(m.title) 失败 \(error.localizedDescription)")
            }
        }
        return (total, errors)
    }
}

// MARK: - 辅助

private extension HKHealthStore {
    func save(_ objects: [HKObject]) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            save(objects) { ok, err in
                if let err { cont.resume(throwing: err) } else { cont.resume() }
            }
        }
    }

    func samples(of type: HKSampleType, predicate: NSPredicate?, limit: Int) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[HKSample], Error>) in
            let q = HKSampleQuery(sampleType: type, predicate: predicate, limit: limit, sortDescriptors: nil) { _, result, err in
                if let err { cont.resume(throwing: err) } else { cont.resume(returning: result ?? []) }
            }
            execute(q)
        }
    }

    func deleteObjects(of type: HKSampleType, predicate: NSPredicate) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            deleteObjects(of: type, predicate: predicate) { ok, _, err in
                if let err { cont.resume(throwing: err) } else { cont.resume() }
            }
        }
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
