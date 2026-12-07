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
                    .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
            } else {
                content
                    .glassEffect(.regular.interactive(interactive),
                                 in: .rect(cornerRadius: cornerRadius))
                    .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
            }
        } else {
            content
                .background(Theme.card.opacity(0.92), in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(Theme.line, lineWidth: 0.8))
                .shadow(color: .black.opacity(0.24), radius: 14, y: 7)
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
                .fill(Theme.violet.opacity(0.15))
                .frame(width: 350, height: 350)
                .blur(radius: 95)
                .offset(x: 165, y: -390)
            Circle()
                .fill(Theme.accent.opacity(0.09))
                .frame(width: 285, height: 285)
                .blur(radius: 88)
                .offset(x: -170, y: 270)
            Circle()
                .fill(Theme.teal.opacity(0.07))
                .frame(width: 250, height: 250)
                .blur(radius: 86)
                .offset(x: 155, y: 540)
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
    var color: Color = Theme.blue
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.32))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.32)
                    .stroke(color.opacity(0.18), lineWidth: 0.7)
            }
    }
}

struct CardTitle: View {
    let icon: String
    let title: String
    var color: Color = Theme.blue

    var body: some View {
        HStack(spacing: 9) {
            IconBadge(icon: icon, color: color, size: 27)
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
                    AngularGradient(colors: [color, Theme.pink, color], center: .center),
                    style: StrokeStyle(lineWidth: 9, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.45), radius: 7)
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
        case .good: return Theme.green
        case .warn: return Theme.amber
        case .bad: return Theme.accent
        case .plain: return Theme.blue
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .bold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(color)
            .liquidSurface(cornerRadius: 50, tint: color.opacity(0.16))
    }
}

struct StatusPill: View {
    let text: String
    var color: Color = Theme.green
    var dot = true

    var body: some View {
        HStack(spacing: 5) {
            if dot {
                Circle().fill(color).frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .liquidSurface(cornerRadius: 50, tint: color.opacity(0.13))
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
        HStack(spacing: 8) {
            Capsule()
                .fill(Theme.accent)
                .frame(width: 4, height: 14)
            Text(text.uppercased())
                .font(.system(size: 11, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(Theme.dim)
            Spacer()
        }
        .padding(.horizontal, 4)
        .padding(.top, 20)
        .padding(.bottom, 8)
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
        .background(Color.clear)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.line.opacity(0.72)).frame(height: 0.6).padding(.leading, 15)
        }
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Color.clear)
            .liquidSurface(cornerRadius: 18)
    }
}

extension View {
    func screenBackground() -> some View {
        self.background(LiquidBackground())
    }
}
