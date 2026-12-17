import SwiftUI

/// Search, wilderness permits, and saved alerts, the same three areas as the website header.
struct RootView: View {
    @Bindable var appModel: AppModel

    var body: some View {
        TabView {
            SearchView(appModel: appModel)
                .tabItem {
                    Label("Search", systemImage: "magnifyingglass")
                }
            PermitAlertsView(appModel: appModel)
                .tabItem {
                    Label("Permits", systemImage: "leaf")
                }
            SavedAlertsView(appModel: appModel)
                .tabItem {
                    Label("Alerts", systemImage: "bell")
                }
        }
        .tint(KampColor.forest)
    }
}
