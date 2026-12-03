import SwiftUI

@main
struct GarminHealthApp: App {
    @StateObject private var store = AppStore()

    init() {
        CrashLogger.install()
        // BGTaskScheduler.register 必须在 App 完成启动前调用，
        // 放在 .task / onAppear 里会抛 NSInternalInconsistencyException 直接闪退。
        AppStore.registerBackgroundTasks()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .task {
                    await store.bootstrap()
                }
                .onAppear {
                    // 把上次崩溃信息存起来，下次启动可展示
                    CrashGuard.recordLaunch()
                }
        }
    }
}

/// 极简崩溃探测：记录启动次数与上次是否正常退出
enum CrashGuard {
    private static let key = "launch.count"
    private static let cleanKey = "launch.clean"

    static func recordLaunch() {
        let d = UserDefaults.standard
        d.set(d.integer(forKey: key) + 1, forKey: key)
        d.set(false, forKey: cleanKey)
        NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in d.set(true, forKey: cleanKey) }
    }

    static var previousLaunchCrashed: Bool {
        UserDefaults.standard.integer(forKey: key) > 1 &&
            !UserDefaults.standard.bool(forKey: cleanKey)
    }
}

struct RootView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        TabView(selection: $store.tab) {
            HealthView()
                .tabItem { Label("健康", systemImage: "heart.text.square.fill") }
                .tag(AppTab.health)

            WorkoutView()
                .tabItem { Label("运动", systemImage: "figure.run") }
                .tag(AppTab.workout)

            DeviceView()
                .tabItem { Label("设备", systemImage: "applewatch") }
                .tag(AppTab.device)

            MeView()
                .tabItem { Label("我的", systemImage: "person.crop.circle") }
                .tag(AppTab.me)
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $store.showLogin) {
            LoginView()
                .environmentObject(store)
        }
        .overlay(alignment: .bottom) {
            if let msg = store.toast {
                Text(msg)
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Theme.line, lineWidth: 0.8))
                    .padding(.bottom, 96)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.spring(duration: 0.3), value: store.toast)
            }
        }
    }
}
