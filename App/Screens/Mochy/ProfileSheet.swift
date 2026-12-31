import PhotosUI
import SwiftUI

/// Changes the name and picture on the card. Both stay on this iPhone.
struct ProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = Pref.profileName.text
    @State private var pick: PhotosPickerItem?
    private let profile = Profile.shared

    var body: some View {
        SheetFrame(title: "Edit profile") {
            VStack(spacing: 14) {
                PhotosPicker(selection: $pick, matching: .images) { Avatar(size: 104).overlay(Circle().strokeBorder(.white, lineWidth: 2)) }
                    .accessibilityLabel("Choose a picture")
                if profile.photo != nil { Button("Remove picture") { profile.setPhoto(nil) }.type(13, .semibold, em: -0.02).foregroundStyle(.white.opacity(0.6)) }
                TextField("Username", text: $name, prompt: Text("Username").foregroundStyle(.white.opacity(0.4)))
                    .type(17, .semibold, em: -0.03).foregroundStyle(.white).multilineTextAlignment(.center).submitLabel(.done).autocorrectionDisabled()
                    .frame(height: 52).background(.white.opacity(0.07), in: Capsule())
                    .accessibilityIdentifier("profile-name")
                Text("Mochy will never store your data online!").type(12.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5))
                WideButton(title: "Done") {
                    Prefs.shared.set(.profileName, String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)))
                    dismiss()
                }
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
        }
        .onChange(of: pick) { _, item in
            Task { if let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) { profile.setPhoto(image) } }
        }
    }
}
