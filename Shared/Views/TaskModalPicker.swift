import SwiftUI

/// A form picker for task modals. Form pickers push a page, which needs a navigation stack that tvOS modals do not
/// have, and the tvOS menu style drops the label: tvOS gets a row with the label and value that opens the choices.
struct TaskModalPicker<Value: Hashable, Label: View>: View {
    @Binding var selection: Value
    let choices: [(value: Value, title: String)]
    @ViewBuilder var label: () -> Label

    var body: some View {
        Picker(selection: $selection) {
            options
        } label: {
            label()
        }
    }

    private var options: some View {
        ForEach(choices.indices, id: \.self) { index in
            Text(verbatim: choices[index].title).tag(choices[index].value)
        }
    }
}

extension TaskModalPicker where Label == Text {
    init(_ title: LocalizedStringKey, selection: Binding<Value>, choices: [(value: Value, title: String)]) {
        self.init(selection: selection, choices: choices) { Text(title) }
    }

    init(verbatim title: String, selection: Binding<Value>, choices: [(value: Value, title: String)]) {
        self.init(selection: selection, choices: choices) { Text(verbatim: title) }
    }
}
