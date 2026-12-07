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

/// Apple Liquid Glass 的统一容器。iOS 26+ 使用原生玻璃，旧系统保留深色卡片回退。
struct LiquidSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?
    let interactive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                content.glassEffect(.regular.tint(tint).interactive(interactive),
                                    in: .rect(cornerRadius: cornerRadius))
            } else {
                content.glassEffect(.regular.interactive(interactive),
                                    in: .rect(cornerRadius: cornerRadius))
            }
        } else {
            content
                .background(Theme.card.opacity(0.92), in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(Theme.line, lineWidth: 0.8))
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
                .fill(Theme.violet.opacity(0.12))
                .frame(width: 310, height: 310)
                .blur(radius: 82)
                .offset(x: 145, y: -360)
            Circle()
                .fill(Theme.accent.opacity(0.08))
                .frame(width: 260, height: 260)
                .blur(radius: 76)
                .offset(x: -150, y: 310)
            Circle()
                .fill(Theme.blue.opacity(0.06))
                .frame(width: 220, height: 220)
                .blur(radius: 70)
                .offset(x: 150, y: 520)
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
            .padding(.vertical, 4)
            .foregroundStyle(color)
            .liquidSurface(cornerRadius: 50, tint: color.opacity(0.16))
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
