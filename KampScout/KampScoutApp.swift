import SwiftUI

@main
struct KampScoutApp: App {
    @State private var appModel = AppModel()

    var body: some Scene {
        WindowGroup {
            SearchView(appModel: appModel)
        }
    }
}
