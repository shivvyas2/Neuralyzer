import AppKit
import NeuralyzerKit
import SwiftUI

extension FileKind {
    var symbol: String {
        switch self {
        case .screenshot: "camera.viewfinder"
        case .screenRecording: "record.circle"
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        case .document: "doc.text"
        case .spreadsheet: "tablecells"
        case .presentation: "rectangle.on.rectangle"
        case .book: "book"
        case .archive: "archivebox"
        case .font: "textformat"
        case .design: "paintbrush"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .project: "hammer"
        case .folder: "folder"
        case .other: "doc"
        }
    }
}

/// "Documents › Money › Paystubs", read from the home folder down.
func folderTitle(_ url: URL) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
    let path = url.standardizedFileURL.path
    let shown = path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1)) : path
    return shown.split(separator: "/").joined(separator: " › ")
}

/// What waits in Downloads and on the Desktop, on Home.
struct OrganizeCard: View {
    @Environment(ScanStore.self) private var store
    @State private var hovering = false

    var body: some View {
        let groups = store.organizeGroups
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Organize").font(Theme.title(28)).foregroundStyle(Theme.ink)
                Text(store.proposals.isEmpty ? "Nothing waiting" : "\(store.proposals.count) to file")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            Spacer(minLength: 20)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(groups.prefix(4), id: \.folder) { group in
                    HStack(spacing: 18) {
                        Text(folderTitle(group.folder)).lineLimit(1).truncationMode(.head)
                        Spacer(minLength: 12)
                        Text("\(group.items.count)").monospacedDigit()
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.ink.opacity(0.75))
                }
            }
            .frame(maxWidth: 420)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.green))
        .overlay(shape.strokeBorder(Theme.ink, lineWidth: 2))
        .offset(y: hovering ? -3 : 0)
        .shadow(color: .black.opacity(hovering ? 0.14 : 0.07), radius: hovering ? 16 : 10, y: 6)
        .animation(.smooth(duration: 0.2), value: hovering)
        .onHover { hovering = $0 }
        .contentShape(shape)
    }
}

/// Every waiting file under the folder it would move to; one button moves what is checked.
struct OrganizeView: View {
    @Environment(ScanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    @State private var failures: [String] = []

    var body: some View {
        let groups = store.organizeGroups
        let selected = store.proposals.filter { store.organizeSelection.contains($0.id) }
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .center, spacing: 16) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold)).frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.green))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.ink, lineWidth: 1.5))
                .foregroundStyle(Theme.ink)
                Text("Organize").font(Theme.title(34))
                Spacer()
                if store.canUndoOrganize {
                    Button("Undo Last") { run { await store.undoOrganize() } }.buttonStyle(QuietButtonStyle()).disabled(working)
                }
                if !store.proposals.isEmpty {
                    Button(allSelected ? "Select None" : "Select All") { store.selectAllProposals(!allSelected) }
                        .buttonStyle(QuietButtonStyle())
                }
            }
            if store.proposals.isEmpty {
                Text("Downloads and Desktop are tidy").font(.system(size: 16)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(groups, id: \.folder) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(folderTitle(group.folder)).font(.system(size: 16, weight: .semibold)).lineLimit(1).truncationMode(.head)
                                    Spacer()
                                    Text("\(group.items.count)").font(.system(size: 14)).foregroundStyle(.secondary).monospacedDigit()
                                }
                                ForEach(group.items) { item in
                                    ProposalRow(item: item, selected: store.organizeSelection.contains(item.id))
                                }
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }
                .scrollIndicators(.hidden)
            }
            HStack {
                if !failures.isEmpty {
                    Text("Could not move \(failures.count)").font(.system(size: 14)).foregroundStyle(.orange)
                }
                Spacer()
                Button {
                    run { await store.organize(selected) }
                } label: {
                    if working { ProgressView().controlSize(.small).frame(width: 70) } else { Text("Organize \(selected.count)") }
                }
                .buttonStyle(PillButtonStyle())
                .disabled(selected.isEmpty || working)
            }
        }
        .padding(.horizontal, 44)
        .padding(.top, 36)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background)
        .navigationBarBackButtonHidden()
        .toolbar(.hidden, for: .windowToolbar)
    }

    private var allSelected: Bool {
        !store.proposals.isEmpty && store.proposals.allSatisfy { store.organizeSelection.contains($0.id) }
    }

    private func run(_ work: @escaping () async -> OrganizeReport) {
        working = true
        Task {
            failures = await work().failures
            working = false
        }
    }
}

struct ProposalRow: View {
    @Environment(ScanStore.self) private var store
    let item: Proposal
    let selected: Bool

    var body: some View {
        Button { store.toggle(item) } label: {
            HStack(spacing: 14) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19))
                    .foregroundStyle(selected ? Color.primary : Color.secondary.opacity(0.5))
                Image(systemName: item.kind.symbol)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.green))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.ink, lineWidth: 1.5))
                Text(item.name)
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 16)
                Text(formatBytes(item.bytes))
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .surface()
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Choose Folder…") { chooseFolder() }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.fileExists(atPath: item.destination.path) ? item.destination : item.destination.deletingLastPathComponent()
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { store.retarget(item, to: url) }
    }
}
