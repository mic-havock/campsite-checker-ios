import SwiftUI

struct SettingsView: View {
    @Bindable var appModel: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                TextField("API base URL", text: $appModel.baseURLString)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Text(appModel.baseURLMessage)
                    .font(.footnote)
                    .foregroundStyle(appModel.client == nil ? .red : .secondary)
            } footer: {
                Text("Live API is https://api.kampscout.com/api. For a local ridb-backend, use http://127.0.0.1:3000/api in the simulator.")
            }
            Button("Use live API") {
                appModel.baseURLString = AppModel.defaultBaseURLString
            }
        }
        .navigationTitle("API")
        .toolbar {
            Button("Done") { dismiss() }
        }
    }
}

enum KampColor {
    static let forest = Color(red: 43.0 / 255.0, green: 76.0 / 255.0, blue: 28.0 / 255.0)
}
