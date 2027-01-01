import Cocoa
import XCTest

final class DiskActivityTests: XCTestCase {
    private var latest: [drive] = []
    
    override func tearDown() {
        showRemovableDisks = false
        volumePathsArePublished = true
    }
    
    private func makeReader() -> ActivityReader {
        ActivityReader(.disk) { [weak self] in self?.latest = $0?.array ?? [] }
    }
    
    private func lookups(_ work: () -> Void) -> Int {
        let before = volumeLookups
        work()
        return volumeLookups - before
    }
    
    private func command(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "\(executable) \(arguments)")
    }
    
    func testVolumesAreLookedUpOnce() throws {
        let reader = self.makeReader()
        XCTAssertEqual(self.lookups { reader.read() }, 1)
        let root = try XCTUnwrap(self.latest.first { $0.root })
        XCTAssertGreaterThan(root.activity.readBytes, 0)
        XCTAssertEqual(self.lookups { for _ in 0..<50 { reader.read() } }, 0)
        let cached = try XCTUnwrap(self.latest.first { $0.root })
        XCTAssertEqual(cached.uuid, root.uuid)
        XCTAssertGreaterThanOrEqual(cached.activity.readBytes, root.activity.readBytes)
    }
    
    func testCachedDriversReportNewActivity() throws {
        let reader = self.makeReader()
        reader.read()
        let before = try XCTUnwrap(self.latest.first { $0.root }).activity.writeBytes
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertTrue(FileManager.default.createFile(atPath: file.path, contents: nil))
        let handle = try FileHandle(forWritingTo: file)
        handle.write(Data((0..<8_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) }))
        XCTAssertEqual(fcntl(handle.fileDescriptor, F_FULLFSYNC), 0)
        try handle.close()
        XCTAssertEqual(self.lookups { reader.read() }, 0)
        let after = try XCTUnwrap(self.latest.first { $0.root }).activity
        XCTAssertGreaterThanOrEqual(after.writeBytes - before, 8_000_000)
        XCTAssertGreaterThan(after.write, 0)
    }
    
    func testVolumeWithoutPublishedPathIsNotCachedAsMissing() {
        volumePathsArePublished = false
        let reader = self.makeReader()
        XCTAssertEqual(self.lookups { reader.read(); reader.read() }, 2)
        XCTAssertFalse(self.latest.contains { $0.root })
        
        volumePathsArePublished = true
        XCTAssertEqual(self.lookups { reader.read() }, 1)
        XCTAssertTrue(self.latest.contains { $0.root })
        XCTAssertEqual(self.lookups { reader.read() }, 0)
    }
    
    func testPauseReleasesTheCachedVolumes() {
        let reader = self.makeReader()
        reader.read()
        reader.pause()
        XCTAssertEqual(self.lookups { reader.read() }, 1)
    }
    
    func testMountRenameAndUnmountAreSeenByTheNextRead() throws {
        let directory = try XCTUnwrap(ProcessInfo.processInfo.environment["STATS_DISK_TEST_DIR"])
        let name = try XCTUnwrap(ProcessInfo.processInfo.environment["STATS_DISK_TEST_NAME"])
        let image = directory + "/volume.sparseimage"
        let original = "/Volumes/" + name
        let renamed = original + "-renamed"
        var mounted: String?
        defer { if let mounted { try? self.command("/usr/bin/hdiutil", ["detach", mounted]) } }
        
        try self.command("/usr/bin/hdiutil", ["create", "-size", "64m", "-fs", "APFS", "-type", "SPARSE", "-volname", name, image])
        let reader = self.makeReader()
        reader.read()
        XCTAssertFalse(self.latest.contains { $0.path?.path == original })
        
        // Disk images count as removable, and changing the setting looks up the volumes again.
        showRemovableDisks = true
        XCTAssertEqual(self.lookups { reader.read() }, 1)
        XCTAssertEqual(self.lookups { reader.read() }, 0)
        try self.command("/usr/bin/hdiutil", ["attach", "-nobrowse", "-noautoopen", image])
        mounted = original
        reader.read()
        let first = try XCTUnwrap(self.latest.first { $0.path?.path == original })
        
        try self.command("/usr/sbin/diskutil", ["renameVolume", original, name + "-renamed"])
        mounted = renamed
        reader.read()
        XCTAssertEqual(self.latest.first { $0.path?.path == renamed }?.uuid, first.uuid)
        XCTAssertFalse(self.latest.contains { $0.path?.path == original })
        
        try self.command("/usr/bin/hdiutil", ["detach", renamed])
        mounted = nil
        reader.read()
        XCTAssertFalse(self.latest.contains { $0.uuid == first.uuid })
    }
}
