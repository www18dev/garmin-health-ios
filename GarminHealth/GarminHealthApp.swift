import SwiftUI

@main
struct GarminHealthApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .task {
                    await store.bootstrap()
                }
        }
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
    }
}
