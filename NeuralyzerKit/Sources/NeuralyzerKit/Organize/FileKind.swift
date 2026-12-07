import Foundation

/// What a file is, judged by its name and extension.
public enum FileKind: String, Sendable, Hashable, CaseIterable {
    case screenshot, screenRecording, image, video, audio, document, spreadsheet, presentation
    case book, archive, font, design, code, project, folder, other

    static let extensions: [FileKind: Set<String>] = [
        .image: ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tiff", "tif", "bmp", "raw", "arw", "cr2", "cr3", "nef", "dng", "svg", "avif"],
        .video: ["mov", "mp4", "m4v", "mkv", "avi", "webm", "mpg", "mpeg"],
        .audio: ["mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "ogg", "opus", "caf"],
        .document: ["pdf", "doc", "docx", "pages", "txt", "rtf", "rtfd", "md", "odt", "tex"],
        .spreadsheet: ["xls", "xlsx", "numbers", "csv", "tsv", "ods"],
        .presentation: ["ppt", "pptx", "key", "odp"],
        .book: ["epub", "mobi", "azw3"],
        .archive: ["zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar"],
        .font: ["ttf", "otf", "woff", "woff2", "ttc"],
        .design: ["psd", "ai", "sketch", "fig", "xd", "afdesign", "afphoto", "blend", "indd"],
        .code: ["swift", "py", "js", "ts", "tsx", "jsx", "json", "html", "css", "sh", "rb", "go", "rs", "c", "h", "cpp", "java", "kt", "sql", "yml", "yaml", "ipynb", "xml", "plist"],
    ]

    /// Files that mark a folder as a code project.
    static let projectMarkers: Set<String> = [
        ".git", "package.json", "Package.swift", "Cargo.toml", "go.mod", "pyproject.toml", "requirements.txt",
        "Makefile", "CMakeLists.txt", "pubspec.yaml", "build.gradle", "Gemfile", "project.yml",
    ]

    static func byExtension(_ ext: String) -> FileKind {
        let ext = ext.lowercased()
        return extensions.first { $0.value.contains(ext) }?.key ?? .other
    }

    public static func of(_ url: URL) -> FileKind {
        let name = url.lastPathComponent
        let lower = name.lowercased()
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        let isPackage = (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true
        if isDirectory && !isPackage { return folderKind(url) }
        let kind = byExtension(url.pathExtension)
        if kind == .image && (lower.hasPrefix("screenshot") || lower.hasPrefix("screen shot")) { return .screenshot }
        if kind == .video && lower.hasPrefix("screen recording") { return .screenRecording }
        return kind
    }

    /// A folder is a project when it holds a marker, or takes the kind nearly all of its files share.
    private static func folderKind(_ url: URL) -> FileKind {
        let top = children(of: url)
        if top.contains(where: { projectMarkers.contains($0.lastPathComponent) || ["xcodeproj", "xcworkspace"].contains($0.pathExtension) }) {
            return .project
        }
        var counts: [FileKind: Int] = [:]
        var total = 0
        let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                    options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true })
        while let child = walker?.nextObject() as? URL, total < 500 {
            guard (try? child.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            total += 1
            counts[byExtension(child.pathExtension), default: 0] += 1
        }
        guard total > 0, let (kind, n) = counts.max(by: { $0.value < $1.value }), kind != .other, n * 10 >= total * 8 else { return .folder }
        return [.image, .video, .audio].contains(kind) ? kind : .folder
    }
}
