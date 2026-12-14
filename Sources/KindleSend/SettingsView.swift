import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            SecureField("Mot de passe", text: $model.password)
            Text("Le même mot de passe que dans KOReader › Calibre › Wireless settings. Laisse vide si tu n'en utilises pas.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 400, height: 140)
    }
}
