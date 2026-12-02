import SwiftUI

struct HealthView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                if let d = store.today {
                    VStack(spacing: 11) {
                        hero(d)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                            stepsCard(d)
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                                metricCard("静息心率", "heart.fill", d.restingHR.map { "\($0)" } ?? "--", "bpm", "区间 \(d.minHR ?? 0)-\(d.maxHR ?? 0)")
                                metricCard("身体电量", "battery.75percent", "\(d.bodyBatteryLow ?? 0)-\(d.bodyBatteryHigh ?? 0)", "", "最低 → 最高")
                            }
                            .gridCellColumns(2)
                            sleepCard(d)
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                                metricCard("HRV", "waveform.path.ecg", d.hrvNightly.map { "\(Int($0))" } ?? "--", "ms", "7日均值 \(d.hrvWeekly.map { Int($0) } ?? 0)")
                                metricCard("压力", "gauge.with.dots.needle.67percent", d.avgStress.map { "\($0)" } ?? "--", "", "峰值 \(d.maxStress ?? 0)")
                                metricCard("呼吸率", "lungs.fill", d.respAvg.map { String(format: "%.0f", $0) } ?? "--", "次/分", "夜间平均")
                                metricCard("血氧", "drop.fill", d.spo2Avg.map { String(format: "%.0f", $0) } ?? "--", "%", "平均 SpO₂")
                            }
                            .gridCellColumns(2)
                            activityCard(d)
                            vo2Card()
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 24)
                } else if store.isSyncing {
                    ProgressView("正在同步…").padding(.top, 80)
                } else {
                    emptyState
                }
            }
            .screenBackground()
            .navigationTitle("健康")
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await store.sync() } } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .disabled(store.isSyncing)
                }
            }
            .refreshable { await store.sync() }
        }
    }

    // MARK: 组件

    private func hero(_ d: DayData) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("今日 · \(d.date)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.dim)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(d.sleepScore.map { "\($0)" } ?? "--")
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                Text("睡眠分").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.dim)
            }
            Text("\(fmt(d.sleepSeconds)) · \(timeRange(d))")
                .font(.system(size: 13)).foregroundStyle(Theme.dim)
            HStack(spacing: 8) {
                if let s = d.hrvStatus { Chip(text: hrvLabel(s), tone: s == "BALANCED" ? .good : .warn) }
                Chip(text: "HRV \(d.hrvNightly.map { Int($0) } ?? 0) ms", tone: .good)
                Chip(text: "静息 \(d.restingHR ?? 0) bpm", tone: .good)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(
            LinearGradient(colors: [Color(hex: 0x1E2130), Color(hex: 0x141620)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22)
        )
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.line, lineWidth: 0.8))
    }

    private func stepsCard(_ d: DayData) -> some View {
        Card(wide: true) {
            CardTitle(icon: "figure.walk", title: "步数")
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(d.steps ?? 0)").font(.system(size: 27, weight: .heavy, design: .rounded))
                Text("步").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.dim)
            }
            Text("近 7 天 · 最高 \(store.week.map { $0.steps ?? 0 }.max() ?? 0) 步")
                .font(.system(size: 11.5)).foregroundStyle(Theme.dim)
            SparkBars(values: store.week.map { Double($0.steps ?? 0) })
        }
    }

    private func sleepCard(_ d: DayData) -> some View {
        Card(wide: true) {
            CardTitle(icon: "moon.zzz.fill", title: "睡眠结构")
            Text(fmt(d.sleepSeconds)).font(.system(size: 27, weight: .heavy, design: .rounded))
            GeometryReader { geo in
                HStack(spacing: 2) {
                    let total = max(Double(d.sleepSeconds), 1)
                    ForEach(SleepStage.allCases, id: \.self) { st in
                        let sec = Double(d.seconds(for: st))
                        if sec > 0 {
                            Rectangle()
                                .fill(stageColor(st))
                                .frame(width: max(0, geo.size.width * sec / total))
                        }
                    }
                }
            }
            .frame(height: 8)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            HStack(spacing: 12) {
                legend("深睡", .deep, d.seconds(for: .deep))
                legend("浅睡", .light, d.seconds(for: .light))
                legend("REM", .rem, d.seconds(for: .rem))
                legend("清醒", .awake, d.seconds(for: .awake))
            }
        }
    }

    private func legend(_ name: String, _ st: SleepStage, _ sec: Int) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(stageColor(st)).frame(width: 7, height: 7)
            Text("\(name) \(fmt(sec))").font(.system(size: 10.5)).foregroundStyle(Theme.dim)
        }
    }

    private func activityCard(_ d: DayData) -> some View {
        Card(wide: true) {
            CardTitle(icon: "flame.fill", title: "活动能量")
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(d.activeKcal ?? 0)").font(.system(size: 27, weight: .heavy, design: .rounded))
                Text("kcal").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.dim)
            }
            Text("强度 \(d.intensityMin ?? 0) 分钟 · 爬升 \(d.floors ?? 0) 层")
                .font(.system(size: 11.5)).foregroundStyle(Theme.dim)
            SparkBars(values: store.week.map { Double($0.activeKcal ?? 0) }, color: Theme.amber)
        }
    }

    private func vo2Card() -> some View {
        let v = store.snapshot?.vo2max.last
        return Card(wide: true) {
            CardTitle(icon: "figure.run.circle", title: "VO₂max")
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(v.map { String(format: "%.1f", $0.value) } ?? "--")
                    .font(.system(size: 27, weight: .heavy, design: .rounded))
                Text("mL/kg·min").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.dim)
                Spacer()
                if let v { Text(v.date.suffix(5)).font(.system(size: 11)).foregroundStyle(Theme.dim) }
            }
        }
    }

    private func metricCard(_ title: String, _ icon: String, _ value: String, _ unit: String, _ note: String) -> some View {
        Card {
            CardTitle(icon: icon, title: title)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 27, weight: .heavy, design: .rounded))
                if !unit.isEmpty { Text(unit).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.dim) }
            }
            Text(note).font(.system(size: 11.5)).foregroundStyle(Theme.dim)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "applewatch.slash").font(.system(size: 44)).foregroundStyle(Theme.dim)
            Text("暂无数据").font(.headline)
            Text(store.loggedIn ? "下拉刷新或点击右上角同步" : "请先登录 Garmin 账号")
                .font(.footnote).foregroundStyle(Theme.dim)
            if !store.loggedIn {
                Button("登录") { store.showLogin = true }.buttonStyle(.borderedProminent)
            }
        }
        .padding(.top, 100)
    }

    // MARK: 工具
    private func fmt(_ sec: Int) -> String {
        let h = sec / 3600, m = (sec % 3600) / 60
        return h > 0 ? "\(h)时\(m)分" : "\(m)分"
    }

    private func timeRange(_ d: DayData) -> String {
        guard let s = d.sleepStart, let e = d.sleepEnd else { return "" }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return "\(f.string(from: Date(timeIntervalSince1970: Double(s) / 1000))) → \(f.string(from: Date(timeIntervalSince1970: Double(e) / 1000)))"
    }

    private func hrvLabel(_ s: String) -> String {
        switch s {
        case "BALANCED": return "HRV 均衡"
        case "UNBALANCED": return "HRV 失衡"
        case "LOW": return "HRV 偏低"
        case "HIGH": return "HRV 偏高"
        default: return "HRV \(s)"
        }
    }

    private func stageColor(_ s: SleepStage) -> Color {
        switch s {
        case .deep: return Theme.violet
        case .light: return Theme.blue
        case .rem: return Theme.pink
        case .awake: return Color(hex: 0x3A3F4D)
        }
    }
}
