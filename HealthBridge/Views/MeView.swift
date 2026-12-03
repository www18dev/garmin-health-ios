import SwiftUI

struct MeView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 14) {
                        Circle()
                            .fill(LinearGradient(colors: [Theme.accent, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 54, height: 54)
                            .overlay(Text(String((store.username ?? "G").prefix(1)).uppercased())
                                .font(.system(size: 22, weight: .bold)))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Garmin 用户").font(.system(size: 16, weight: .semibold))
                            Text(store.username ?? "未登录").font(.system(size: 12)).foregroundStyle(Theme.dim)
                        }
                        Spacer()
                    }
                    .padding(15)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line, lineWidth: 0.8))
                    .padding(.horizontal, 14).padding(.top, 8)

                    SectionHeader(text: "同步设置").padding(.horizontal, 14)
                    Panel {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("同步范围").font(.system(size: 14.5))
                                Text("全部历史会逐日拉取，耗时较长").font(.system(size: 11)).foregroundStyle(Theme.dim)
                            }
                            Spacer()
                            Picker("", selection: $store.syncRange) {
                                ForEach(AppStore.SyncRange.allCases) { r in
                                    Text(r.label).tag(r)
                                }
                            }.pickerStyle(.menu)
                        }
                        .padding(.horizontal, 15).padding(.vertical, 8)

                        Toggle(isOn: $store.autoSyncEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("后台自动同步").font(.system(size: 14.5))
                                Text("iOS 会在合适时机唤醒").font(.system(size: 11)).foregroundStyle(Theme.dim)
                            }
                        }
                        .tint(Theme.green)
                        .padding(.horizontal, 15).padding(.vertical, 10)

                        HStack {
                            Text("同步时间").font(.system(size: 14.5))
                            Spacer()
                            Picker("", selection: $store.autoSyncHour) {
                                ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                            }.pickerStyle(.menu)
                        }
                        .padding(.horizontal, 15).padding(.vertical, 8)
                        .disabled(!store.autoSyncEnabled)
                    }
                    .padding(.horizontal, 14)

                    SectionHeader(text: "数据源").padding(.horizontal, 14)
                    Panel {
                        ListRow(label: "Garmin Connect", value: "中国大陆")
                        ListRow(label: "认证方式", value: "DI Bearer Token")
                        ListRow(label: "令牌续期", value: "自动")
                        ListRow(label: "健康数据", value: "\(store.enabledMetrics.count) 项已开启", chevron: true)
                    }
                    .padding(.horizontal, 14)

                    SectionHeader(text: "账号").padding(.horizontal, 14)
                    Panel {
                        Button {
                            store.logout()
                            store.showLogin = true
                        } label: {
                            HStack {
                                Text("退出登录").foregroundStyle(Theme.accent)
                                Spacer()
                            }
                            .padding(.horizontal, 15).padding(.vertical, 14)
                        }
                    }
                    .padding(.horizontal, 14)

                    Text("HealthBridge · 0.7.1 (build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                        .font(.system(size: 11)).foregroundStyle(Theme.dim).padding(.top, 20)
                }
                .padding(.bottom, 24)
            }
            .screenBackground()
            .navigationTitle("我的")
            .toolbarBackground(Theme.bg, for: .navigationBar)
        }
    }
}

struct LoginView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("邮箱或手机号", text: $username)
                        .keyboardType(.emailAddress)
                        .textContentType(.username)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    SecureField("密码", text: $password)
                        .textContentType(.password)
                } header: {
                    Text("Garmin 中国区账号")
                } footer: {
                    Text("凭证只保存在本机钥匙串，用于换取 Garmin 官方令牌。")
                }

                if let error {
                    Section { Text(error).foregroundStyle(Theme.accent).font(.footnote) }
                }

                Section {
                    Button {
                        Task {
                            busy = true; error = nil
                            do {
                                try await store.login(username: username.trimmingCharacters(in: .whitespaces),
                                                      password: password)
                                dismiss()
                            } catch { self.error = error.localizedDescription }
                            busy = false
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if busy { ProgressView() } else { Text("登录").bold() }
                            Spacer()
                        }
                    }
                    .disabled(username.isEmpty || password.isEmpty || busy)
                }

                Section {
                    Text("若提示需要两步验证，请先在 connect.garmin.cn 关闭 MFA 后重试。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}
