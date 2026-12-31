import Photos
import XCTest
@testable import Galereya

@MainActor
final class LibraryTests: XCTestCase {
    /// Runs against the simulator's real photo library.
    func testMovingHidesFromMainAndReturningRestores() async throws {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized else { return XCTFail("photo access is \(status.rawValue), not granted") }
        let lib = Library()
        await lib.start()
        XCTAssertEqual(lib.status, .authorized)
        let before = lib.snapshot.unsorted.count
        XCTAssertGreaterThanOrEqual(before, 2)

        if lib.snapshot.nodes.isEmpty { await lib.createStarter() }
        XCTAssertNil(lib.error)
        XCTAssertEqual(lib.snapshot.nodes.map(\.title), ["Oila", "Mebel", "Joylar"])
        let mebel = try XCTUnwrap(lib.snapshot.nodes.first { $0.title == "Mebel" })
        XCTAssertEqual(mebel.children.count, 5)
        let desks = mebel.children[0], sofas = mebel.children[3]

        // The UI test may already have filed something here.
        let had = lib.node(desks.id)?.count ?? 0
        let items = Array(lib.snapshot.unsorted.prefix(2))
        let ids = Set(items.map(\.localIdentifier))
        func onMain() -> Int { lib.snapshot.unsorted.filter { ids.contains($0.localIdentifier) }.count }

        let moved = await lib.move(items, to: desks)
        XCTAssertTrue(moved)
        XCTAssertEqual(onMain(), 0)
        XCTAssertEqual(lib.snapshot.unsorted.count, before - 2)
        XCTAssertEqual(lib.node(desks.id)?.count, had + 2)

        await lib.move(items, to: sofas)
        XCTAssertEqual(lib.node(desks.id)?.count, had, "a move leaves the old album")
        XCTAssertEqual(lib.node(sofas.id)?.count, 2)
        XCTAssertEqual(onMain(), 0)

        await lib.move([items[0]], to: nil)
        XCTAssertEqual(onMain(), 1)
        XCTAssertEqual(lib.node(sofas.id)?.count, 1)

        await lib.create("Oshxona", folder: false, in: lib.node(mebel.id))
        XCTAssertEqual(lib.node(mebel.id)?.children.last?.title, "Oshxona")
        await lib.create("Boshqa", folder: true, in: lib.node(mebel.id))
        XCTAssertEqual(lib.node(mebel.id)?.children.last?.isFolder, true)

        // A fresh instance (as after reinstalling) sees the same structure.
        let again = Library()
        await again.start()
        XCTAssertEqual(again.node(sofas.id)?.count, 1)
        XCTAssertNil(lib.error)
    }

    func testFormatting() {
        XCTAssertEqual(Format.duration(1113), "18:33")
        XCTAssertEqual(Format.duration(3661), "1:01:01")
        let cal = Calendar.current
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 31))!
        XCTAssertEqual(Format.day(now, now: now), "Bugun")
        XCTAssertEqual(Format.day(cal.date(from: DateComponents(year: 2026, month: 12, day: 20))!, now: now), "20-dekabr")
        XCTAssertEqual(Format.day(cal.date(from: DateComponents(year: 2025, month: 11, day: 25))!, now: now), "25-noyabr, 2025")
    }
}
