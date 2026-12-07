import XCTest
@testable import NeuralyzerPhoneKit

final class OrganizeTests: XCTestCase {
    let folder = TempFolder()
    let old = Date(timeIntervalSince1970: 1_600_000_000)

    private func plan() -> [String: String] {
        Dictionary(uniqueKeysWithValues: organizeProposals(in: folder.url).map {
            ($0.name, String($0.destination.path.dropFirst(folder.url.path.count + 1)))
        })
    }

    func testFilesGoToKindAndTopicFolders() {
        folder.file("IMG_1.jpg", "a", modified: old)
        folder.file("Screenshot 2026-01-01.png", "a", modified: old)
        folder.file("clip.mov", "a", modified: old)
        folder.file("invoice-22.pdf", "a", modified: old)
        folder.file("mystery.pdf", "a", modified: old)
        folder.file("fresh.jpg", "a")
        XCTAssertEqual(plan(), ["IMG_1.jpg": "Pictures", "Screenshot 2026-01-01.png": "Screenshots", "clip.mov": "Videos", "invoice-22.pdf": "Money"])
    }

    func testExistingFoldersComeFirst() {
        folder.file("Work/Acme/keep.txt", "a", modified: old)
        folder.file("Finance/keep.txt", "a", modified: old)
        folder.file("acme-contract.pdf", "a", modified: old)
        folder.file("receipt.pdf", "a", modified: old)
        XCTAssertEqual(plan(), ["acme-contract.pdf": "Work/Acme", "receipt.pdf": "Finance"])
    }

    func testOrganizeNeverOverwritesAndUndoPutsFilesBack() {
        folder.file("a.jpg", "new", modified: old)
        folder.file("Pictures/a.jpg", "kept", modified: old)
        folder.file("song.mp3", "s", modified: old)
        let result = organize(organizeProposals(in: folder.url), in: folder.url)
        XCTAssertEqual(Set(result.moves.map(\.to)), ["Pictures/a 2.jpg", "Audio/song.mp3"])
        XCTAssertTrue(result.failed.isEmpty)
        XCTAssertEqual(try String(contentsOf: folder.url.appendingPathComponent("Pictures/a.jpg"), encoding: .utf8), "kept")

        XCTAssertEqual(undoOrganize(result.moves, in: folder.url), 2)
        let fm = FileManager.default
        XCTAssertTrue(fm.fileExists(atPath: folder.url.appendingPathComponent("a.jpg").path))
        XCTAssertTrue(fm.fileExists(atPath: folder.url.appendingPathComponent("song.mp3").path))
        XCTAssertFalse(fm.fileExists(atPath: folder.url.appendingPathComponent("Audio").path))
        XCTAssertTrue(fm.fileExists(atPath: folder.url.appendingPathComponent("Pictures/a.jpg").path))
    }

    func testOrganizeRefusesFoldersOutsideTheGrantedOne() {
        let other = TempFolder()
        let file = folder.file("a.jpg", "x", modified: old)
        let bad = FileProposal(url: file, name: "a.jpg", bytes: 1, symbol: "photo", destination: other.url, confident: true)
        let result = organize([bad], in: folder.url)
        XCTAssertEqual(result.failed, ["a.jpg"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }
}
