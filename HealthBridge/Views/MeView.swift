import SwiftUI

struct MeView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 13) {
                        ZStack {
                            Circle()
                                .fill(LinearGradient(colors: [Theme.accent, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 58, height: 58)
                            Text(String((store.username ?? "G").prefix(1)).uppercased())
                                .font(.system(size: 23, weight: .bold, design: .rounded))
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Garmin 用户")
                                .font(.system(size: 17, weight: .bold))
                            Text(store.username ?? "未登录")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.dim)
                            StatusPill(text: store.loggedIn ? "已连接 Garmin" : "等待登录",
                                       color: store.loggedIn ? Theme.green : Theme.amber)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                    .liquidSurface(cornerRadius: 23, tint: Theme.violet.opacity(0.12))
                    .padding(.horizontal, 14).padding(.top, 8)

                    SectionHeader(text: "同步设置").padding(.horizontal, 14)
                    Panel {
                        ListRow(label: "同步范围", value: store.syncRange.label, chevron: true)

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

                    Text("HealthBridge · \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                        .font(.system(size: 11)).foregroundStyle(Theme.dim).padding(.top, 20)
                }
                .padding(.bottom, 24)
            }
            .screenBackground()
            .navigationTitle("我的")
            .toolbarBackground(.hidden, for: .navigationBar)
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
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(LinearGradient(colors: [Theme.accent, Theme.violet],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 72, height: 72)
                            Image(systemName: "figure.run")
                                .font(.system(size: 30, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        Text("连接 Garmin")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                        Text("同步你的训练与健康数据")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.dim)
                    }
                    .padding(.top, 22)

                    VStack(spacing: 0) {
                        HStack(spacing: 11) {
                            Image(systemName: "person.fill")
                                .foregroundStyle(Theme.blue)
                                .frame(width: 22)
                            TextField("邮箱或手机号", text: $username)
                                .keyboardType(.emailAddress)
                                .textContentType(.username)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .textFieldStyle(.plain)
                        }
                        .padding(.horizontal, 15).padding(.vertical, 14)

                        Divider().overlay(Theme.line).padding(.leading, 48)

                        HStack(spacing: 11) {
                            Image(systemName: "lock.fill")
                                .foregroundStyle(Theme.violet)
                                .frame(width: 22)
                            SecureField("密码", text: $password)
                                .textContentType(.password)
                                .textFieldStyle(.plain)
                        }
                        .padding(.horizontal, 15).padding(.vertical, 14)
                    }
                    .liquidSurface(cornerRadius: 20, tint: Theme.violet.opacity(0.08))

                    if let error {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(error).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .liquidSurface(cornerRadius: 15, tint: Theme.accent.opacity(0.08))
                    }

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
                            if busy { ProgressView().tint(.white) }
                            else { Text("登录 Garmin").fontWeight(.bold) }
                            Spacer()
                        }
                        .padding(.vertical, 13)
                    }
                    .liquidProminentButton()
                    .tint(Theme.accent)
                    .disabled(username.isEmpty || password.isEmpty || busy)

                    Text("凭证只保存在本机钥匙串，用于换取 Garmin 官方令牌。若需要两步验证，请先在 connect.garmin.cn 关闭 MFA。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.dim)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
            .screenBackground()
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
