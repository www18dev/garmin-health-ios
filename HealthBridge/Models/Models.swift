import Foundation

// MARK: - 原始 API 模型

struct GarminUser: Codable {
    let displayName: String?
    let id: Int?
}

struct GarminDevice: Codable, Identifiable {
    var id: String { applicationKey ?? UUID().uuidString }
    let applicationKey: String?
    let displayName: String?
    let productDisplayName: String?
    let currentFirmwareVersion: String?
}

struct GarminDailySummary: Codable {
    let calendarDate: String?
    let totalSteps: Int?
    let activeKilocalories: Int?
    let bmrKilocalories: Int?
    let totalDistanceMeters: Int?
    let restingHeartRate: Int?
    let minHeartRate: Int?
    let maxHeartRate: Int?
    let floorsAscended: Double?
    let moderateIntensityMinutes: Int?
    let vigorousIntensityMinutes: Int?
    let bodyBatteryHighestValue: Int?
    let bodyBatteryLowestValue: Int?
}

struct GarminHRDay: Codable {
    let restingHeartRate: Int?
    /// [[epochMillis, bpm]]。bpm 可能是整数或小数，元素也可能是 null。
    /// 用自定义解码逐项容错，避免某一天格式异常导致整段数据丢失。
    let heartRateValues: [[Double]?]?

    private enum CodingKeys: String, CodingKey {
        case restingHeartRate, heartRateValues
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        restingHeartRate = try? c.decodeIfPresent(Int.self, forKey: .restingHeartRate)

        guard let rows = try? c.decodeIfPresent([[Double?]?].self, forKey: .heartRateValues) else {
            heartRateValues = nil
            return
        }
        // 逐行容错：单行格式不对时跳过该行，不影响其他数据
        guard let rows else {
            heartRateValues = nil
            return
        }
        heartRateValues = rows.compactMap { row -> [Double]? in
            guard let row, row.count >= 2,
                  let t = row[0], let v = row[1], v > 0 else { return nil }
            return [t, v]
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(restingHeartRate, forKey: .restingHeartRate)
        try c.encodeIfPresent(heartRateValues, forKey: .heartRateValues)
    }
}

struct GarminSleep: Codable {
    struct DTO: Codable {
        let calendarDate: String?
        let sleepTimeSeconds: Int?
        let deepSleepSeconds: Int?
        let lightSleepSeconds: Int?
        let remSleepSeconds: Int?
        let awakeSleepSeconds: Int?
        let sleepStartTimestampGMT: Int64?
        let sleepEndTimestampGMT: Int64?
        let averageSpO2Value: Double?
        let averageRespirationValue: Double?
        let avgSleepStress: Int?
        let sleepScores: Scores?

        struct Scores: Codable {
            let overall: Overall?
            struct Overall: Codable {
                let value: Int?
                let qualifierKey: String?
            }
        }
    }

    struct Level: Codable {
        let startGMT: String?
        let endGMT: String?
        /// 0 清醒 / 1 浅睡 / 2 深睡 / 3 REM
        let activityLevel: Int?
    }

    let dailySleepDTO: DTO?
    let sleepLevels: [Level]?
}

struct GarminHRV: Codable {
    struct Summary: Codable {
        let calendarDate: String?
        let weeklyAvg: Int?
        let lastNightAvg: Int?
        let status: String?
    }
    struct Reading: Codable {
        let hrvValue: Int?
        let readingTimeGMT: String?
    }
    let hrvSummary: Summary?
    let hrvReadings: [Reading]?
}

struct GarminRespiration: Codable {
    let avgSleepRespirationValue: Double?
    let avgWakingRespirationValue: Double?
    /// [[epochMillis, breaths/min]]
    let respirationValuesArray: [[Double]?]?
}

struct GarminSpO2: Codable {
    let averageSpO2: Double?
    let avgSleepSpO2: Double?
    let lowestSpO2: Double?
    let spO2SingleValues: [[Double]?]?
}

struct GarminVO2Max: Codable {
    struct Generic: Codable {
        let calendarDate: String?
        let vo2MaxPreciseValue: Double?
        let vo2MaxValue: Double?
        let sport: String?
    }
    let generic: Generic?
}

struct GarminActivity: Codable, Identifiable {
    let activityId: Int64
    let activityName: String?
    let activityType: TypeKey?
    let startTimeLocal: String?
    let distance: Double?
    let duration: Double?
    let averageHR: Double?
    let maxHR: Double?
    let calories: Double?
    let averageSpeed: Double?
    let elevationGain: Double?
    let aerobicTrainingEffect: Double?

    var id: Int64 { activityId }

    struct TypeKey: Codable {
        let typeKey: String?
    }
}

struct GarminFitnessAge: Codable {
    let chronologicalAge: Double?
    let fitnessAge: Double?
    let achievableFitnessAge: Double?
}

// MARK: - 每日聚合（本 App 的核心结构）

public enum SleepStage: String, Codable, CaseIterable {
    case awake, light, deep, rem
}

public struct HRSample: Codable, Hashable {
    public let t: Int64   // epoch millis
    public let v: Double
}

public struct StageSegment: Codable, Hashable {
    public let start: Int64
    public let end: Int64
    public let stage: SleepStage
}

public struct DayData: Codable, Identifiable {
    public var id: String { date }
    public let date: String

    // 心率
    public var restingHR: Int?
    public var minHR: Int?
    public var maxHR: Int?
    public var heartRate: [HRSample]

    // HRV（夜间逐 5 分钟读数 + 夜间均值）
    public var hrvReadings: [HRSample]
    public var hrvNightly: Double?
    public var hrvWeekly: Double?
    public var hrvStatus: String?

    // 呼吸率、血氧
    public var respiration: [HRSample]
    public var respAvg: Double?
    public var spo2: [HRSample]
    public var spo2Avg: Double?

    // 睡眠
    public var sleepScore: Int?
    public var sleepStages: [StageSegment]
    public var sleepStart: Int64?
    public var sleepEnd: Int64?

    // 活动
    public var steps: Int?
    public var activeKcal: Int?
    public var basalKcal: Int?
    public var distanceM: Double?
    public var floors: Int?
    public var intensityMin: Int?
    public var bodyBatteryHigh: Int?
    public var bodyBatteryLow: Int?
    public var avgStress: Int?
    public var maxStress: Int?

    public var sleepSeconds: Int {
        sleepStages.reduce(0) { $0 + Int(($1.end - $1.start) / 1000) }
    }

    public func seconds(for stage: SleepStage) -> Int {
        sleepStages.filter { $0.stage == stage }.reduce(0) { $0 + Int(($1.end - $1.start) / 1000) }
    }
}

public struct SyncSnapshot: Codable {
    public let pulledAt: Date
    public let days: [DayData]
    public let vo2max: [VO2Point]
    public let activities: [ActivityRow]
    public let device: DeviceInfo?
    public let userName: String?
}

public struct VO2Point: Codable, Hashable {
    public let date: String
    public let value: Double
    public let sport: String?
}

public struct ActivityRow: Codable, Identifiable, Hashable {
    public let id: Int64
    public let name: String
    public let type: String
    public let start: String
    public let distanceM: Double
    public let durationSec: Double
    public let avgHR: Double?
    public let maxHR: Double?
    public let kcal: Double?
    public let avgSpeed: Double?
    public let elevationGain: Double?
    public let aerobicTE: Double?
}

public struct DeviceInfo: Codable, Hashable {
    public let name: String
    public let key: String
    public let firmware: String
}
