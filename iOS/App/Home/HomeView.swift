import NeuralyzerPhoneKit
import SwiftUI

/// A stack on iPhone and narrow iPad windows, a sidebar and detail on a full iPad screen.
struct HomeView: View {
    @Environment(PhoneStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Group {
            if sizeClass == .regular {
                SplitHomeView()
            } else {
                StackHomeView()
            }
        }
        .onAppear { if store.results.isEmpty && !store.scanning { store.scan() } }
    }
}

struct StackHomeView: View {
    @Environment(PhoneStore.self) private var store
    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HomeHeader(titleSize: 36)
                    ScanProgress()
                    AccessNotice()
                    if !store.recommended.isEmpty {
                        NavigationLink(value: Route.recommended) { RecommendedCard() }
                            .buttonStyle(.plain)
                    }
                    if !store.filing.isEmpty || store.canUndoOrganize {
                        NavigationLink(value: Route.organize) { OrganizeCard() }
                            .buttonStyle(.plain)
                    }
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(store.categories, id: \.self) { category in
                            NavigationLink(value: category) { CategoryCard(category: category) }
                                .buttonStyle(.plain)
                        }
                    }
                    if !store.scanning && !store.results.isEmpty {
                        NavigationLink(value: Route.cleanOtherApps) { OnlyYouCard() }
                            .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .navigationDestination(for: PhoneCategory.self) { CategoryDetailView(category: $0) }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .recommended: RecommendedView()
                case .cleanOtherApps: CleanOtherAppsView()
                case .organize: OrganizeView()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

/// The app name, disk usage and the Scan button.
struct HomeHeader: View {
    @Environment(PhoneStore.self) private var store
    var titleSize: CGFloat

    var body: some View {
        let disk = store.disk
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Neuralyzer").font(Theme.title(titleSize))
                Text("\(formatted(disk.total - disk.free)) used of \(formatted(disk.total))")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Scan") { store.scan() }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.ink))
                .disabled(store.scanning)
                .opacity(store.scanning ? 0.4 : 1)
        }
        .padding(.top, 8)
    }
}

struct ScanProgress: View {
    @Environment(PhoneStore.self) private var store

    var body: some View {
        if store.scanning {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: store.progress).tint(Theme.ink)
                Text(store.progress < 0.55 ? "Reading your photos" : store.progress < 0.7 ? "Checking iCloud Drive and contacts" : "Looking for similar photos")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }
}

struct AccessNotice: View {
    @Environment(PhoneStore.self) private var store

    var body: some View {
        switch store.photosAccess {
        case .denied, .restricted:
            VStack(alignment: .leading, spacing: 10) {
                Text("Neuralyzer needs Photos access to find duplicates.").font(.system(size: 15, weight: .medium))
                Button("Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                    .buttonStyle(InkButtonStyle())
            }
        case .limited:
            Text("Neuralyzer can see only the photos you chose.").font(.system(size: 14)).foregroundStyle(.secondary)
        default:
            EmptyView()
        }
    }
}

func formatted(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
