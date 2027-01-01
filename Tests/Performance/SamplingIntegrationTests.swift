import AppKit
import Kit
import RAM
import Sensors
import XCTest

final class SamplingIntegrationTests: XCTestCase {
    func testTopProducesValidMemoryRows() throws {
        let text = try XCTUnwrap(processList(path: "/usr/bin/top", arguments: ["-l", "1", "-o", "mem", "-n", "8", "-stats", "pid,command,mem"], timeout: 10))
        var rows: [TopProcess] = []
        text.enumerateLines { line, _ in
            if line.matches("^\\d+\\** +.* +\\d+[A-Z]*\\+?\\-? *$") {
                rows.append(ProcessReader.parseProcess(line))
            }
        }
        XCTAssertFalse(rows.isEmpty)
        XCTAssertLessThanOrEqual(rows.count, 8)
        XCTAssertTrue(rows.allSatisfy { $0.pid > 0 && $0.usage.isFinite && $0.usage >= 0 })
    }
    
    func testLocalTemperatureMatchesTheFormattedValue() throws {
        for unit in ["celsius", "fahrenheit"] {
            Store.shared.set(key: "temperature_units", value: unit)
            for step in -80...480 {
                let json = #"{"key":"T","name":"T","value":\#(Double(step) / 4),"group":"CPU","type":"Temperature","platforms":[],"isComputed":false,"average":false}"#
                let sensor = try JSONDecoder().decode(Sensor.self, from: Data(json.utf8))
                let text = sensor.formattedMiniValue.replacingOccurrences(of: "°", with: "")
                XCTAssertEqual(sensor.localValue, try XCTUnwrap(Double(text)), "\(sensor.value) \(unit)")
            }
        }
    }
    
    func testHangingProcessStopsAtTheTimeout() {
        let start = ProcessInfo.processInfo.systemUptime
        XCTAssertNil(processList(path: "/bin/sleep", arguments: ["30"], timeout: 1))
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 6)
    }
    
    func testLiveSharedEnergySourceAndWakeBaseline() throws {
        #if arch(arm64)
        let first = EnergyRateReader()
        let second = EnergyRateReader()
        guard let initial = first.read(), let shared = second.read() else {
            throw XCTSkip("Energy Model channels are unavailable on this host")
        }
        XCTAssertGreaterThanOrEqual(shared.timestamp, initial.timestamp)
        XCTAssertEqual(initial.cpu, 0)
        XCTAssertEqual(shared.cpu, 0)
        Thread.sleep(forTimeInterval: 0.15)
        let next = try XCTUnwrap(first.read())
        XCTAssertGreaterThan(next.timestamp, initial.timestamp)
        XCTAssertTrue([next.cpu, next.gpu, next.ane, next.ram, next.pci].allSatisfy { $0.isFinite && $0 >= 0 })
        // This posts only to this test process's notification center.
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        let resumed = try XCTUnwrap(first.read())
        XCTAssertEqual(resumed.cpu, 0)
        XCTAssertEqual(resumed.gpu, 0)
        XCTAssertEqual(try XCTUnwrap(second.read()).cpu, 0)
        #else
        throw XCTSkip("Energy Model sharing is specific to Apple silicon")
        #endif
    }
}
