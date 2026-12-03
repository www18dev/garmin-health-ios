import SwiftUI

struct WorkoutView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                let acts = store.snapshot?.activities ?? []
                let km = acts.reduce(0) { $0 + $1.distanceM } / 1000
                let hours = acts.reduce(0) { $0 + $1.durationSec } / 3600

                VStack(spacing: 11) {
                    HStack(spacing: 11) {
                        statTile("活动", "\(acts.count)")
                        statTile("里程", String(format: "%.1f", km), "km")
                        statTile("时长", String(format: "%.1f", hours), "h")
                    }
                    if acts.isEmpty {
                        Text("暂无活动").foregroundStyle(Theme.dim).padding(.top, 60)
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
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .refreshable { await store.sync() }
        }
    }

    private func statTile(_ title: String, _ value: String, _ unit: String = "") -> some View {
        Card {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.dim)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 21, weight: .heavy, design: .rounded))
                if !unit.isEmpty { Text(unit).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.dim) }
            }
        }
    }
}

struct ActivityCard: View {
    let row: ActivityRow

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(Theme.card2, lineWidth: 5).frame(width: 52, height: 52)
                Circle()
                    .trim(from: 0, to: min(1, (row.aerobicTE ?? 0) / 5))
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 52, height: 52)
                Text(String(format: "%.1f", row.aerobicTE ?? 0))
                    .font(.system(size: 12, weight: .bold))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("\(icon(row.type)) \(row.name)")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text("\(row.start) · \(String(format: "%.2f", row.distanceM / 1000)) km · \(fmt(row.durationSec))")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim)
                Text("配速 \(pace(row.avgSpeed))/km · ♥ \(Int(row.avgHR ?? 0))/\(Int(row.maxHR ?? 0)) · \(Int(row.kcal ?? 0)) kcal\(row.elevationGain.map { $0 > 0 ? " · ↗ \(Int($0))m" : "" } ?? "")")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 0)
        }
        .padding(15)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line, lineWidth: 0.8))
    }

    private func icon(_ t: String) -> String {
        switch t {
        case "running": return "🏃"
        case "trail_running": return "⛰️"
        case "hiking": return "🥾"
        case "walking": return "🚶"
        case "cycling": return "🚴"
        case "strength_training": return "🏋️"
        default: return "🏅"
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
