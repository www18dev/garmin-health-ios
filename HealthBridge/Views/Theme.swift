import SwiftUI

enum Theme {
    // 深色背景配合 Liquid Glass，颜色保持低饱和，数据色才有重点。
    static let bg = Color(hex: 0x090B11)
    static let card = Color(hex: 0x151821)
    static let card2 = Color(hex: 0x1B1F2B)
    static let line = Color(hex: 0x2A2F3D)
    static let txt = Color(hex: 0xF5F6FA)
    static let dim = Color(hex: 0x9298AA)
    static let faint = Color(hex: 0x62697B)
    static let accent = Color(hex: 0xFF5B4D)
    static let green = Color(hex: 0x42D98A)
    static let blue = Color(hex: 0x5BA7FF)
    static let violet = Color(hex: 0xA87BFF)
    static let amber = Color(hex: 0xFFC15A)
    static let pink = Color(hex: 0xFF70B1)
    static let teal = Color(hex: 0x3FD6D0)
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

/// Apple Liquid Glass 的统一容器。iOS 26+ 使用原生玻璃，旧系统保留深色卡片回退。
struct LiquidSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?
    let interactive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                content
                    .glassEffect(.regular.tint(tint).interactive(interactive),
                                 in: .rect(cornerRadius: cornerRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .stroke(Color.white.opacity(0.07), lineWidth: 0.7)
                    }
            } else {
                content
                    .glassEffect(.regular.interactive(interactive),
                                 in: .rect(cornerRadius: cornerRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .stroke(Color.white.opacity(0.06), lineWidth: 0.7)
                    }
            }
        } else {
            content
                .background(Theme.card.opacity(0.92), in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(Theme.line.opacity(0.55), lineWidth: 0.7))
        }
    }
}

extension View {
    func liquidSurface(cornerRadius: CGFloat = 20, tint: Color? = nil,
                       interactive: Bool = false) -> some View {
        modifier(LiquidSurfaceModifier(cornerRadius: cornerRadius,
                                        tint: tint,
                                        interactive: interactive))
    }

    @ViewBuilder
    func liquidProminentButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    func liquidButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }

    /// iOS 26+ 的系统 TabBar：下滑时收起，上滑时恢复。
    @ViewBuilder
    func liquidTabBarBehavior() -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}

/// 用一个容器管理同一组玻璃效果，支持 iOS 26+ 的融合和形变动画。
struct LiquidGlassContainer<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// 带有柔和色彩光晕的页面底层，让玻璃能反射出层次。
private struct LiquidBackground: View {
    var body: some View {
        ZStack {
            Theme.bg
                .opacity(0.96)
            Circle()
                .fill(Theme.blue.opacity(0.035))
                .frame(width: 320, height: 320)
                .blur(radius: 112)
                .offset(x: 170, y: -430)
            Circle()
                .fill(Theme.accent.opacity(0.02))
                .frame(width: 240, height: 240)
                .blur(radius: 108)
                .offset(x: -170, y: 350)
        }
        .ignoresSafeArea()
    }
}

/// 深色卡片容器，统一圆角与 Liquid Glass。
struct Card<Content: View>: View {
    var wide = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .liquidSurface(cornerRadius: 20)
        .gridCellColumns(wide ? 2 : 1)
    }
}

struct IconBadge: View {
    let icon: String
    var color: Color = Theme.dim
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: size * 0.32))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.32)
                    .stroke(Theme.line.opacity(0.32), lineWidth: 0.6)
            }
    }
}

struct CardTitle: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: 9) {
            IconBadge(icon: icon, color: Theme.dim, size: 25)
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.txt)
            Spacer(minLength: 0)
        }
    }
}

struct EmptyStateCard: View {
    let icon: String
    let title: String
    let detail: String
    var tint: Color = Theme.blue
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(tint.opacity(0.14)).frame(width: 68, height: 68)
                Image(systemName: icon)
                    .font(.system(size: 27, weight: .medium))
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.txt)
            Text(detail)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .liquidProminentButton()
                    .tint(tint)
                    .padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.vertical, 28)
        .liquidSurface(cornerRadius: 24, tint: tint.opacity(0.08))
    }
}

struct ScoreRing: View {
    let value: Int?
    var color: Color = Theme.violet
    var size: CGFloat = 116

    var body: some View {
        let progress = min(max(Double(value ?? 0) / 100.0, 0), 1)
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.09), lineWidth: 9)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    color.opacity(0.82),
                    style: StrokeStyle(lineWidth: 8, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(value.map { String($0) } ?? "--")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                Text("睡眠分")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.dim)
            }
        }
        .frame(width: size, height: size)
    }
}

struct Chip: View {
    let text: String
    var tone: Tone = .good

    enum Tone { case good, warn, bad, plain }

    private var color: Color {
        switch tone {
        case .good, .plain: return Theme.dim
        case .warn: return Theme.amber
        case .bad: return Theme.accent
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.card2.opacity(0.62), in: Capsule())
    }
}

struct StatusPill: View {
    let text: String
    var color: Color = Theme.dim
    var dot = true

    private var isAlert: Bool { color == Theme.accent || color == Theme.amber }

    var body: some View {
        HStack(spacing: 5) {
            if dot && isAlert {
                Circle().fill(color).frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
        }
        .foregroundStyle(isAlert ? color : Theme.dim)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.card2.opacity(0.62), in: Capsule())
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
        HStack {
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.dim)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
        .padding(.top, 20)
        .padding(.bottom, 7)
    }
}

struct ListRow: View {
    let label: String
    var value: String? = nil
    var valueColor: Color = Theme.dim
    var chevron = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(Theme.dim)
                .frame(width: 98, alignment: .leading)
            if let value {
                Text(value)
                    .font(.system(size: 13))
                    .foregroundStyle(valueColor)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.faint)
            }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 12)
        .background(Color.clear)
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 2) { content }
            .padding(5)
            .background(Color.clear)
            .liquidSurface(cornerRadius: 18)
    }
}

extension View {
    func screenBackground() -> some View {
        self.background(LiquidBackground())
    }
}
