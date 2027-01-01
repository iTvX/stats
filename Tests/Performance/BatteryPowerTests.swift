import XCTest

final class BatteryPowerTests: XCTestCase {
    // Readings taken from a MacBook Pro with a 90 W adapter.
    private let resting = PowerReading(connected: true, charging: false, current: 0, voltage: 12.13, adapter: 9.16, battery: 1.1)
    private let held = PowerReading(connected: true, charging: false, current: -830, voltage: 12.1, adapter: 0.09, battery: 10.1, timeToEmpty: 273)
    private let unplugged = PowerReading(connected: false, charging: false, current: -830, voltage: 12.1, battery: 10.1)
    private let charging = PowerReading(connected: true, charging: true, current: 2500, voltage: 12.6, adapter: 45.7, charge: 31.5)
    private let weak = PowerReading(connected: true, charging: false, current: -680, voltage: 12.1, adapter: 29.6, battery: 8.2)
    
    private func run(_ filter: PowerFlowFilter, _ readings: [PowerReading]) -> [PowerFlow] {
        readings.map {
            self.time += 2
            return filter.add($0, at: self.time)
        }
    }
    private var time: TimeInterval = 0
    
    func testRestingBatteryIsNotReportedAsDraining() {
        let flow = PowerFlow(self.resting)
        XCTAssertEqual(flow.state, .external)
        XCTAssertEqual(flow.battery, 0)
        XCTAssertEqual(flow.mac, 9.16)
        XCTAssertFalse(flow.draining)
    }
    
    func testPluggedInButRunningOnBattery() {
        let flow = PowerFlow(self.held)
        XCTAssertEqual(flow.state, .battery)
        XCTAssertTrue(flow.connected)
        XCTAssertEqual(flow.mac, 10.1)
        XCTAssertEqual(flow.timeToEmpty, 273)
    }
    
    func testDrainingIsSeenBeforeMacOSUpdatesTheCurrent() {
        var reading = self.held
        reading.current = 0
        XCTAssertEqual(PowerFlow(reading).state, .battery)
        reading = self.resting
        reading.current = -830
        XCTAssertEqual(PowerFlow(reading).state, .external)
    }
    
    func testChargingSplitsThePower() {
        let flow = PowerFlow(self.charging)
        XCTAssertEqual(flow.state, .charging)
        XCTAssertEqual(flow.battery, 31.5)
        XCTAssertEqual(flow.mac ?? 0, 14.2, accuracy: 0.001)
    }
    
    func testOnlySplitFlowsHaveATotal() {
        XCTAssertEqual(PowerFlow(self.charging).total ?? 0, 45.7, accuracy: 0.001)
        XCTAssertEqual(PowerFlow(self.weak).total ?? 0, 37.8, accuracy: 0.001)
        [self.resting, self.held, self.unplugged].forEach {
            XCTAssertFalse(PowerFlow($0).split)
            XCTAssertNil(PowerFlow($0).total)
        }
        // The adapter charges the battery and the Mac takes next to nothing: one ribbon, no total.
        var reading = self.charging
        reading.adapter = 31.9
        XCTAssertFalse(PowerFlow(reading).split)
        XCTAssertNil(PowerFlow(reading).total)
        // The split is unknown, but the adapter still tells what comes in.
        reading = PowerReading(connected: true, charging: true, adapter: 40)
        XCTAssertTrue(PowerFlow(reading).split)
        XCTAssertEqual(PowerFlow(reading).total, 40)
    }
    
    func testChargingPowerFallsBackToCurrentAndVoltage() {
        var reading = self.charging
        reading.charge = nil
        XCTAssertEqual(PowerFlow(reading).battery ?? 0, 31.5, accuracy: 0.001)
        reading.current = 0
        XCTAssertEqual(PowerFlow(reading).state, .charging)
        XCTAssertNil(PowerFlow(reading).battery)
        XCTAssertNil(PowerFlow(reading).mac)
    }
    
    func testWeakAdapterAddsBothSources() {
        for charging in [false, true] {
            var reading = self.weak
            reading.charging = charging
            let flow = PowerFlow(reading)
            XCTAssertEqual(flow.state, .assisted)
            XCTAssertEqual(flow.mac ?? 0, 37.8, accuracy: 0.001)
        }
    }
    
    func testMacsWithoutPowerSensors() {
        var reading = PowerReading(connected: true, charging: false)
        XCTAssertEqual(PowerFlow(reading).state, .external)
        XCTAssertNil(PowerFlow(reading).mac)
        reading.charging = true
        XCTAssertEqual(PowerFlow(reading).state, .charging)
        reading = PowerReading(connected: false, charging: false)
        XCTAssertEqual(PowerFlow(reading).state, .battery)
        XCTAssertNil(PowerFlow(reading).mac)
        reading = PowerReading(connected: false, charging: false, current: -1000, voltage: 12)
        XCTAssertEqual(PowerFlow(reading).mac, 12)
    }
    
    func testNumbersAreSmoothed() {
        var readings: [PowerReading] = []
        for index in 0..<30 {
            var reading = self.unplugged
            reading.battery = 10 + (index % 2 == 0 ? 1 : -1)
            readings.append(reading)
        }
        let values = self.run(PowerFlowFilter(), readings).suffix(20).compactMap { $0.mac }
        XCTAssertLessThan((values.max() ?? 0) - (values.min() ?? 0), 0.6)
        XCTAssertEqual(values.reduce(0, +)/20, 10, accuracy: 0.1)
    }
    
    func testLargeChangesArriveQuickly() {
        var heavy = self.unplugged
        heavy.battery = 60
        let flows = self.run(PowerFlowFilter(), [self.unplugged, heavy, heavy, heavy])
        XCTAssertEqual(flows[2].mac ?? 0, 60, accuracy: 5)
    }
    
    func testPlugAndUnplugAreImmediate() {
        let states = self.run(PowerFlowFilter(), [self.unplugged, self.charging, self.unplugged, self.resting]).map(\.state)
        XCTAssertEqual(states, [.battery, .charging, .battery, .external])
    }
    
    func testSwitchingBetweenAdapterAndBatteryIsImmediate() {
        let states = self.run(PowerFlowFilter(), [self.resting, self.held, self.held, self.resting]).map(\.state)
        XCTAssertEqual(states, [.external, .battery, .battery, .external])
        let flows = self.run(PowerFlowFilter(), [self.resting, self.held])
        XCTAssertEqual(flows[1].mac, 10.1)
    }
    
    func testUnpluggingAWeakAdapterIsImmediate() {
        XCTAssertEqual(self.run(PowerFlowFilter(), [self.weak, self.unplugged]).map(\.state), [.assisted, .battery])
    }
    
    func testStaleCurrentAfterPluggingInDoesNotReportAWeakAdapter() {
        var stale = self.charging
        stale.current = -830
        stale.charge = nil
        stale.battery = 10
        let states = self.run(PowerFlowFilter(), [self.unplugged, stale, stale, self.charging, self.charging]).map(\.state)
        XCTAssertEqual(states, [.battery, .charging, .charging, .charging, .charging])
    }
    
    func testShortPeaksDoNotChangeTheState() {
        let filter = PowerFlowFilter()
        XCTAssertEqual(self.run(filter, [self.resting, self.weak, self.weak, self.resting, self.weak, self.weak]).map(\.state),
                       Array(repeating: .external, count: 6))
        XCTAssertEqual(self.run(filter, [self.weak]).map(\.state), [.assisted])
        XCTAssertEqual(self.run(filter, [self.resting, self.resting, self.resting]).map(\.state), [.assisted, .assisted, .external])
    }
    
    func testOldFlowIsForgotten() {
        let filter = PowerFlowFilter()
        _ = self.run(filter, [self.resting])
        self.time += 60
        XCTAssertEqual(self.run(filter, [self.weak]).map(\.state), [.assisted])
    }
}
