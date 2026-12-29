import Foundation
import IOKit
import Kit
import XCTest

final class IOServiceTests: XCTestCase {
    private let keys = ["IOClass", "IOPCIMatch", "IOPCIPrimaryMatch", "PerformanceStatistics", "AGCInfo", "Removable"]
    
    func testMissingServiceAndInvalidEntryReturnNil() {
        XCTAssertNil(fetchIOService("StatsPerformanceTestsNonexistentService", properties: self.keys))
        XCTAssertNil(getIOProperties(0))
        XCTAssertNil(getIOProperties(0, keys: self.keys))
    }
    
    func testLiveGPUSelectionPreservesRequiredPropertyTypes() throws {
        guard let full = fetchIOService("IOAccelerator"), let selected = fetchIOService("IOAccelerator", properties: self.keys) else {
            throw XCTSkip("No IOAccelerator services on this host")
        }
        XCTAssertEqual(selected.compactMap { $0["IOClass"] as? String }.sorted(), full.compactMap { $0["IOClass"] as? String }.sorted())
        for properties in selected {
            XCTAssertTrue(Set(properties.allKeys.compactMap { $0 as? String }).isSubset(of: Set(self.keys)))
            XCTAssertNotNil(properties["IOClass"] as? String)
            XCTAssertNotNil(properties["PerformanceStatistics"] as? [String: Any])
        }
    }
}
