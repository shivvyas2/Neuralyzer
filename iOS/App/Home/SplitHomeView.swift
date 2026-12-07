import NeuralyzerPhoneKit
import SwiftUI

/// What the sidebar can show in the detail column.
enum SidebarItem: Hashable {
    case home, recommended, cleanOtherApps, organize
    case category(PhoneCategory)
}

/// iPad at full width: categories in a sidebar, the chosen one beside it.
struct SplitHomeView: View {
    @Environment(PhoneStore.self) private var store
    @State private var selection: SidebarItem = .home
    @State private var visibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            Sidebar(selection: $selection)
                .navigationSplitViewColumnWidth(min: 290, ideal: 330, max: 380)
                .toolbar(.hidden, for: .navigationBar)
        } detail: {
            NavigationStack {
                detail.toolbar(.hidden, for: .navigationBar)
            }
            .id(selection)
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: store.categories) { _, categories in
            if case .category(let c) = selection, !categories.contains(c) { selection = .home }
        }
        .onChange(of: store.recommended.isEmpty) { _, empty in
            if empty && selection == .recommended { selection = .home }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .home: SplitOverview(selection: $selection)
        case .recommended: RecommendedView()
        case .cleanOtherApps: CleanOtherAppsView()
        case .organize: OrganizeView()
        case .category(let c): CategoryDetailView(category: c)
        }
    }
}

private struct Sidebar: View {
    @Environment(PhoneStore.self) private var store
    @Binding var selection: SidebarItem

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HomeHeader(titleSize: 30)
                ScanProgress()
                VStack(spacing: 4) {
                    row(.home, "Home", "square.grid.2x2", Theme.stone, size: "")
                    if !store.recommended.isEmpty {
                        let total = store.recommended.reduce(Int64(0)) { $0 + $1.bytes }
                        row(.recommended, "Recommended", "checkmark", Theme.yellow, size: aboutSize(total).replacingOccurrences(of: "About ", with: ""))
                    }
                    if !store.filing.isEmpty || store.canUndoOrganize {
                        row(.organize, "Organize", "folder", Theme.green, size: store.filing.isEmpty ? "" : "\(store.filing.count)")
                    }
                    ForEach(store.categories, id: \.self) { c in
                        row(.category(c), c.title, c.symbol, Theme.tint(for: c),
                            size: sizeLabel(c, in: store).replacingOccurrences(of: "About ", with: ""))
                    }
                    if !store.scanning && !store.results.isEmpty {
                        row(.cleanOtherApps, "Clean other apps", "square.stack.3d.up", .white, size: "")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private func row(_ item: SidebarItem, _ name: String, _ symbol: String, _ tint: Color, size: String) -> some View {
        let selected = selection == item
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let tile = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Button { selection = item } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 30, height: 30)
                    .background(tile.fill(selected ? .white : tint))
                    .overlay(tile.strokeBorder(Theme.ink, lineWidth: 1.2))
                Text(name)
                    .font(.system(size: 16, weight: selected ? .semibold : .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(size)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.ink.opacity(0.7))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(shape.fill(selected ? tint : .clear))
            .overlay(shape.strokeBorder(Theme.ink, lineWidth: selected ? 1.5 : 0))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// The Home cards in a wider grid; tapping one picks it in the sidebar.
private struct SplitOverview: View {
    @Environment(PhoneStore.self) private var store
    @Binding var selection: SidebarItem
    private let columns = [GridItem(.adaptive(minimum: 190), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                AccessNotice()
                if !store.recommended.isEmpty {
                    Button { selection = .recommended } label: { RecommendedCard() }
                        .buttonStyle(.plain)
                }
                if !store.filing.isEmpty || store.canUndoOrganize {
                    Button { selection = .organize } label: { OrganizeCard() }
                        .buttonStyle(.plain)
                }
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(store.categories, id: \.self) { category in
                        Button { selection = .category(category) } label: { CategoryCard(category: category) }
                            .buttonStyle(.plain)
                    }
                }
                if !store.scanning && !store.results.isEmpty {
                    Button { selection = .cleanOtherApps } label: { OnlyYouCard() }
                        .buttonStyle(.plain)
                }
            }
            .padding(24)
        }
    }
}
