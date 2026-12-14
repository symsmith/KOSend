import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            SecureField("Password", text: $model.password)
            Text("The same password as in KOReader › Calibre › Wireless settings. Leave empty if you don't use one.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 400, height: 140)
    }
}
