import SwiftUI

/// A form row that opens a searchable list of US states and countries.
struct LocationPicker: View {
    let title: String
    @Binding var selection: String?
    /// Shown as the "no selection" choice, e.g. "Keep current name". Nil requires a selection.
    var noneLabel: String? = nil
    /// Extra names to offer first, e.g. an entry's current value that isn't in the catalog.
    var extraOptions: [String] = []

    var body: some View {
        NavigationLink {
            LocationPickerList(selection: $selection, noneLabel: noneLabel, options: extraOptions + LocationCatalog.allNames)
                .navigationTitle(title)
        } label: {
            LabeledContent(title, value: selection ?? noneLabel ?? "Select")
        }
    }
}

private struct LocationPickerList: View {
    @Binding var selection: String?
    let noneLabel: String?
    let options: [String]

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private var filtered: [String] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? options : options.filter { $0.localizedStandardContains(query) }
    }

    var body: some View {
        List {
            if let noneLabel, searchText.isEmpty {
                row(noneLabel, value: nil)
            }
            ForEach(filtered, id: \.self) { name in
                row(name, value: name)
            }
        }
        .searchable(text: $searchText, prompt: "State or country")
    }

    private func row(_ label: String, value: String?) -> some View {
        Button {
            selection = value
            dismiss()
        } label: {
            HStack {
                Text(label).foregroundStyle(.primary)
                Spacer()
                if selection == value {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                }
            }
        }
        .accessibilityAddTraits(selection == value ? .isSelected : [])
    }
}
