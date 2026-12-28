#if DEBUG
import AppKit

/// Debug builds only: with NEURALYZER_SNAPSHOT=/path.png set, the app saves its own window
/// a few seconds after launch, so screens can be checked without screen recording access.
enum Snapshot {
    static func scheduleIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["NEURALYZER_SNAPSHOT"] else { return }
        let delay = Double(ProcessInfo.processInfo.environment["NEURALYZER_SNAPSHOT_DELAY"] ?? "") ?? 4
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            reportWindowButtons()
            guard let view = NSApp.windows.first(where: \.isVisible)?.contentView?.superview,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }

    /// Prints whether the close, minimise and zoom buttons can be seen and used.
    @MainActor private static func reportWindowButtons() {
        guard let window = NSApp.windows.first(where: \.isVisible) else { return report("no window") }
        for (name, kind) in [("close", NSWindow.ButtonType.closeButton), ("minimise", .miniaturizeButton), ("zoom", .zoomButton)] {
            let button = window.standardWindowButton(kind)
            let shown = button.map { !$0.isHiddenOrHasHiddenAncestor && $0.window != nil && $0.alphaValue > 0 } ?? false
            let frame = button.map { $0.convert($0.bounds, to: nil) } ?? .zero
            report("button \(name) shown=\(shown) enabled=\(button?.isEnabled ?? false) frame=\(frame)")
        }
    }

    private static func report(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }

    /// NEURALYZER_ROUTE=organize or recommended opens that screen at launch.
    @MainActor static var route: HomeRoute? {
        switch ProcessInfo.processInfo.environment["NEURALYZER_ROUTE"] {
        case "organize": .organize
        case "recommended": .recommended
        default: nil
        }
    }

    /// NEURALYZER_ASSUME_ACCESS=1 skips the Full Disk Access gate for layout checks.
    static var assumeAccess: Bool { ProcessInfo.processInfo.environment["NEURALYZER_ASSUME_ACCESS"] == "1" }
}
#endif
