import SwiftUI

/// How dictated text is written: a ready-made style, or your own mix.
struct StyleView: View {
    @Binding var prefs: Prefs

    var body: some View {
        Form {
            Section {
                Text(TextCleaner.clean(Style.sample, prefs))
                    .font(.title3)
                    .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                    .animation(.snappy, value: prefs)
                    .accessibilityIdentifier("sample")
                Picker("Style", selection: Binding(
                    get: { Style.current(prefs) },
                    set: { if let style = $0 { prefs = style.apply(to: prefs) } })) {
                    ForEach(Style.allCases, id: \.self) { Text($0.rawValue).tag(Style?.some($0)) }
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden, edges: .top)
            } header: {
                Text("Your words will look like this")
            } footer: {
                if Style.current(prefs) == nil { Text("You've made your own mix. Pick a style to start over.") }
            }

            Section("Punctuation") {
                Picker("Commas", selection: $prefs.commas) {
                    Text("Automatic").tag(Prefs.Commas.auto)
                    Text("Only when I say \u{201C}comma\u{201D}").tag(Prefs.Commas.spoken)
                }
                Picker("Periods", selection: $prefs.periods) {
                    Text("Automatic").tag(Prefs.Periods.auto)
                    Text("Start a new line instead").tag(Prefs.Periods.newLine)
                    Text("Only when I say \u{201C}period\u{201D}").tag(Prefs.Periods.spoken)
                }
                if prefs.periods == .auto { Toggle("Period at the very end", isOn: $prefs.trailingPeriod) }
                Toggle("Question marks", isOn: $prefs.questionMarks)
                Toggle("Exclamation marks", isOn: $prefs.exclamations)
            }

            Section("Wording") {
                Toggle("All lowercase", isOn: $prefs.lowercase)
                Toggle("Remove um and uh", isOn: $prefs.removeFillers)
            }

            Section {
                ForEach(Self.commands, id: \.say) { LabeledContent("\u{201C}\($0.say)\u{201D}", value: $0.types) }
            } header: {
                Text("Say it to type it")
            } footer: {
                Text("These work in every style, so you can put a mark exactly where you want it.")
            }
        }
        .readableWidth()
        .navigationTitle("Style")
    }

    private static let commands = [
        (say: "comma", types: ","), (say: "period", types: "."), (say: "question mark", types: "?"),
        (say: "exclamation mark", types: "!"), (say: "new line", types: "Next line"), (say: "new paragraph", types: "Blank line"),
    ]
}
