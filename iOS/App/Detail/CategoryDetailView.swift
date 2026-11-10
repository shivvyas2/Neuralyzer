import NeuralyzerPhoneKit
import Photos
import SwiftUI

struct CategoryDetailView: View {
    @Environment(PhoneStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let category: PhoneCategory
    @State private var confirmFiles = false
    @State private var confirmContacts = false

    var body: some View {
        let content = store.results[category] ?? CategoryContent()
        let isPhotos = !content.photoGroups.isEmpty || !content.photos.isEmpty
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(category.title).font(Theme.title(34))
                    if isPhotos {
                        PhotoGridView(content: content)
                    } else if !content.fileGroups.isEmpty || !content.files.isEmpty {
                        FileListView(content: content)
                    } else {
                        ContactListView(groups: content.contactGroups)
                    }
                }
                .frame(maxWidth: isPhotos ? .infinity : 700, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(20)
            }
            actionBar(content)
        }
        .onChange(of: content.isEmpty) { _, empty in if empty { dismiss() } }
        .confirmationDialog("Move \(selectedFiles(content)) files to the Trash?", isPresented: $confirmFiles, titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) { Task { _ = await store.trashFiles(in: category) } }
        }
        .confirmationDialog("Merge and delete \(deletedContacts(content)) contacts?", isPresented: $confirmContacts, titleVisibility: .visible) {
            Button("Merge") { Task { _ = await store.mergeContacts() } }
        } message: {
            Text("Their details move into the contact that stays. A backup is saved in Files, in the Neuralyzer folder.")
        }
    }

    @ViewBuilder
    private func actionBar(_ content: CategoryContent) -> some View {
        Group {
            if category == .contacts {
                Button("Merge \(selectedGroups(content))") { confirmContacts = true }
                    .disabled(selectedGroups(content) == 0)
            } else if category == .icloudDuplicates || category == .icloudLarge {
                Button("Delete \(formatted(selectedBytes(content)))") { confirmFiles = true }
                    .disabled(selectedFiles(content) == 0)
            } else {
                VStack(spacing: 8) {
                    Button("Delete \(aboutSize(selectedBytes(content)))") { Task { _ = await store.deletePhotos(in: category) } }
                        .disabled(selectedBytes(content) == 0)
                    Text("Space frees after Recently Deleted is emptied.").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(InkButtonStyle())
        .readableWidth(520)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func selectedBytes(_ c: CategoryContent) -> Int64 {
        (c.photos + c.photoGroups.flatMap(\.others)).filter { store.selection.contains($0.id) }.reduce(0) { $0 + estimatedBytes($1) }
            + (c.files + c.fileGroups.flatMap(\.others)).filter { store.selection.contains($0.id) }.reduce(0) { $0 + $1.bytes }
    }

    private func selectedFiles(_ c: CategoryContent) -> Int {
        (c.files + c.fileGroups.flatMap(\.others)).filter { store.selection.contains($0.id) }.count
    }

    private func deletedContacts(_ c: CategoryContent) -> Int {
        c.contactGroups.filter { store.selection.contains($0.keep.id) }.reduce(0) { $0 + $1.others.count }
    }

    private func selectedGroups(_ c: CategoryContent) -> Int {
        c.contactGroups.filter { store.selection.contains($0.keep.id) }.count
    }
}
