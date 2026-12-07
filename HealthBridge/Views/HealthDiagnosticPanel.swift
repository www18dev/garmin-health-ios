import SwiftUI
import UIKit

/// 在设备页解释 HealthKit 失败原因，避免把“包内声明”误认为“当前签名可用”。
struct HealthDiagnosticPanel: View {
    let diagnostic: HealthKitDiagnostic
    @EnvironmentObject private var store: AppStore
    @Environment(\.openURL) private var openURL

    private var tone: Color {
        switch diagnostic.level {
        case .good: return Theme.green
        case .warning: return Theme.amber
        case .error: return Theme.accent
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: diagnostic.icon)
                    .font(.system(size: 20))
                    .foregroundStyle(tone)
                VStack(alignment: .leading, spacing: 3) {
                    Text(diagnostic.title)
                        .font(.system(size: 14.5, weight: .semibold))
                    Text(diagnostic.detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                DiagnosticLine(label: "安装环境", value: diagnostic.installation)
                DiagnosticLine(label: "运行身份", value: diagnostic.runtimeBundleID)
                DiagnosticLine(label: "系统授权", value: diagnostic.authorization)
                DiagnosticLine(label: "包内声明", value: diagnostic.declaration)
            }
            .padding(10)
            .background(Theme.bg.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))

            Text(diagnostic.recommendation)
                .font(.system(size: 11.5))
                .foregroundStyle(tone)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if diagnostic.likelyContainer {
                    Button {
                        openSettings()
                    } label: {
                        Label("打开设置", systemImage: "gear")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(Theme.blue)
                }

                Button {
                    UIPasteboard.general.string = diagnostic.copyText
                    store.flash("诊断信息已复制")
                } label: {
                    Label("复制诊断", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(Theme.dim)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .background(Theme.card2.opacity(0.8))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.line).frame(height: 0.6)
        }
    }

    private func openSettings() {
        // 先打开健康设置；若系统拒绝该深链，则退回设置首页。
        let health = URL(string: "App-Prefs:root=Privacy&path=HEALTH")!
        UIApplication.shared.open(health) { success in
            if !success, let settings = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(settings)
            }
        }
    }
}

private struct DiagnosticLine: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .frame(width: 62, alignment: .leading)
                .foregroundStyle(Theme.dim)
            Text(value)
                .foregroundStyle(Theme.txt)
                .lineLimit(2)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .font(.system(size: 10.5))
    }
}
