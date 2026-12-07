import SwiftUI

struct HealthView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                if let d = store.today {
                    VStack(spacing: 14) {
                        hero(d)

                        // 步数占满整行
                        stepsCard(d)

                        // 两列：静息心率 / 身体电量
                        row2(
                            metricCard("静息心率", "heart.fill", d.restingHR.map { "\($0)" } ?? "--", "bpm", "区间 \(d.minHR ?? 0)–\(d.maxHR ?? 0)"),
                            metricCard("身体电量", "battery.75percent", "\(d.bodyBatteryLow ?? 0)–\(d.bodyBatteryHigh ?? 0)", "", "最低 → 最高")
                        )

                        sleepCard(d)

                        row2(
                            metricCard("HRV", "waveform.path.ecg", d.hrvNightly.map { "\(Int($0))" } ?? "--", "ms", "7日均值 \(d.hrvWeekly.map { Int($0) } ?? 0)"),
                            metricCard("压力", "gauge.with.dots.needle.67percent", d.avgStress.map { "\($0)" } ?? "--", "", "峰值 \(d.maxStress ?? 0)")
                        )

                        row2(
                            metricCard("呼吸率", "lungs.fill", d.respAvg.map { String(format: "%.0f", $0) } ?? "--", "次/分", "夜间平均"),
                            metricCard("血氧", "drop.fill", d.spo2Avg.map { String(format: "%.0f", $0) } ?? "--", "%", "平均 SpO₂")
                        )

                        activityCard(d)
                        vo2Card()
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 24)
                } else if store.isSyncing {
                    VStack(spacing: 13) {
                        ProgressView().tint(Theme.accent).scaleEffect(1.15)
                        Text("正在同步 Garmin 数据")
                            .font(.system(size: 16, weight: .semibold))
                        if let progress = store.syncProgress {
                            Text(progress).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 100)
                } else {
                    emptyState
                }
            }
            .screenBackground()
            .navigationTitle("健康")
            .toolbarBackground(.hidden, for: .navigationBar)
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

    // MARK: - 布局辅助

    /// 等宽两列。两侧用 maxWidth: .infinity 保证高度一致
    private func row2<V1: View, V2: View>(_ a: V1, _ b: V2) -> some View {
        HStack(alignment: .top, spacing: 11) {
            a.frame(maxWidth: .infinity)
            b.frame(maxWidth: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - 卡片

    private func hero(_ d: DayData) -> some View {
        HStack(spacing: 16) {
            ScoreRing(value: d.sleepScore, color: Theme.violet, size: 112)
            VStack(alignment: .leading, spacing: 8) {
                Text("昨夜睡眠 · \(d.date)")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(Theme.dim)
                Text(fmt(d.sleepSeconds))
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                Text(timeRange(d).isEmpty ? "昨夜睡眠" : timeRange(d))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.dim)
                LiquidGlassContainer(spacing: 7) {
                    HStack(spacing: 7) {
                        if let s = d.hrvStatus { Chip(text: hrvLabel(s), tone: s == "BALANCED" ? .good : .warn) }
                        Chip(text: "HRV \(d.hrvNightly.map { Int($0) } ?? 0)", tone: .good)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            LinearGradient(colors: [Theme.violet.opacity(0.25), Theme.card.opacity(0.68)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 24)
        )
        .liquidSurface(cornerRadius: 24, tint: Theme.violet.opacity(0.14))
    }

    private func stepsCard(_ d: DayData) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            CardTitle(icon: "figure.walk", title: "步数", color: Theme.teal)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(d.steps ?? 0)").font(.system(size: 27, weight: .heavy, design: .rounded))
                Text("步").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.dim)
            }
            Text("近 7 天 · 最高 \(store.week.map { $0.steps ?? 0 }.max() ?? 0) 步")
                .font(.system(size: 11.5)).foregroundStyle(Theme.dim)
            SparkBars(values: store.week.map { Double($0.steps ?? 0) })
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .liquidSurface(cornerRadius: 20)
    }

    private func sleepCard(_ d: DayData) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(icon: "moon.zzz.fill", title: "睡眠结构", color: Theme.violet)
            Text(fmt(d.sleepSeconds)).font(.system(size: 27, weight: .heavy, design: .rounded))

            SleepBar(day: d)

            HStack(spacing: 10) {
                legend("深睡", .deep, d.seconds(for: .deep))
                legend("浅睡", .light, d.seconds(for: .light))
                legend("REM", .rem, d.seconds(for: .rem))
                legend("清醒", .awake, d.seconds(for: .awake))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .liquidSurface(cornerRadius: 20)
    }

    private func legend(_ name: String, _ st: SleepStage, _ sec: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.system(size: 10.5)).foregroundStyle(Theme.dim)
            Text(fmt(sec)).font(.system(size: 11, weight: .semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func activityCard(_ d: DayData) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(icon: "flame.fill", title: "活动能量", color: Theme.amber)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(d.activeKcal ?? 0)").font(.system(size: 27, weight: .heavy, design: .rounded))
                Text("kcal").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.dim)
            }
            Text("强度 \(d.intensityMin ?? 0) 分钟 · 爬升 \(d.floors ?? 0) 层")
                .font(.system(size: 11.5)).foregroundStyle(Theme.dim)
            SparkBars(values: store.week.map { Double($0.activeKcal ?? 0) }, color: Theme.amber)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .liquidSurface(cornerRadius: 20)
    }

    private func vo2Card() -> some View {
        let v = store.snapshot?.vo2max.last
        return VStack(alignment: .leading, spacing: 8) {
            CardTitle(icon: "figure.run.circle", title: "VO₂max", color: Theme.accent)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(v.map { String(format: "%.1f", $0.value) } ?? "--")
                    .font(.system(size: 27, weight: .heavy, design: .rounded))
                Text("mL/kg·min").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.dim)
                Spacer()
                if let v { Text(String(v.date.suffix(5))).font(.system(size: 11)).foregroundStyle(Theme.dim) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .liquidSurface(cornerRadius: 20)
    }

    /// 单张指标卡：标题不换行、数值不换行、单位小一号
    private func metricCard(_ title: String, _ icon: String, _ value: String, _ unit: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                IconBadge(icon: icon, color: metricColor(icon), size: 25)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            Text(note)
                .font(.system(size: 11))
                .foregroundStyle(Theme.dim)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .liquidSurface(cornerRadius: 20)
    }

    private func metricColor(_ icon: String) -> Color {
        switch icon {
        case "heart.fill": return Theme.accent
        case "battery.75percent": return Theme.green
        case "waveform.path.ecg": return Theme.violet
        case "gauge.with.dots.needle.67percent": return Theme.amber
        case "lungs.fill": return Theme.blue
        case "drop.fill": return Theme.teal
        default: return Theme.blue
        }
    }

    private var emptyState: some View {
        EmptyStateCard(
            icon: store.loggedIn ? "heart.text.square" : "applewatch.slash",
            title: store.loggedIn ? "等待健康数据" : "连接你的 Garmin",
            detail: store.loggedIn ? "同步后会在这里看到睡眠、心率和训练恢复趋势。" : "登录 Garmin Connect，同步你的健康与运动数据。",
            tint: store.loggedIn ? Theme.violet : Theme.accent,
            actionTitle: store.loggedIn ? "立即同步" : "登录 Garmin",
            action: {
                if store.loggedIn { Task { await store.sync() } }
                else { store.showLogin = true }
            }
        )
        .padding(.horizontal, 14)
        .padding(.top, 70)
    }

    // MARK: - 工具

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
}

/// 睡眠结构条：按比例绘制，宽度由 GeometryReader 决定
struct SleepBar: View {
    let day: DayData

    var body: some View {
        GeometryReader { geo in
            let total = max(Double(day.sleepSeconds), 1)
            HStack(spacing: 0) {
                ForEach(SleepStage.allCases, id: \.self) { st in
                    let w = geo.size.width * Double(day.seconds(for: st)) / total
                    if w > 0 {
                        Rectangle().fill(color(st)).frame(width: w)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .frame(height: 8)
    }

    private func color(_ s: SleepStage) -> Color {
        switch s {
        case .deep: return Theme.violet
        case .light: return Theme.blue
        case .rem: return Theme.pink
        case .awake: return Color(hex: 0x3A3F4D)
        }
    }
}
