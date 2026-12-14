import SwiftUI

enum Appearance: String, CaseIterable {
    case system, light, dark
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

@main
struct MoonCardsApp: App {
    @State private var store = AppStore()
    @Environment(\.scenePhase) private var phase
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some Scene {
        WindowGroup {
            Group {
                if let problem = store.storageError {
                    ContentUnavailableView("Couldn’t open deck", systemImage: "externaldrive.badge.exclamationmark",
                                           description: Text(problem))
                } else if store.signedIn {
                    TabView {
                        PracticeHomeView()
                            .tabItem { Label("Practice", systemImage: "rectangle.stack.fill") }
                        CardsLibraryView()
                            .tabItem { Label("Library", systemImage: "books.vertical.fill") }
                        SettingsView()
                            .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                    }
                } else {
                    AuthView(server: store.snapshot.server.absoluteString)
                }
            }
            .environment(store)
            .tint(.accentColor)
            .preferredColorScheme(appearance.scheme)
            .alert("Moon Cards", isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
                Button("OK") { store.notice = nil }
            } message: { Text(store.notice ?? "") }
            .task {
                if NSClassFromString("XCTestCase") == nil { await store.start() }
            }
            .onChange(of: phase) { old, new in
                if new == .background { store.flush() }
                if new == .active && old != .active && !store.syncing { Task { await store.foreground() } }
            }
        }
    }
}
