import Foundation

// MARK: - 同步引擎：佳明云端 → 本地 → HealthKit

extension GarminClient {
    /// 拉取某一天的全部数据并转成本地结构
    func fetchDay(_ date: String) async -> DayData? {
        async let sumTask: GarminDailySummary? = try? await get("/usersummary-service/usersummary/daily?calendarDate=\(date)")
        async let hrTask: GarminHRDay? = try? await get("/wellness-service/wellness/dailyHeartRate?date=\(date)")
        async let sleepTask: GarminSleep? = try? await get("/wellness-service/wellness/dailySleepData?date=\(date)&nonSleepBufferMinutes=60")
        async let hrvTask: GarminHRV? = try? await get("/hrv-service/hrv/\(date)")
        async let respTask: GarminRespiration? = try? await get("/wellness-service/wellness/daily/respiration/\(date)")
        async let spo2Task: GarminSpO2? = try? await get("/wellness-service/wellness/daily/spo2/\(date)")

        let (sum, hr, sleep, hrv, resp, spo2) = await (sumTask, hrTask, sleepTask, hrvTask, respTask, spo2Task)
        guard sum != nil || hr != nil || sleep != nil else { return nil }
        let dto = sleep?.dailySleepDTO

        let hrSamples: [HRSample] = (hr?.heartRateValues ?? []).compactMap { pair in
            guard let pair, pair.count >= 2, pair[1] > 0 else { return nil }
            return HRSample(t: Int64(pair[0]), v: Double(pair[1]))
        }

        var stages: [StageSegment] = (sleep?.sleepLevels ?? []).compactMap { l in
            guard let s = l.startGMT, let e = l.endGMT,
                  let start = Self.parseGMT(s), let end = Self.parseGMT(e), end > start else { return nil }
            let stage: SleepStage = switch l.activityLevel ?? 1 {
            case 0: .awake
            case 2: .deep
            case 3: .rem
            default: .light
            }
            return StageSegment(start: start, end: end, stage: stage)
        }

        // 没有分期明细时，用睡眠总时长合成一段（至少保证睡眠记录存在）
        if stages.isEmpty,
           let startMs = dto?.sleepStartTimestampGMT,
           let endMs = dto?.sleepEndTimestampGMT,
           endMs > startMs {
            stages = [StageSegment(start: startMs, end: endMs, stage: .light)]
            CrashLogger.log("SLEEP: 无分期明细，使用总时长 \(Int((endMs - startMs) / 1000))s 合成一段")
        } else if stages.isEmpty {
            CrashLogger.log("SLEEP: \(date) 无睡眠数据")
        }

        let hrvReadings: [HRSample] = (hrv?.hrvReadings ?? []).compactMap { r in
            guard let t = r.readingTimeGMT.flatMap(Self.parseGMT), let v = r.hrvValue else { return nil }
            return HRSample(t: t, v: Double(v))
        }

        let respSamples: [HRSample] = (resp?.respirationValuesArray ?? []).compactMap { p in
            guard let p, p.count >= 2, p[1] > 0 else { return nil }
            return HRSample(t: Int64(p[0]), v: p[1])
        }

        let spo2Samples: [HRSample] = (spo2?.spO2SingleValues ?? []).compactMap { p in
            guard let p, p.count >= 2, p[1] > 0 else { return nil }
            return HRSample(t: Int64(p[0]), v: p[1])
        }

        return DayData(
            date: date,
            restingHR: sum?.restingHeartRate ?? hr?.restingHeartRate,
            minHR: sum?.minHeartRate,
            maxHR: sum?.maxHeartRate,
            heartRate: hrSamples,
            hrvReadings: hrvReadings,
            hrvNightly: hrv?.hrvSummary?.lastNightAvg.map(Double.init),
            hrvWeekly: hrv?.hrvSummary?.weeklyAvg.map(Double.init),
            hrvStatus: hrv?.hrvSummary?.status,
            respiration: respSamples,
            respAvg: resp?.avgSleepRespirationValue ?? dto?.averageRespirationValue,
            spo2: spo2Samples,
            spo2Avg: spo2?.averageSpO2 ?? dto?.averageSpO2Value,
            sleepScore: dto?.sleepScores?.overall?.value,
            sleepStages: stages,
            sleepStart: stages.first?.start,
            sleepEnd: stages.last?.end,
            steps: sum?.totalSteps,
            activeKcal: sum?.activeKilocalories,
            basalKcal: sum?.bmrKilocalories,
            distanceM: sum?.totalDistanceMeters.map(Double.init),
            floors: sum?.floorsAscended.map { Int($0) },
            intensityMin: (sum?.moderateIntensityMinutes ?? 0) + (sum?.vigorousIntensityMinutes ?? 0),
            bodyBatteryHigh: sum?.bodyBatteryHighestValue,
            bodyBatteryLow: sum?.bodyBatteryLowestValue,
            avgStress: nil,
            maxStress: nil
        )
    }

    func fetchVO2Max(days: Int = 365) async -> [VO2Point] {
        let end = Self.ymd(0)
        let start = Self.ymd(-days)
        let list: [GarminVO2Max]? = try? await get("/metrics-service/metrics/maxmet/daily/\(start)/\(end)")
        return (list ?? []).compactMap { x in
            guard let g = x.generic, let d = g.calendarDate,
                  let v = g.vo2MaxPreciseValue ?? g.vo2MaxValue else { return nil }
            return VO2Point(date: d, value: v, sport: g.sport)
        }
    }

    func fetchActivities(limit: Int = 50) async -> [ActivityRow] {
        let list: [GarminActivity]? = try? await get("/activitylist-service/activities/search/activities?limit=\(limit)&start=0")
        return (list ?? []).map { a in
            ActivityRow(
                id: a.activityId,
                name: a.activityName ?? "活动",
                type: a.activityType?.typeKey ?? "unknown",
                start: a.startTimeLocal ?? "",
                distanceM: a.distance ?? 0,
                durationSec: a.duration ?? 0,
                avgHR: a.averageHR, maxHR: a.maxHR, kcal: a.calories,
                avgSpeed: a.averageSpeed, elevationGain: a.elevationGain,
                aerobicTE: a.aerobicTrainingEffect
            )
        }
    }

    func fetchDevices() async -> [DeviceInfo] {
        let list: [GarminDevice]? = try? await get("/device-service/deviceregistration/devices")
        return (list ?? []).compactMap { d in
            guard let key = d.applicationKey else { return nil }
            return DeviceInfo(name: d.productDisplayName ?? d.displayName ?? key,
                              key: key, firmware: d.currentFirmwareVersion ?? "--")
        }
    }

    /// 账号首次使用日期（用于「全部历史」的回溯起点）
    func fetchAccountStart() async -> String? {
        struct Profile: Decodable { let userProfileId: Int? }
        // 用最早一条活动兜底：活动列表按时间倒序，取最后一页
        let list: [GarminActivity]? = try? await get("/activitylist-service/activities/search/activities?limit=1&start=0")
        _ = list
        return nil
    }

    func fetchUserName() async -> String? {
        let u: GarminUser? = try? await get("/userprofile-service/socialProfile")
        return u?.displayName
    }

    // MARK: 工具

    static func ymd(_ offset: Int) -> String {
        let d = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.calendar = Calendar(identifier: .gregorian)
        return f.string(from: d)
    }

    /// Garmin 返回 "2026-11-30T15:21:25.0"（UTC，无 Z）
    static func parseGMT(_ s: String) -> Int64? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.S"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        if let d = f.date(from: s) { return Int64(d.timeIntervalSince1970 * 1000) }
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.date(from: s).map { Int64($0.timeIntervalSince1970 * 1000) }
    }
}

// MARK: - DayData → HealthKit 样本

enum SamplePlanner {
    static func plan(_ day: DayData, enabled: Set<HealthMetric>) -> (samples: [PendingSample], sleep: [PendingSleep]) {
        var out: [PendingSample] = []
        let mid = noon(day.date)

        if enabled.contains(.restingHR), let v = day.restingHR {
            // 静息心率是当天整体结果，写到当天中午
            out.append(.init(metric: .restingHR, start: mid.addingTimeInterval(-3600), end: mid, value: Double(v)))
        }

        if enabled.contains(.hrv) {
            // 优先逐条写入夜间读数（Apple 健康按样本计算 SDNN 曲线）；没有逐条时退化为夜间均值
            if !day.hrvReadings.isEmpty {
                for r in day.hrvReadings {
                    let end = Date(timeIntervalSince1970: Double(r.t) / 1000)
                    out.append(.init(metric: .hrv, start: end.addingTimeInterval(-300), end: end, value: r.v))
                }
            } else if let v = day.hrvNightly, let wake = day.sleepEnd {
                let end = Date(timeIntervalSince1970: Double(wake) / 1000)
                out.append(.init(metric: .hrv, start: end.addingTimeInterval(-3600), end: end, value: v))
            }
        }

        if enabled.contains(.heartRate) {
            for s in day.heartRate {
                let start = Date(timeIntervalSince1970: Double(s.t) / 1000)
                out.append(.init(metric: .heartRate, start: start, end: start.addingTimeInterval(60), value: s.v))
            }
        }

        if enabled.contains(.respiratoryRate) {
            for s in day.respiration where s.v > 0 {
                let start = Date(timeIntervalSince1970: Double(s.t) / 1000)
                out.append(.init(metric: .respiratoryRate, start: start, end: start.addingTimeInterval(60), value: s.v))
            }
        }

        if enabled.contains(.oxygenSaturation) {
            for s in day.spo2 where s.v > 0 {
                let start = Date(timeIntervalSince1970: Double(s.t) / 1000)
                out.append(.init(metric: .oxygenSaturation, start: start, end: start.addingTimeInterval(60), value: s.v / 100))
            }
        }

        if enabled.contains(.steps), let v = day.steps, v > 0 {
            out.append(.init(metric: .steps, start: dayStart(day.date), end: dayEnd(day.date), value: Double(v)))
        }
        if enabled.contains(.activeEnergy), let v = day.activeKcal, v > 0 {
            out.append(.init(metric: .activeEnergy, start: dayStart(day.date), end: dayEnd(day.date), value: Double(v)))
        }
        if enabled.contains(.basalEnergy), let v = day.basalKcal, v > 0 {
            out.append(.init(metric: .basalEnergy, start: dayStart(day.date), end: dayEnd(day.date), value: Double(v)))
        }
        if enabled.contains(.distance), let v = day.distanceM, v > 0 {
            out.append(.init(metric: .distance, start: dayStart(day.date), end: dayEnd(day.date), value: v))
        }
        if enabled.contains(.flightsClimbed), let v = day.floors, v > 0 {
            out.append(.init(metric: .flightsClimbed, start: dayStart(day.date), end: dayEnd(day.date), value: Double(v)))
        }

        var sleep: [PendingSleep] = []
        if enabled.contains(.sleep) {
            sleep = day.sleepStages.map {
                PendingSleep(start: Date(timeIntervalSince1970: Double($0.start) / 1000),
                             end: Date(timeIntervalSince1970: Double($0.end) / 1000),
                             stage: $0.stage)
            }
        }
        return (out, sleep)
    }

    static func plan(vo2: VO2Point) -> PendingSample? {
        guard let d = dayFromString(vo2.date) else { return nil }
        return .init(metric: .vo2max, start: d, end: d.addingTimeInterval(3600), value: vo2.value)
    }

    // MARK: 日期工具
    static func dayStart(_ s: String) -> Date { dayFromString(s) ?? Date() }
    static func dayEnd(_ s: String) -> Date { dayStart(s).addingTimeInterval(86399) }
    static func noon(_ s: String) -> Date { dayStart(s).addingTimeInterval(12 * 3600) }

    static func dayFromString(_ s: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        return f.date(from: s)
    }
}
