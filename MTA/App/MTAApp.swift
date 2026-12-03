import SwiftUI

@main
struct MTAApp: App {
    @StateObject private var state = AppState()
    @StateObject private var chat = ChatEngine()

    var body: some Scene {
        WindowGroup {
            TabView {
                ChatView()
                    .tabItem { Label("对话", systemImage: "bubble.left.and.bubble.right.fill") }
                RuntimeListView()
                    .tabItem { Label("运行时", systemImage: "square.stack.3d.up.fill") }
            }
            .environmentObject(state)
            .environmentObject(chat)
            .preferredColorScheme(.dark)
            .task {
                if state.entries.isEmpty { await state.rescan() }
            }
        }
    }
}
