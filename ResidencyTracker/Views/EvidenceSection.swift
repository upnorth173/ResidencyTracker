import SwiftUI
import SwiftData
import PhotosUI
import QuickLook
import UniformTypeIdentifiers

/// Receipts, boarding passes, photos and notes supporting where you were on a day.
struct EvidenceSection: View {
    let dayKey: String

    @Environment(\.modelContext) private var modelContext
    @Query private var evidence: [Evidence]

    @State private var photoItem: PhotosPickerItem?
    @State private var isImportingFile = false
    @State private var isAddingNote = false
    @State private var noteText = ""
    @State private var previewURL: URL?
    @State private var errorMessage: String?

    init(dayKey: String) {
        self.dayKey = dayKey
        _evidence = Query(filter: #Predicate<Evidence> { $0.dayKey == dayKey }, sort: \Evidence.createdAt)
    }

    var body: some View {
        Section {
            ForEach(evidence, id: \.persistentModelID) { item in
                Button { preview(item) } label: {
                    Label {
                        VStack(alignment: .leading) {
                            Text(item.title ?? "Evidence").foregroundStyle(.primary)
                            if let note = item.note, item.data != nil {
                                Text(note).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: item.data == nil ? "note.text" : (item.isImage ? "photo" : "doc"))
                    }
                }
                .disabled(item.data == nil)
            }
            .onDelete { offsets in
                offsets.map { evidence[$0] }.forEach(modelContext.delete)
                try? modelContext.save()
            }

            Menu {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label("Photo or Screenshot", systemImage: "photo")
                }
                Button("File (PDF or Image)", systemImage: "doc") { isImportingFile = true }
                Button("Note", systemImage: "note.text") { isAddingNote = true }
            } label: {
                Label("Add Evidence", systemImage: "paperclip")
            }
        } header: {
            Text("Supporting Evidence")
        } footer: {
            Text("Attachments apply to the whole day and are listed in the PDF report and included in backups.")
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    add(title: "Photo", fileName: "Photo.jpg", contentType: UTType.jpeg.identifier, data: data)
                }
                photoItem = nil
            }
        }
        .fileImporter(isPresented: $isImportingFile, allowedContentTypes: [.pdf, .image]) { result in
            switch result {
            case .success(let url):
                let gotAccess = url.startAccessingSecurityScopedResource()
                defer { if gotAccess { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else {
                    errorMessage = "The file couldn't be read."
                    return
                }
                let type = UTType(filenameExtension: url.pathExtension)?.identifier
                add(title: url.deletingPathExtension().lastPathComponent, fileName: url.lastPathComponent, contentType: type, data: data)
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .alert("Add Note", isPresented: $isAddingNote) {
            TextField("e.g. Dinner receipt at hotel", text: $noteText)
            Button("Add") {
                let text = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { add(title: text) }
                noteText = ""
            }
            Button("Cancel", role: .cancel) { noteText = "" }
        }
        .alert("Couldn't Add Evidence", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .quickLookPreview($previewURL)
    }

    private func add(title: String, fileName: String? = nil, contentType: String? = nil, data: Data? = nil) {
        modelContext.insert(Evidence(dayKey: dayKey, title: title, fileName: fileName, contentType: contentType, data: data))
        try? modelContext.save()
    }

    /// Writes the attachment to a protected temporary file so Quick Look can show it.
    private func preview(_ item: Evidence) {
        guard let data = item.data else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(item.fileName ?? "Evidence")
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            previewURL = url
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension Evidence {
    var isImage: Bool {
        contentType.flatMap(UTType.init)?.conforms(to: .image) ?? false
    }
}
