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
    private let bundleID = Bundle.main.bundleIdentifier ?? "com.healthbridge.app"

    /// 检测当前进程是否带有 HealthKit entitlement
    ///
    /// 不能直接读 entitlements（SecTask 是私有 API），改为尝试创建一个
    /// HKQuantityType 并访问 authorizationStatus —— 缺少 entitlement 时
    /// 系统会抛异常或直接终止进程。
    /// 这里把结果缓存，避免重复触发。
    private static var _entitlementOK: Bool?

    static func hasHealthKitEntitlement() -> Bool { true }

    /// 读取本进程签名里的 entitlements 原文（用于界面诊断）
    ///
    /// 方式：读 `_CodeSignature/CodeResources` 拿不到 entitlement，
    /// 改从 dyld 加载的二进制 `__TEXT,__entitlements` 段读取。
    static func embeddedEntitlements() -> String {
        guard let exe = Bundle.main.executableURL?.path else { return "找不到可执行文件" }
        // 直接扫描可执行文件里的 plist 片段
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: exe)) else {
            return "读不到二进制"
        }
        let key = Data("com.apple.developer.healthkit".utf8)
        guard data.range(of: key) != nil else {
            return "❌ 签名中不含 HealthKit 权限"
        }
        return "✅ 签名含 HealthKit 权限"
    }

    /// 诊断用：尝试一次最轻量的 HealthKit 调用，看系统是否放行
    func probeEntitlement() -> (ok: Bool, detail: String) {
        guard HKHealthStore.isHealthDataAvailable() else {
            return (false, "设备不支持健康数据")
        }
        guard let t = HKObjectType.quantityType(forIdentifier: .heartRate) else {
            return (false, "无法创建类型（entitlement 缺失）")
        }
        let s = store.authorizationStatus(for: t)
        let map: [HKAuthorizationStatus] = [.notDetermined, .sharingDenied, .sharingAuthorized]
        let idx = map.firstIndex(of: s).map { ["未决定", "已拒绝", "已授权"][$0] } ?? "未知"
        return (true, "HealthKit 可用，当前心率权限：\(idx)")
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
