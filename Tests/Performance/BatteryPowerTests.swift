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
    
    // MARK: - Live charger
    
    // Recorded on a MacBook Pro with a 90 W adapter: 4381 mA into the battery, as the SMC reader returns it.
    private let sensor: Double = Double(UInt32(4381).byteSwapped)
    private let pluggedIn = PowerReading(connected: true, charging: false, current: -902, voltage: 12.1, adapter: 64, battery: 1.1)
    private let charged = PowerReading(connected: true, charging: true, current: 4341, voltage: 12.65, adapter: 9.9, battery: 1.1, charge: 54.9)
    
    private func live(_ charger: LiveCharger, _ reading: PowerReading, _ sensor: Double?, system: Double? = 9) -> PowerReading {
        var reading = reading
        charger.apply(to: &reading, sensor: sensor, system: system)
        return reading
    }
    
    func testChargerCurrentIsDecoded() {
        XCTAssertEqual(LiveCharger.current(2803302400), 6055)
        XCTAssertEqual(LiveCharger.current(1846804480), 5230)
        [nil, 0, 255, 5230, -1, 1.5, .nan, .infinity, Double(UInt32.max)].forEach { XCTAssertNil(LiveCharger.current($0)) }
    }
    
    func testChargingIsSeenBeforeMacOSReportsIt() {
        let charger = LiveCharger()
        let filter = PowerFlowFilter()
        let readings = [self.unplugged, self.live(charger, self.pluggedIn, nil), self.live(charger, self.pluggedIn, self.sensor)]
        let flows = self.run(filter, readings)
        XCTAssertEqual(flows.map(\.state), [.battery, .external, .charging])
        XCTAssertTrue(flows[2].split)
        XCTAssertEqual(flows[2].battery ?? 0, 55, accuracy: 0.001)
        XCTAssertEqual(flows[2].mac ?? 0, 9, accuracy: 0.001)
    }
    
    func testEndOfChargingIsSeenBeforeMacOSReportsIt() {
        let charger = LiveCharger()
        let readings = [self.sensor, nil, nil].map { self.live(charger, self.charged, $0) }
        XCTAssertEqual(readings.map(\.charging), [true, true, false]) // a single missing value could be a failed reading
        let flow = PowerFlow(readings[2])
        XCTAssertEqual(flow.state, .external)
        XCTAssertEqual(flow.mac, 9.9)
        XCTAssertEqual(readings[2].current, 0)
    }
    
    func testMacsWithoutAChargerSensorKeepTheStateFromMacOS() {
        let charger = LiveCharger()
        for _ in 0..<5 {
            let reading = self.live(charger, self.charging, nil)
            XCTAssertTrue(reading.charging)
            XCTAssertEqual(reading.charge, 31.5)
            XCTAssertFalse(self.live(charger, self.pluggedIn, nil).charging)
        }
    }
    
    func testChargerSensorIsIgnoredWithoutAnAdapter() {
        let reading = self.live(LiveCharger(), self.unplugged, self.sensor)
        XCTAssertFalse(reading.charging)
        XCTAssertEqual(PowerFlow(reading).state, .battery)
    }
    
    func testAdapterAtItsLimit() {
        // The charger allows 7.3 A, but the adapter has only 75 W left for the battery.
        var reading = self.pluggedIn
        reading.adapter = 83.3
        reading.voltage = 12.7
        let sensor = Double(UInt32(7314).byteSwapped)
        XCTAssertEqual(PowerFlow(self.live(LiveCharger(), reading, sensor, system: 8.3)).battery ?? 0, 75, accuracy: 0.001)
        // Without the power of the Mac the battery can not get more than the adapter gives.
        XCTAssertEqual(PowerFlow(self.live(LiveCharger(), reading, sensor, system: nil)).battery ?? 0, 83.3, accuracy: 0.001)
    }
    
    func testWrongSystemPowerDoesNotInflateTheCharge() {
        // The sensor reads below zero for a moment when the charging starts or stops.
        let flow = PowerFlow(self.live(LiveCharger(), self.pluggedIn, self.sensor, system: -41))
        XCTAssertEqual(flow.battery ?? 0, 12.1 * 4.381 * 1.1, accuracy: 0.001)
        XCTAssertEqual(PowerFlow(self.live(LiveCharger(), self.pluggedIn, self.sensor, system: 70)).battery ?? 0, 12.1 * 4.381, accuracy: 0.001)
    }
    
    func testWeakAdapterStaysVisibleWithALiveCharger() {
        let charger = LiveCharger()
        _ = self.live(charger, self.charging, self.sensor)
        _ = self.live(charger, self.weak, nil)
        XCTAssertEqual(PowerFlow(self.live(charger, self.weak, nil)).state, .assisted)
    }
}
