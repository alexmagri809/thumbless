import SwiftUI

/// Names to spell right, and phrases to swap for exact text.
struct WordsView: View {
    @Binding var prefs: Prefs
    @State private var newWord = ""
    @State private var newSpoken = ""
    @State private var newWritten = ""

    var body: some View {
        Form {
            Section {
                ForEach(prefs.dictionary, id: \.self) { Text($0) }
                    .onDelete { prefs.dictionary.remove(atOffsets: $0) }
                HStack {
                    TextField("Add a name or term", text: $newWord).autocorrectionDisabled().onSubmit(addWord)
                    Button("Add", action: addWord).disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Names and terms")
            } footer: {
                Text("Thumbless already knows common tech names and slang. Add people, places and products it gets wrong.")
            }

            Section {
                ForEach(prefs.replacements) { r in
                    HStack {
                        Text(r.spoken)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityLabel("becomes")
                        Text(r.written)
                    }
                }
                .onDelete { prefs.replacements.remove(atOffsets: $0) }
                TextField("When I say, for example: my email", text: $newSpoken).autocorrectionDisabled()
                HStack {
                    TextField("Type this instead", text: $newWritten).autocorrectionDisabled().onSubmit(addShortcut)
                    Button("Add", action: addShortcut).disabled(newSpoken.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("Swipe left on anything to delete it.")
            }
        }
        .readableWidth()
        .navigationTitle("Words")
    }

    private func addWord() {
        let word = newWord.trimmingCharacters(in: .whitespaces)
        if !word.isEmpty, !prefs.dictionary.contains(word) { prefs.dictionary.append(word) }
        newWord = ""
    }

    private func addShortcut() {
        let spoken = newSpoken.trimmingCharacters(in: .whitespaces)
        guard !spoken.isEmpty else { return }
        prefs.replacements.append(Replacement(spoken: spoken, written: newWritten))
        newSpoken = ""
        newWritten = ""
    }
}
