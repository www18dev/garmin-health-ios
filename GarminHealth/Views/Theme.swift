import SwiftUI

enum Theme {
    static let bg = Color(hex: 0x0B0C10)
    static let card = Color(hex: 0x16181F)
    static let card2 = Color(hex: 0x1D202A)
    static let line = Color(hex: 0x262A35)
    static let txt = Color(hex: 0xF2F3F7)
    static let dim = Color(hex: 0x8B90A0)
    static let accent = Color(hex: 0xFF4D3D)
    static let green = Color(hex: 0x37D67A)
    static let blue = Color(hex: 0x4D9DFF)
    static let violet = Color(hex: 0xA06BFF)
    static let amber = Color(hex: 0xFFB340)
    static let pink = Color(hex: 0xFF5FA2)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

/// 深色卡片容器，统一圆角与描边
struct Card<Content: View>: View {
    var wide = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line, lineWidth: 0.8))
        .gridCellColumns(wide ? 2 : 1)
    }
}

struct CardTitle: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.dim)
            Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.dim)
        }
    }
}

struct Chip: View {
    let text: String
    var tone: Tone = .good

    enum Tone { case good, warn, bad, plain }

    private var color: Color {
        switch tone {
        case .good: return Theme.green
        case .warn: return Theme.amber
        case .bad: return Theme.accent
        case .plain: return Theme.blue
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }
}

/// 7 日柱状趋势
struct SparkBars: View {
    let values: [Double]
    var color: Color = Theme.accent
    var height: CGFloat = 34

    var body: some View {
        let maxV = max(values.max() ?? 1, 1)
        let minV = values.min() ?? 0
        let span = max(maxV - minV, 1)
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                let h = max(0.08, (v - minV) / span)
                RoundedRectangle(cornerRadius: 3)
                    .fill(LinearGradient(colors: [color, color.opacity(0.25)], startPoint: .top, endPoint: .bottom))
                    .frame(height: h * height)
            }
        }
        .frame(height: height, alignment: .bottom)
    }
}

struct SectionHeader: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Theme.dim)
            .padding(.horizontal, 4)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }
}

struct ListRow: View {
    let label: String
    var value: String? = nil
    var valueColor: Color = Theme.dim
    var chevron = false

    var body: some View {
        HStack(spacing: 12) {
            Text(label).font(.system(size: 14.5))
            Spacer(minLength: 8)
            if let value {
                Text(value).font(.system(size: 13)).foregroundStyle(valueColor)
            }
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(hex: 0x4A4F5F))
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .background(Theme.card)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.line).frame(height: 0.6).padding(.leading, 15)
        }
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line, lineWidth: 0.8))
    }
}

extension View {
    func screenBackground() -> some View {
        self.background(Theme.bg.ignoresSafeArea())
    }
}
