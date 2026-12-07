import SwiftUI

struct WorkoutView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                let acts = store.snapshot?.activities ?? []
                let km = acts.reduce(0) { $0 + $1.distanceM } / 1000
                let hours = acts.reduce(0) { $0 + $1.durationSec } / 3600

                VStack(spacing: 14) {
                    workoutSummary(activities: acts.count)
                    HStack(spacing: 10) {
                        statTile("活动", "\(acts.count)", "figure.run", Theme.accent)
                        statTile("里程", String(format: "%.1f", km), "arrow.triangle.turn.up.right.diamond", Theme.teal, "km")
                        statTile("时长", String(format: "%.1f", hours), "clock.fill", Theme.violet, "h")
                    }
                    if acts.isEmpty {
                        EmptyStateCard(icon: "figure.run", title: "还没有训练记录",
                                       detail: "同步 Garmin 后，最近的跑步、徒步和训练会显示在这里。",
                                       tint: Theme.accent,
                                       actionTitle: "立即同步",
                                       action: { Task { await store.sync() } })
                            .padding(.top, 8)
                    } else {
                        ForEach(acts) { a in
                            ActivityCard(row: a)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .screenBackground()
            .navigationTitle("运动")
            .toolbarBackground(.hidden, for: .navigationBar)
            .refreshable { await store.sync() }
        }
    }

    private func workoutSummary(activities: Int) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.16))
                    .frame(width: 52, height: 52)
                Image(systemName: "figure.run")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("训练概览")
                    .font(.system(size: 17, weight: .bold))
                Text(activities == 0 ? "同步 Garmin 后查看最近活动" : "最近同步了 \(activities) 项训练")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.dim)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.faint)
        }
        .padding(16)
        .liquidSurface(cornerRadius: 22, tint: Theme.accent.opacity(0.10))
    }

    private func statTile(_ title: String, _ value: String, _ icon: String,
                          _ color: Color, _ unit: String = "") -> some View {
        VStack(alignment: .leading, spacing: 8) {
            IconBadge(icon: icon, color: color, size: 27)
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.dim)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 20, weight: .heavy, design: .rounded))
                if !unit.isEmpty { Text(unit).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.dim) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .liquidSurface(cornerRadius: 18, tint: color.opacity(0.08))
    }
}

struct ActivityCard: View {
    let row: ActivityRow

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            VStack(spacing: 7) {
                ZStack {
                    Circle().stroke(Theme.card2, lineWidth: 5).frame(width: 50, height: 50)
                    Circle()
                        .trim(from: 0, to: min(1, (row.aerobicTE ?? 0) / 5))
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 50, height: 50)
                    Text(String(format: "%.1f", row.aerobicTE ?? 0))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                }
                Image(systemName: icon(row.type))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 54)

            VStack(alignment: .leading, spacing: 7) {
                Text(row.name)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.txt)
                    .lineLimit(1)
                Text("\(row.start) · \(String(format: "%.2f", row.distanceM / 1000)) km · \(fmt(row.durationSec))")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.dim)
                HStack(spacing: 9) {
                    activityMetric("speedometer", pace(row.avgSpeed))
                    activityMetric("heart.fill", "\(Int(row.avgHR ?? 0))/\(Int(row.maxHR ?? 0))")
                    activityMetric("flame.fill", "\(Int(row.kcal ?? 0)) kcal")
                }
                if let elevation = row.elevationGain, elevation > 0 {
                    Label("爬升 \(Int(elevation)) m", systemImage: "arrow.up.right")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.teal)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(15)
        .liquidSurface(cornerRadius: 21, tint: Theme.blue.opacity(0.045))
    }

    private func activityMetric(_ icon: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold))
            Text(value).font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(Theme.dim)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private func icon(_ t: String) -> String {
        switch t {
        case "running": return "figure.run"
        case "trail_running": return "figure.run"
        case "hiking": return "figure.walk"
        case "walking": return "figure.walk"
        case "cycling": return "bicycle"
        case "strength_training": return "dumbbell.fill"
        default: return "figure.run"
        }
    }

    private func fmt(_ sec: Double) -> String {
        let s = Int(sec); let h = s / 3600, m = (s % 3600) / 60
        return h > 0 ? "\(h)时\(m)分" : "\(m)分"
    }

    private func pace(_ mps: Double?) -> String {
        guard let mps, mps > 0 else { return "--" }
        let s = 1000 / mps
        return "\(Int(s / 60))'\(String(format: "%02d", Int(s.truncatingRemainder(dividingBy: 60))))\""
    }
}
