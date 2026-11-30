import XCTest
import ExplorerDomain
@testable import ExplorerAdapters

final class SelectionSizerTests: XCTestCase {
    private func item(_ path: String, directory: Bool) -> FileItem {
        FileItem(snapshot: EntrySnapshot(location: Location(localPath: path), displayName: (path as NSString).lastPathComponent, kind: directory ? .directory : .file))
    }

    func testSumsFilesAndRecursesIntoFolders() throws {
        let root = NSTemporaryDirectory() + "sizer-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: root) }
        try FileManager.default.createDirectory(atPath: root + "/sub/deep", withIntermediateDirectories: true)
        try Data(count: 100).write(to: URL(fileURLWithPath: root + "/a"))
        try Data(count: 50).write(to: URL(fileURLWithPath: root + "/sub/b"))
        try Data(count: 25).write(to: URL(fileURLWithPath: root + "/sub/deep/c"))
        try FileManager.default.createSymbolicLink(atPath: root + "/sub/loop", withDestinationPath: root)
        let token = CancellationToken()
        XCTAssertEqual(SelectionSizer.summarize([item(root + "/a", directory: false)], token: token)?.bytes, 100)
        let both = SelectionSizer.summarize([item(root + "/a", directory: false), item(root + "/sub", directory: true)], token: token)
        XCTAssertEqual(both?.bytes, 175 + UInt64((try? FileManager.default.attributesOfItem(atPath: root + "/sub/loop")[.size] as? UInt64) ?? 0))
        XCTAssertEqual(both?.folders, 2)
        XCTAssertEqual(both?.files, 4)   // a, b, c and the link itself
    }

    func testCancelledWalkReportsNothing() {
        let token = CancellationToken()
        token.cancel()
        XCTAssertNil(SelectionSizer.summarize([item(NSTemporaryDirectory(), directory: true)], token: token))
    }
}
