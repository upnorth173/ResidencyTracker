import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct AdvancedToolsView: View {
    @Environment(\.modelContext) private var modelContext
    @Binding var isExpanded: Bool

    @State private var isEditingEntry = false
    @State private var isImportingDocument = false
    @State private var restoreMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            DisclosureHeader(title: "Advanced Tools", systemImage: "wrench.adjustable.fill", isExpanded: $isExpanded)
                .padding(.top, 10)
            if isExpanded {
                HStack(spacing: 12) {
                    Button { isImportingDocument = true } label: {
                        Label("Restore", systemImage: "arrow.up.doc")
                            .font(.subheadline.bold())
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }

                    Button { isEditingEntry = true } label: {
                        Label("Manage", systemImage: "pencil.circle.fill")
                            .font(.subheadline.bold())
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(Color.purple.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal)
            }
        }
        // Attached outside the conditional so collapsing the section can't dismiss them.
        .fileImporter(isPresented: $isImportingDocument, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let gotAccess = url.startAccessingSecurityScopedResource()
                defer { if gotAccess { url.stopAccessingSecurityScopedResource() } }
                do {
                    let added = try BackupManager.shared.restore(from: url, persister: SwiftDataPersister(modelContext: modelContext))
                    restoreMessage = localizedInflected("Restore complete. ^[\(added) entry](inflect: true) added; entries already present were kept.")
                } catch {
                    restoreMessage = error.localizedDescription
                }
            case .failure(let error):
                restoreMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: $isEditingEntry) {
            ManageEntriesView()
        }
        .alert("Restore", isPresented: Binding(get: { restoreMessage != nil }, set: { if !$0 { restoreMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(restoreMessage ?? "")
        }
    }
}
