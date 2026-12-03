import SwiftUI

@main
struct MTAApp: App {
    @StateObject private var state = AppState()
    @StateObject private var chat = ChatEngine()

    var body: some Scene {
        WindowGroup {
            RuntimeListView()
                .environmentObject(state)
                .environmentObject(chat)
                .preferredColorScheme(.dark)
                .task {
                    if state.entries.isEmpty { await state.rescan() }
                }
        }
    }
}
