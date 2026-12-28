import XCTest
@testable import NeuralyzerKit

final class OrganizeTests: XCTestCase {
    private let old = Date(timeIntervalSinceNow: -3600)

    private func plan(_ home: FakeHome, text: @escaping TextReader = { _ in nil }) async -> [String: Proposal] {
        let list = await OrganizePlanner(readText: text).plan(ScanEnvironment(home: home.url))
        return Dictionary(uniqueKeysWithValues: list.map { ($0.name, $0) })
    }

    private func folder(_ p: Proposal?, _ home: FakeHome) -> String? {
        p.map { String($0.destination.path.dropFirst(home.url.path.count + 1)) }
    }

    func testKindsGoToTheirDefaultFolders() async {
        let home = FakeHome()
        home.file("Desktop/Screenshot 2026-01-02 at 10.00.00.png", modified: old)
        home.file("Desktop/Screen Recording 2026-01-02 at 10.00.00.mov", modified: old)
        home.file("Downloads/IMG_1001.jpg", modified: old)
        home.file("Downloads/clip.mp4", modified: old)
        home.file("Downloads/song.mp3", modified: old)
        home.file("Downloads/novel.epub", modified: old)
        let plan = await plan(home)
        XCTAssertEqual(folder(plan["Screenshot 2026-01-02 at 10.00.00.png"], home), "Pictures/Screenshots")
        XCTAssertEqual(folder(plan["Screen Recording 2026-01-02 at 10.00.00.mov"], home), "Movies/Screen Recordings")
        XCTAssertEqual(folder(plan["IMG_1001.jpg"], home), "Pictures")
        XCTAssertEqual(folder(plan["clip.mp4"], home), "Movies")
        XCTAssertEqual(folder(plan["song.mp3"], home), "Music/Audio")
        XCTAssertEqual(folder(plan["novel.epub"], home), "Documents/Books")
        XCTAssertTrue(plan.values.allSatisfy(\.confident))
    }

    func testFilesJoinFoldersThePersonAlreadyKeeps() async {
        let home = FakeHome()
        home.dir("Documents/Money/Paystubs/Acme")
        home.dir("Documents/Work/Acme")
        home.dir("Documents/Projects Docs/Orbit")
        home.file("Downloads/acme-inc-paystubs-2026.pdf", modified: old)
        home.file("Downloads/orbit-logo.png", modified: old)
        let plan = await plan(home)
        XCTAssertEqual(folder(plan["acme-inc-paystubs-2026.pdf"], home), "Documents/Money/Paystubs/Acme")
        XCTAssertEqual(folder(plan["orbit-logo.png"], home), "Documents/Projects Docs/Orbit")
    }

    func testATieBetweenFoldersStartsUnchecked() async {
        let home = FakeHome()
        home.dir("Documents/Work/Acme")
        home.dir("Documents/Clients/Acme")
        home.file("Downloads/acme-notes.txt", modified: old)
        let plan = await plan(home)
        XCTAssertEqual(plan["acme-notes.txt"]?.confident, false)
    }

    func testDocumentsAreFiledByTopicFromNameThenText() async {
        let home = FakeHome()
        home.dir("Documents/Finance")
        home.file("Downloads/invoice-4411.pdf", modified: old)
        home.file("Downloads/scan0003.pdf", modified: old)
        home.file("Downloads/mystery.pdf", modified: old)
        let plan = await plan(home) { url in
            url.lastPathComponent == "scan0003.pdf" ? "RESIDENTIAL LEASE AGREEMENT between Landlord and Tenant" : nil
        }
        // An existing folder that already means Money is used instead of making a new one.
        XCTAssertEqual(folder(plan["invoice-4411.pdf"], home), "Documents/Finance")
        XCTAssertEqual(folder(plan["scan0003.pdf"], home), "Documents/Home")
        XCTAssertEqual(folder(plan["mystery.pdf"], home), "Documents/Unsorted")
        XCTAssertEqual(plan["mystery.pdf"]?.confident, false)
    }

    func testFoldersAreJudgedByWhatTheyHold() async {
        let home = FakeHome()
        home.file("Downloads/app/Package.swift", modified: old)
        home.file("Downloads/trip/a.jpg", modified: old)
        home.file("Downloads/trip/b.jpg", modified: old)
        home.touch(home.path("Downloads/app"), old)
        home.touch(home.path("Downloads/trip"), old)
        let plan = await plan(home)
        XCTAssertEqual(plan["app"]?.kind, .project)
        XCTAssertEqual(folder(plan["app"], home), "Projects")
        XCTAssertEqual(folder(plan["trip"], home), "Pictures")
    }

    func testAFileThatCannotBeReadIsSkippedInsteadOfCrashing() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
        try Data("hello".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        // Open for writing only, so every read fails.
        let broken = try FileHandle(forWritingTo: url)
        defer { try? broken.close() }
        XCTAssertNil(leadingBytes(broken, 8000))
        XCTAssertEqual(readLeadingText(url), "hello")
    }

    func testInstallersAppsHiddenFilesAndDownloadsInProgressStay() async {
        let home = FakeHome()
        home.file("Downloads/Tool.dmg", modified: old)
        home.file("Downloads/movie.mp4.crdownload", modified: old)
        home.file("Downloads/.hidden.pdf", modified: old)
        home.file("Downloads/fresh.pdf")
        home.file("Documents/real.pdf", modified: old)
        home.link("Desktop/link.pdf", to: "Documents/real.pdf")
        let plan = await plan(home)
        XCTAssertTrue(plan.isEmpty, "\(plan.keys)")
    }

    func testTheAccountNameNeverPicksAFolder() async {
        let home = FakeHome()
        let account = home.url.lastPathComponent
        home.dir("Documents/Notes/\(account)")
        home.file("Downloads/\(account) clip.mp4", modified: old)
        let plan = await plan(home)
        XCTAssertEqual(folder(plan["\(account) clip.mp4"], home), "Movies")
    }

    func testApplyMovesWithoutOverwritingAndUndoPutsEverythingBack() async {
        let home = FakeHome()
        home.file("Downloads/invoice.pdf", modified: old)
        home.file("Documents/Money/invoice.pdf", modified: old)
        home.file("Desktop/Screenshot 1.png", modified: old)
        let env = ScanEnvironment(home: home.url)
        let organizer = Organizer(env: env, history: home.path("history.json"))
        let proposals = await OrganizePlanner(readText: { _ in nil }).plan(env)
        let report = await organizer.apply(proposals)
        XCTAssertEqual(report.moved, 2)
        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertTrue(home.exists("Documents/Money/invoice 2.pdf"))
        XCTAssertTrue(home.exists("Documents/Money/invoice.pdf"))
        XCTAssertTrue(home.exists("Pictures/Screenshots/Screenshot 1.png"))
        XCTAssertFalse(home.exists("Downloads/invoice.pdf"))

        let undone = await organizer.undoLast()
        XCTAssertEqual(undone.moved, 2)
        XCTAssertTrue(home.exists("Downloads/invoice.pdf"))
        XCTAssertTrue(home.exists("Desktop/Screenshot 1.png"))
        XCTAssertFalse(home.exists("Documents/Money/invoice 2.pdf"))
        // The folder made for the batch goes away again; one that was already there stays.
        XCTAssertFalse(home.exists("Pictures/Screenshots"))
        XCTAssertTrue(home.exists("Documents/Money"))
        let last = await organizer.lastBatch()
        XCTAssertNil(last)
    }

    func testApplyRefusesSourcesOutsideAnInboxAndFoldersOutsideHome() async {
        let home = FakeHome()
        let outside = FakeHome()
        let doc = home.file("Documents/keep.pdf", modified: old)
        let dl = home.file("Downloads/a.pdf", modified: old)
        let pack = home.dir("Downloads/pack")
        let organizer = Organizer(env: ScanEnvironment(home: home.url), history: home.path("history.json"))
        func proposal(_ url: URL, root: String, to: URL) -> Proposal {
            Proposal(id: url.path, name: url.lastPathComponent, url: url, root: home.path(root), bytes: 1, kind: .document, destination: to, confident: true)
        }
        let report = await organizer.apply([
            proposal(doc, root: "Documents", to: home.path("Pictures")),
            proposal(dl, root: "Downloads", to: outside.url),
            proposal(pack, root: "Downloads", to: pack.appendingPathComponent("inner")),
        ])
        XCTAssertEqual(report.moved, 0)
        XCTAssertEqual(report.failures.count, 3)
        XCTAssertTrue(home.exists("Documents/keep.pdf"))
        XCTAssertTrue(home.exists("Downloads/a.pdf"))
    }
}
