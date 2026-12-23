import SwiftUI

struct SettingsView: View {
    @Binding var prefs: Prefs
    @State private var apiKey = Keychain.get("apiKey") ?? ""

    var body: some View {
        Form {
            Section("Keyboard") {
                Toggle("Capitalize sentences", isOn: $prefs.autoCapitalize)
                Toggle("Double space types a period", isOn: $prefs.doubleSpacePeriod)
                Toggle("Suggestions", isOn: $prefs.suggestions)
                Toggle("Haptic feedback", isOn: $prefs.haptics)
            }
            Section("Microphone") {
                Stepper("Keep ready for \(prefs.sessionMinutes) min", value: $prefs.sessionMinutes, in: 1...60)
            }
            Section {
                Toggle("AI cleanup", isOn: $prefs.aiCleanup)
                if prefs.aiCleanup { SecureField("Groq API key", text: $apiKey) }
            } footer: {
                Text("Rewrites rambling speech into clean sentences. This sends your text to Groq and needs your own key. Everything else stays on this iPhone.")
            }
        }
        .readableWidth()
        .navigationTitle("Settings")
        .onChange(of: apiKey) { _, new in Keychain.set(new, for: "apiKey") }
    }
}

extension View {
    /// Keeps lists comfortable to read on wide screens, such as an open iPhone Duo.
    func readableWidth() -> some View {
        frame(maxWidth: 640).frame(maxWidth: .infinity).background(Color(.systemGroupedBackground))
    }
}
