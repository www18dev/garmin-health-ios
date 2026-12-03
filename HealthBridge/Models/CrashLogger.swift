import Foundation

/// 崩溃/异常捕获：把致命信号、未捕获异常、HealthKit 错误全部落盘
/// 日志写在 Documents/crash.log，可由文件 App 或 Minis 直接读取。
enum CrashLogger {
    static var logURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("crash.log")
    }

    static func install() {
        // 1. 未捕获的 Objective-C / Swift 异常
        NSSetUncaughtExceptionHandler { ex in
            let info = """
            === UNCAUGHT EXCEPTION \(Date()) ===
            name: \(ex.name.rawValue)
            reason: \(ex.reason ?? "-")
            \(ex.callStackSymbols.joined(separator: "\n"))
            """
            CrashLogger.write(info)
        }

        // 2. 信号（EXC_BAD_ACCESS / ABORT 等）
        for sig in [SIGABRT, SIGILL, SIGSEGV, SIGFPE, SIGBUS, SIGTRAP] {
            signal(sig) { s in
                let info = """
                === SIGNAL \(s) at \(Date()) ===
                \(Thread.callStackSymbols.joined(separator: "\n"))
                """
                CrashLogger.write(info)
                // 恢复默认处理，让系统继续记录原始崩溃
                signal(s, SIG_DFL)
                raise(s)
            }
        }

        write("=== APP LAUNCH \(Date()) v\(appVersion) ===\n")
    }

    static var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v)(\(b))"
    }

    /// 追加一行日志，带时间戳
    static func log(_ msg: String) {
        write("[\(df.string(from: Date()))] \(msg)\n")
    }

    private static let df: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    private static let queue = DispatchQueue(label: "crash.logger")
    private static let lock = NSLock()

    /// 同步写，保证崩溃前日志已落盘
    static func write(_ text: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let data = text.data(using: .utf8) else { return }
        let url = logURL
        if FileManager.default.fileExists(atPath: url.path),
           let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// 读取现有日志（给界面展示）
    static func readAll() -> String {
        (try? String(contentsOf: logURL, encoding: .utf8)) ?? "(无日志)"
    }

    static func clear() {
        try? FileManager.default.removeItem(at: logURL)
    }
}
