import Foundation
import PDFKit

/// One file or folder waiting in Downloads or on the Desktop, and the folder it belongs in.
public struct Proposal: Identifiable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let url: URL
    /// The inbox it sits in. The safety guard checks against this.
    public let root: URL
    public let bytes: Int64
    public let kind: FileKind
    /// The folder it would move into.
    public let destination: URL
    /// False when the folder is only a fallback, so the row starts unchecked.
    public let confident: Bool

    public init(id: String, name: String, url: URL, root: URL, bytes: Int64, kind: FileKind, destination: URL, confident: Bool) {
        self.id = id
        self.name = name
        self.url = url
        self.root = root
        self.bytes = bytes
        self.kind = kind
        self.destination = destination
        self.confident = confident
    }

    public func moving(to folder: URL) -> Proposal {
        Proposal(id: id, name: name, url: url, root: root, bytes: bytes, kind: kind, destination: folder, confident: true)
    }
}

/// A subject a document can be about, with the words that give it away.
struct Topic: Sendable {
    let name: String
    /// Existing folder names that already mean this topic.
    let aliases: Set<String>
    /// Words in a file name.
    let words: Set<String>
    /// Phrases in the text of the first pages.
    let phrases: [String]

    static let all: [Topic] = [
        Topic(name: "Money", aliases: ["money", "finance", "finances", "financial"],
              words: ["invoice", "receipt", "statement", "paystub", "payslip", "paycheck", "tax", "taxe", "1099", "refund", "bill"],
              phrases: ["earnings statement", "pay period", "invoice", "receipt", "amount due", "account statement", "total due", "form w-2", "tax return"]),
        Topic(name: "Home", aliases: ["home", "housing", "house", "apartment"],
              words: ["lease", "rental", "tenant", "landlord", "utility", "renter"],
              phrases: ["lease agreement", "tenant", "landlord", "security deposit", "service address"]),
        Topic(name: "Career", aliases: ["career", "jobs", "job search"],
              words: ["resume", "cv", "coverletter", "interview"],
              phrases: ["curriculum vitae", "work experience", "offer of employment", "cover letter"]),
        Topic(name: "Travel", aliases: ["travel", "trips"],
              words: ["itinerary", "boarding", "flight", "ticket", "booking", "eticket"],
              phrases: ["boarding pass", "itinerary", "confirmation code", "flight number", "check-in"]),
        Topic(name: "Health", aliases: ["health", "medical"],
              words: ["vaccination", "vaccine", "immunization", "prescription", "medical"],
              phrases: ["immunization", "vaccin", "patient name", "diagnosis", "prescription"]),
        Topic(name: "Education", aliases: ["education", "school", "university", "college"],
              words: ["transcript", "diploma", "syllabu", "tuition", "degree", "coursework", "homework"],
              phrases: ["official transcript", "unofficial transcript", "tuition", "course syllabus", "grade point average"]),
        Topic(name: "Identity", aliases: ["identity", "immigration", "ids", "id documents"],
              words: ["passport", "visa", "i20", "i94", "i765", "usci"],
              phrases: ["uscis", "department of homeland security", "passport number", "notice of action", "driver license"]),
    ]
}

/// Lower case words in a name, longer than three letters, with a trailing "s" dropped so plurals match.
func nameTokens(_ name: String) -> Set<String> {
    let parts = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    var out = Set<String>()
    for p in parts {
        guard p.count >= 2 else { continue }
        out.insert(p.count > 4 && p.hasSuffix("s") ? String(p.dropLast()) : p)
    }
    // "i-20" and "w-2" read better joined.
    for (a, b) in zip(parts, parts.dropFirst()) where a.count == 1 && b.allSatisfy(\.isNumber) { out.insert(a + b) }
    return out
}

/// Words too common to say where a file belongs.
let genericWords: Set<String> = [
    "copy", "copie", "final", "document", "file", "image", "photo", "picture", "screenshot", "screen", "download",
    "untitled", "general", "misc", "archive", "draft", "scan", "version", "with", "from", "this", "that", "your",
    "data", "note", "docs", "other", "stuff", "temp", "test", "backup", "export", "import", "folder", "item",
]

/// The folders a person already keeps under Documents, so new files can join them.
struct FolderIndex: Sendable {
    struct Entry: Sendable {
        let url: URL
        let depth: Int
        /// Tokens of this folder's own name.
        let own: Set<String>
        /// Tokens of every folder name on the way down to it.
        let path: Set<String>
    }

    let root: URL
    let entries: [Entry]

    static let skipped: Set<String> = ["archive", "apps", "copies", "duplicates", "unsorted", "node_modules"]

    init(root: URL, ownerWords: Set<String>, maxDepth: Int = 4) {
        self.root = root
        var entries: [Entry] = []
        func walk(_ url: URL, depth: Int, inherited: Set<String>) {
            guard depth <= maxDepth, entries.count < 4000 else { return }
            for found in children(of: url).sorted(by: { $0.path < $1.path }) {
                // Rebuilt from the parent so every folder stays under `root` as it was given.
                let child = url.appendingPathComponent(found.lastPathComponent, isDirectory: true)
                let v = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .isHiddenKey])
                guard v?.isDirectory == true, v?.isSymbolicLink != true, v?.isPackage != true, v?.isHidden != true else { continue }
                let name = child.lastPathComponent
                guard !name.hasPrefix("."), !Self.skipped.contains(name.lowercased()) else { continue }
                let own = nameTokens(name).filter { $0.count >= 4 && !genericWords.contains($0) && !$0.allSatisfy(\.isNumber) }.subtracting(owner: ownerWords)
                let path = inherited.union(own)
                entries.append(Entry(url: child, depth: depth, own: own, path: path))
                walk(child, depth: depth + 1, inherited: path)
            }
        }
        walk(root, depth: 1, inherited: [])
        self.entries = entries
    }

    /// The folder whose own name shares a word with the file. More shared words win, then the shallower folder.
    /// `sure` is false when two folders tie.
    func match(_ tokens: Set<String>) -> (url: URL, sure: Bool)? {
        let scored = entries.compactMap { e -> (Entry, Int)? in
            guard !e.own.isDisjoint(with: tokens) else { return nil }
            return (e, e.path.intersection(tokens).count)
        }
        .sorted { ($0.1, -$0.0.depth, $1.0.url.path) > ($1.1, -$1.0.depth, $0.0.url.path) }
        guard let best = scored.first else { return nil }
        let tied = scored.count > 1 && scored[1].1 == best.1 && scored[1].0.depth == best.0.depth
        return (best.0.url, !tied)
    }

    /// The shallowest folder with one of these names, any case.
    func named(_ names: Set<String>) -> URL? {
        entries.filter { names.contains($0.url.lastPathComponent.lowercased()) }.min { $0.depth < $1.depth }?.url
    }
}

public typealias TextReader = @Sendable (URL) -> String?

/// The text of the first two pages of a PDF, or the start of a plain text file. Nothing for large files
/// or files iCloud has not downloaded.
public let readLeadingText: TextReader = { url in
    let v = try? url.resourceValues(forKeys: [.fileSizeKey, .ubiquitousItemDownloadingStatusKey])
    guard let size = v?.fileSize, size < 30_000_000 else { return nil }
    if let status = v?.ubiquitousItemDownloadingStatus, status != .current { return nil }
    switch url.pathExtension.lowercased() {
    case "pdf":
        guard let doc = PDFDocument(url: url) else { return nil }
        return (0..<min(2, doc.pageCount)).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n")
    case "txt", "md":
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return leadingBytes(handle, 8000).flatMap { String(data: $0, encoding: .utf8) }
    default:
        return nil
    }
}

/// The first bytes of an open file, or nil when it can't be read (a cloud file that times out, a drive
/// that went away). `readData(ofLength:)` raises an Objective-C exception then, which Swift can't catch.
func leadingBytes(_ handle: FileHandle, _ count: Int) -> Data? {
    try? handle.read(upToCount: count)
}

/// Looks at what waits in Downloads and on the Desktop and says where each thing belongs.
public struct OrganizePlanner: Sendable {
    public static let inboxes = ["Downloads", "Desktop"]
    static let unfinished: Set<String> = ["download", "crdownload", "part", "partial", "tmp"]

    let readText: TextReader

    public init(readText: @escaping TextReader = readLeadingText) {
        self.readText = readText
    }

    public func plan(_ env: ScanEnvironment) async -> [Proposal] {
        let documents = env.home.appending("Documents")
        let owner = ownerWords(env.home)
        let index = FolderIndex(root: documents, ownerWords: owner)
        var out: [Proposal] = []
        for inbox in Self.inboxes {
            let root = env.home.appending(inbox)
            for url in children(of: root).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                guard waits(url, env: env), SafetyGuard(home: env.home).allows(url, root: root) else { continue }
                let kind = FileKind.of(url)
                let (folder, confident) = destination(for: url, kind: kind, env: env, index: index, owner: owner)
                out.append(Proposal(id: url.path, name: url.lastPathComponent, url: url, root: root,
                                    bytes: allocatedSize(of: url), kind: kind, destination: folder, confident: confident))
            }
        }
        return out
    }

    /// Hidden files, links, apps, installers, and downloads still in progress stay where they are.
    private func waits(_ url: URL, env: ScanEnvironment) -> Bool {
        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        guard !name.hasPrefix("."), !isInstaller(url), ext != "app", !Self.unfinished.contains(ext) else { return false }
        let v = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isAliasFileKey, .contentModificationDateKey])
        guard v?.isSymbolicLink != true, v?.isAliasFile != true else { return false }
        // Still being written.
        if let modified = v?.contentModificationDate, env.now.timeIntervalSince(modified) < 60 { return false }
        return true
    }

    private func destination(for url: URL, kind: FileKind, env: ScanEnvironment, index: FolderIndex, owner: Set<String>) -> (URL, Bool) {
        let home = env.home
        let documents = home.appending("Documents")
        switch kind {
        case .screenshot: return (home.appending("Pictures/Screenshots"), true)
        case .screenRecording: return (home.appending("Movies/Screen Recordings"), true)
        case .project:
            let projects = home.appending("Projects")
            let developer = home.appending("Developer")
            let exists = FileManager.default.fileExists(atPath: projects.path) || !FileManager.default.fileExists(atPath: developer.path)
            return (exists ? projects : developer, true)
        default: break
        }

        let stem = kind == .folder || url.pathExtension.isEmpty ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        let tokens = nameTokens(stem).subtracting(genericWords).subtracting(owner: owner)

        // A folder the person already keeps for this name comes first.
        if let hit = index.match(tokens.filter { $0.count >= 4 }) { return (hit.url, hit.sure) }

        let paper: Set<FileKind> = [.document, .spreadsheet, .presentation]
        if paper.contains(kind) || kind == .folder {
            if let topic = Topic.all.first(where: { !$0.words.isDisjoint(with: tokens) }) ?? topicFromText(url, kind: kind) {
                return (index.named(topic.aliases) ?? documents.appending(topic.name), true)
            }
        }

        switch kind {
        case .image: return (home.appending("Pictures"), true)
        case .video: return (home.appending("Movies"), true)
        case .audio: return (home.appending("Music/Audio"), true)
        case .book: return (index.named(["books", "ebooks"]) ?? documents.appending("Books"), true)
        case .font: return (index.named(["fonts"]) ?? documents.appending("Fonts"), true)
        case .design: return (index.named(["design", "designs"]) ?? documents.appending("Design"), true)
        case .archive: return (index.named(["archives"]) ?? documents.appending("Archives"), false)
        case .code: return (index.named(["code", "scripts"]) ?? documents.appending("Code"), false)
        default: return (documents.appending("Unsorted"), false)
        }
    }

    private func topicFromText(_ url: URL, kind: FileKind) -> Topic? {
        guard kind == .document, let text = readText(url)?.lowercased(), !text.isEmpty else { return nil }
        let scored = Topic.all.map { topic in (topic, topic.phrases.filter { text.contains($0) }.count) }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return nil }
        return best.0
    }

    /// Pieces of the account name, which show up in file names without saying anything about them.
    private func ownerWords(_ home: URL) -> Set<String> {
        let account = home.lastPathComponent.lowercased()
        var words = nameTokens(NSFullUserName())
        words.insert(account)
        return words.filter { $0.count >= 3 }
    }
}

extension Set where Element == String {
    /// Also drops any word that is a piece of the account name, like a first name inside "firstlast".
    func subtracting(owner: Set<String>) -> Set<String> {
        filter { word in !owner.contains { $0.contains(word) && word.count >= 4 } }
    }
}
