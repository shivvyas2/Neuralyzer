import Foundation

public struct MoveRecord: Codable, Sendable, Hashable {
    public let from: String
    public let to: String
}

/// Everything one Organize moved, so it can be put back.
public struct OrganizeBatch: Codable, Sendable {
    public let date: Date
    public var moves: [MoveRecord]
    /// Folders made for this batch, removed again on undo when empty.
    public var created: [String]
}

public struct OrganizeReport: Sendable {
    public var moved = 0
    /// Names that could not be moved.
    public var failures: [String] = []
}

/// Moves files into their folders. Nothing is overwritten and every batch can be undone.
public actor Organizer {
    let env: ScanEnvironment
    let history: URL
    let guardian: SafetyGuard
    static let kept = 20

    public init(env: ScanEnvironment, history: URL? = nil) {
        self.env = env
        self.history = history ?? env.home.appendingPathComponent("Library/Application Support/Neuralyzer/organize-history.json")
        self.guardian = SafetyGuard(home: env.home)
    }

    public func apply(_ proposals: [Proposal]) -> OrganizeReport {
        let fm = FileManager.default
        var report = OrganizeReport()
        var batch = OrganizeBatch(date: env.now, moves: [], created: [])
        for p in proposals {
            guard allowed(p), fm.fileExists(atPath: p.url.path) else {
                report.failures.append(p.name)
                continue
            }
            do {
                batch.created += try makeFolder(p.destination)
                let target = freeName(for: p.url.lastPathComponent, in: p.destination)
                try fm.moveItem(at: p.url, to: target)
                batch.moves.append(MoveRecord(from: p.url.path, to: target.path))
                report.moved += 1
            } catch {
                report.failures.append(p.name)
            }
        }
        if !batch.moves.isEmpty { save(load() + [batch]) }
        return report
    }

    public func lastBatch() -> OrganizeBatch? { load().last }

    /// Puts the last batch back where it came from. A file that moved again since, or whose old spot is taken, stays.
    public func undoLast() -> OrganizeReport {
        let fm = FileManager.default
        var batches = load()
        guard let batch = batches.popLast() else { return OrganizeReport() }
        var report = OrganizeReport()
        for move in batch.moves.reversed() {
            let from = URL(fileURLWithPath: move.from)
            let to = URL(fileURLWithPath: move.to)
            guard fm.fileExists(atPath: to.path), !fm.fileExists(atPath: from.path) else {
                report.failures.append(to.lastPathComponent)
                continue
            }
            do {
                try fm.createDirectory(at: from.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: to, to: from)
                report.moved += 1
            } catch {
                report.failures.append(to.lastPathComponent)
            }
        }
        for path in batch.created.reversed() where isEmptyFolder(path) {
            try? fm.removeItem(atPath: path)
        }
        save(batches)
        return report
    }

    /// The source must sit in its inbox, and the folder must be inside home and outside the thing being moved.
    private func allowed(_ p: Proposal) -> Bool {
        let inboxes = OrganizePlanner.inboxes.map { env.home.appendingPathComponent($0).resolvingSymlinksInPath().standardizedFileURL.path }
        guard inboxes.contains(p.root.resolvingSymlinksInPath().standardizedFileURL.path), guardian.allows(p.url, root: p.root) else { return false }
        let source = p.url.resolvingSymlinksInPath().standardizedFileURL.path
        let folder = p.destination.standardizedFileURL.path
        let home = guardian.home.path
        guard folder.hasPrefix(home + "/"), folder != source, !folder.hasPrefix(source + "/") else { return false }
        return folder != p.url.deletingLastPathComponent().standardizedFileURL.path
    }

    /// Creates the folder and returns the paths that did not exist before, shallowest first.
    private func makeFolder(_ url: URL) throws -> [String] {
        let fm = FileManager.default
        var missing: [String] = []
        var cursor = url.standardizedFileURL
        while !fm.fileExists(atPath: cursor.path), cursor.path != "/" {
            missing.insert(cursor.path, at: 0)
            cursor = cursor.deletingLastPathComponent()
        }
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return missing
    }

    /// `name` if it is free in `folder`, else "name 2", "name 3", and so on.
    private func freeName(for name: String, in folder: URL) -> URL {
        let fm = FileManager.default
        var target = folder.appendingPathComponent(name)
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var n = 2
        while fm.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
            n += 1
        }
        return target
    }

    private func isEmptyFolder(_ path: String) -> Bool {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
        return names.allSatisfy { $0 == ".DS_Store" }
    }

    private func load() -> [OrganizeBatch] {
        guard let data = try? Data(contentsOf: history) else { return [] }
        return (try? JSONDecoder().decode([OrganizeBatch].self, from: data)) ?? []
    }

    private func save(_ batches: [OrganizeBatch]) {
        try? FileManager.default.createDirectory(at: history.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(Array(batches.suffix(Self.kept))) else { return }
        try? data.write(to: history, options: .atomic)
    }
}
