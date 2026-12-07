import NeuralyzerPhoneKit
import SwiftUI

/// "Work › Acme", read from the granted folder down.
private func folderTitle(_ proposal: FileProposal) -> String {
    let root = proposal.url.deletingLastPathComponent().standardizedFileURL.path
    let path = proposal.destination.standardizedFileURL.path
    let shown = path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : proposal.destination.lastPathComponent
    return shown.split(separator: "/").joined(separator: " › ")
}

/// Loose files in the iCloud Drive folder, on Home.
struct OrganizeCard: View {
    @Environment(PhoneStore.self) private var store

    var body: some View {
        let groups = store.filingGroups
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            Text("Organize").font(Theme.title(26)).foregroundStyle(Theme.ink)
            Text(store.filing.isEmpty ? "Nothing waiting" : "\(store.filing.count) to file")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(groups.prefix(4), id: \.title) { group in
                    HStack {
                        Text(group.title).lineLimit(1).truncationMode(.head)
                        Spacer(minLength: 8)
                        Text("\(group.items.count)").monospacedDigit()
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.ink.opacity(0.75))
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.green))
        .overlay(shape.strokeBorder(Theme.ink, lineWidth: 2))
    }
}

/// Every loose file under the folder it would move to; one button moves what is checked.
struct OrganizeView: View {
    @Environment(PhoneStore.self) private var store
    @State private var working = false
    @State private var failed = 0

    var body: some View {
        let selected = store.filing.filter { store.filingSelection.contains($0.id) }
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Organize").font(Theme.title(34))
                        Spacer()
                        if store.canUndoOrganize {
                            Button("Undo Last") { run { await store.undoOrganize(); return 0 } }
                                .font(.system(size: 15, weight: .semibold)).disabled(working)
                        }
                    }
                    if store.filing.isEmpty {
                        Text("Your folder is tidy").font(.system(size: 16)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(.top, 60)
                    }
                    ForEach(store.filingGroups, id: \.title) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(group.title).font(.system(size: 16, weight: .semibold)).lineLimit(1).truncationMode(.head)
                                Spacer()
                                Text("\(group.items.count)").font(.system(size: 14)).foregroundStyle(.secondary).monospacedDigit()
                            }
                            ForEach(group.items) { row($0) }
                        }
                    }
                }
                .frame(maxWidth: 700, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(20)
            }
            VStack(spacing: 8) {
                Button(working ? "Organizing" : "Organize \(selected.count)") { run { await store.organizeFiles(selected) } }
                    .buttonStyle(InkButtonStyle())
                    .disabled(selected.isEmpty || working)
                if failed > 0 {
                    Text("Could not move \(failed)").font(.system(size: 12)).foregroundStyle(.orange)
                }
            }
            .readableWidth(520)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
    }

    private func run(_ work: @escaping () async -> Int) {
        working = true
        Task {
            failed = await work()
            working = false
        }
    }

    private func row(_ file: FileProposal) -> some View {
        let selected = store.filingSelection.contains(file.id)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(spacing: 12) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.system(size: 20)).foregroundStyle(Theme.ink)
            Image(systemName: file.symbol).font(.system(size: 15)).foregroundStyle(Theme.ink).frame(width: 24)
            Text(file.name).font(.system(size: 15, weight: .medium)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Text(formatted(file.bytes)).font(.system(size: 14)).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(shape.fill(.white))
        .overlay(shape.strokeBorder(Theme.ink, lineWidth: 1.5))
        .contentShape(shape)
        .onTapGesture { store.toggleFiling(file.id) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits([.isButton])
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

extension PhoneStore {
    /// Proposals grouped by the folder they move to, biggest group first.
    var filingGroups: [(title: String, items: [FileProposal])] {
        Dictionary(grouping: filing, by: folderTitle)
            .map { (title: $0.key, items: $0.value.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) }
            .sorted { ($0.items.count, $1.title) > ($1.items.count, $0.title) }
    }
}
