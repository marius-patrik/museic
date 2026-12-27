import SwiftUI

@main
struct MediaPlayerApp: App {
    @StateObject private var player = PlayerEngine()
    @StateObject private var library = LibraryStore()
    @AppStorage("accentName") private var accentName = "red"
    @State private var showNowPlaying = false

    var accent: Color {
        switch accentName {
        case "blue": return .blue
        case "green": return .green
        case "orange": return .orange
        case "purple": return .purple
        case "white": return .white
        default: return .red
        }
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                HomeView()
                    .tabItem { Label("Home", systemImage: "house.fill") }
                SearchView()
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }
                LibraryView()
                    .tabItem { Label("Library", systemImage: "music.note.list") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
            }
            .tint(accent)
            .preferredColorScheme(.dark)   // OLED
            .safeAreaInset(edge: .bottom) {
                MiniPlayer(showNowPlaying: $showNowPlaying)
                    .environmentObject(player)
            }
            .sheet(isPresented: $showNowPlaying) {
                NowPlayingView()
                    .environmentObject(player)
                    .environmentObject(library)
            }
            .environmentObject(player)
            .environmentObject(library)
        }
    }
}
