import Foundation

/// One loose file in the granted folder, and the folder inside it where the file belongs.
public struct FileProposal: Identifiable, Sendable, Hashable {
    public let url: URL
    public let name: String
    public let bytes: Int64
    public let symbol: String
    /// The folder it would move into, inside the granted folder.
    public let destination: URL
    /// False when two folders fit equally, so the row starts unchecked.
    public let confident: Bool

    public var id: String { url.path }
}

/// One move, with paths relative to the granted folder so it can be undone in a later session.
public struct OrganizeMove: Codable, Sendable, Hashable {
    public let from: String
    public let to: String
}

private let kindFolders: [(folder: String, symbol: String, extensions: Set<String>)] = [
    ("Pictures", "photo", ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tiff", "tif", "bmp", "dng", "svg"]),
    ("Videos", "film", ["mov", "mp4", "m4v", "mkv", "avi", "webm"]),
    ("Audio", "waveform", ["mp3", "m4a", "aac", "wav", "aiff", "flac", "ogg"]),
    ("Books", "book", ["epub", "mobi", "azw3"]),
    ("Archives", "archivebox", ["zip", "tar", "gz", "tgz", "7z", "rar"]),
]

private let paperExtensions: Set<String> = ["pdf", "doc", "docx", "pages", "txt", "rtf", "md", "xls", "xlsx", "numbers", "csv", "ppt", "pptx", "key"]

/// Subjects a paper can be about: the folder name, names an existing folder may already use, and words in a file name.
private let topics: [(name: String, aliases: Set<String>, words: Set<String>)] = [
    ("Money", ["money", "finance", "finances"], ["invoice", "receipt", "statement", "paystub", "payslip", "paycheck", "tax", "taxe", "1099", "refund", "bill"]),
    ("Home", ["home", "housing", "apartment"], ["lease", "rental", "tenant", "landlord", "utility", "renter"]),
    ("Career", ["career", "jobs"], ["resume", "cv", "coverletter", "interview"]),
    ("Travel", ["travel", "trips"], ["itinerary", "boarding", "flight", "ticket", "booking", "eticket"]),
    ("Health", ["health", "medical"], ["vaccination", "vaccine", "immunization", "prescription", "medical"]),
    ("Education", ["education", "school", "university", "college"], ["transcript", "diploma", "syllabu", "tuition", "degree", "coursework", "homework"]),
    ("Identity", ["identity", "immigration", "ids"], ["passport", "visa", "i20", "i94", "i765"]),
]

private let genericWords: Set<String> = [
    "copy", "copie", "final", "document", "file", "image", "photo", "picture", "screenshot", "screen", "download", "untitled",
    "general", "misc", "archive", "draft", "scan", "version", "with", "from", "this", "that", "your", "data", "note", "docs",
    "other", "stuff", "temp", "test", "backup", "export", "import", "folder", "item", "video", "audio", "book",
]

/// Lower case words in a name, with a trailing "s" dropped so plurals match.
func organizeTokens(_ name: String) -> Set<String> {
    let parts = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    var out = Set(parts.filter { $0.count >= 2 }.map { $0.count > 4 && $0.hasSuffix("s") ? String($0.dropLast()) : $0 })
    for (a, b) in zip(parts, parts.dropFirst()) where a.count == 1 && b.allSatisfy(\.isNumber) { out.insert(a + b) }
    return out
}

/// Where each loose file at the top of `folder` belongs. A folder already there whose name shares a word with the
/// file comes first, then a topic folder for papers, then a folder for the kind of file. Files that fit nowhere stay.
public func organizeProposals(in folder: URL, now: Date = Date()) -> [FileProposal] {
    let fm = FileManager.default
    let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey]
    let top = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? [])
        .map { folder.appendingPathComponent($0.lastPathComponent) }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }

    // Folders two levels down, with the words of their own names.
    var folders: [(url: URL, depth: Int, words: Set<String>)] = []
    func collect(_ url: URL, depth: Int) {
        guard depth <= 2 else { return }
        for child in ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? [])
            .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let v = try? child.resourceValues(forKeys: keys)
            guard v?.isDirectory == true, v?.isPackage != true else { continue }
            let here = url.appendingPathComponent(child.lastPathComponent, isDirectory: true)
            let words = organizeTokens(child.lastPathComponent).filter { $0.count >= 4 && !genericWords.contains($0) && !$0.allSatisfy(\.isNumber) }
            folders.append((here, depth, words))
            collect(here, depth: depth + 1)
        }
    }
    collect(folder, depth: 1)
    func existing(_ names: Set<String>) -> URL? {
        folders.filter { names.contains($0.url.lastPathComponent.lowercased()) }.min { $0.depth < $1.depth }?.url
    }

    var out: [FileProposal] = []
    for url in top {
        let v = try? url.resourceValues(forKeys: keys)
        guard v?.isRegularFile == true else { continue }
        // Still being written.
        if let modified = v?.contentModificationDate, now.timeIntervalSince(modified) < 60 { continue }
        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let lower = name.lowercased()
        let tokens = organizeTokens(url.deletingPathExtension().lastPathComponent).subtracting(genericWords)
        let kind = kindFolders.first { $0.extensions.contains(ext) }
        let isPaper = paperExtensions.contains(ext)

        var destination: URL?
        var confident = true
        var symbol = kind?.symbol ?? (isPaper ? "doc.text" : "doc")
        let matches = folders.map { ($0, $0.words.intersection(tokens).count) }.filter { $0.1 > 0 }
            .sorted { ($0.1, -$0.0.depth, $1.0.url.path) > ($1.1, -$1.0.depth, $0.0.url.path) }
        if let best = matches.first {
            destination = best.0.url
            confident = !(matches.count > 1 && matches[1].1 == best.1 && matches[1].0.depth == best.0.depth)
        } else if kind?.folder == "Pictures", lower.hasPrefix("screenshot") || lower.hasPrefix("screen shot") {
            destination = existing(["screenshots"]) ?? folder.appendingPathComponent("Screenshots")
            symbol = "camera.viewfinder"
        } else if kind?.folder == "Videos", lower.hasPrefix("screen recording") || lower.hasPrefix("screenrecording") {
            destination = existing(["screen recordings"]) ?? folder.appendingPathComponent("Screen Recordings")
            symbol = "record.circle"
        } else if isPaper, let topic = topics.first(where: { !$0.words.isDisjoint(with: tokens) }) {
            destination = existing(topic.aliases) ?? folder.appendingPathComponent(topic.name)
        } else if let kind {
            destination = existing([kind.folder.lowercased()]) ?? folder.appendingPathComponent(kind.folder)
            confident = kind.folder != "Archives"
        }
        guard let destination else { continue }
        out.append(FileProposal(url: url, name: name, bytes: Int64(v?.fileSize ?? 0), symbol: symbol, destination: destination, confident: confident))
    }
    return out
}

/// Path of `url` below `root`, or nil when it is not inside.
func relativePath(_ url: URL, in root: URL) -> String? {
    let path = url.standardizedFileURL.path
    let base = root.standardizedFileURL.path
    guard path.hasPrefix(base + "/") else { return nil }
    return String(path.dropFirst(base.count + 1))
}

/// Moves each file into its folder. Nothing is overwritten: a taken name gets " 2", " 3", and so on.
/// Only files directly in `root` move, and only into folders inside it.
public func organize(_ proposals: [FileProposal], in root: URL,
                     move: (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }) -> (moves: [OrganizeMove], failed: [String]) {
    let fm = FileManager.default
    var moves: [OrganizeMove] = []
    var failed: [String] = []
    for p in proposals {
        guard let from = relativePath(p.url, in: root), !from.contains("/"), relativePath(p.destination, in: root) != nil,
              fm.fileExists(atPath: p.url.path) else {
            failed.append(p.name)
            continue
        }
        do {
            try fm.createDirectory(at: p.destination, withIntermediateDirectories: true)
            let ext = (p.name as NSString).pathExtension
            let stem = (p.name as NSString).deletingPathExtension
            var target = p.destination.appendingPathComponent(p.name)
            var n = 2
            while fm.fileExists(atPath: target.path) {
                target = p.destination.appendingPathComponent(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
                n += 1
            }
            try move(p.url, target)
            moves.append(OrganizeMove(from: from, to: relativePath(target, in: root) ?? target.lastPathComponent))
        } catch {
            failed.append(p.name)
        }
    }
    return (moves, failed)
}

/// Puts a batch back. A file that moved again since, or whose old spot is taken, stays. Folders left empty are removed.
/// Returns how many went back.
public func undoOrganize(_ moves: [OrganizeMove], in root: URL,
                         move: (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }) -> Int {
    let fm = FileManager.default
    var count = 0
    for m in moves.reversed() {
        let from = root.appendingPathComponent(m.from)
        let to = root.appendingPathComponent(m.to)
        guard fm.fileExists(atPath: to.path), !fm.fileExists(atPath: from.path), (try? move(to, from)) != nil else { continue }
        count += 1
        let parent = to.deletingLastPathComponent()
        if parent.standardizedFileURL.path != root.standardizedFileURL.path,
           let left = try? fm.contentsOfDirectory(atPath: parent.path), left.allSatisfy({ $0 == ".DS_Store" }) {
            try? fm.removeItem(at: parent)
        }
    }
    return count
}
