//
//  power.swift
//  Battery
//
//  Where the power comes from and where it goes: adapter, battery and the Mac itself.
//

import Foundation

internal enum PowerState: String, Codable {
    case battery // only the battery feeds the Mac, with or without an adapter
    case charging // the adapter feeds the Mac and the battery
    case external // the adapter feeds the Mac, the battery rests
    case assisted // the adapter is too weak, the battery adds the rest
}

/// One set of raw readings. Watts are nil when the Mac does not report them.
internal struct PowerReading {
    var connected: Bool
    var charging: Bool
    var current: Int = 0 // mA, below zero while the battery drains
    var voltage: Double = 0 // V
    var adapter: Double? // W
    var battery: Double? // W that leave the battery. Shows about 1 W on a resting battery.
    var charge: Double? // W that enter the battery
    var timeToEmpty: Int? // minutes
    
    /// Power that leaves the battery.
    fileprivate var drain: Double? {
        if let value = self.battery, value > 0 { return value }
        let value = self.voltage * Double(-self.current) / 1000
        return value > 0 ? value : nil
    }
    
    /// Power that enters the battery.
    fileprivate var gain: Double? {
        if let value = self.charge, value > 0 { return value }
        let value = self.voltage * Double(self.current) / 1000
        return value > 0 ? value : nil
    }
    
    fileprivate var state: PowerState {
        guard self.connected else { return .battery }
        if let adapter = self.adapter, adapter < PowerFlow.threshold {
            // Something has to feed the Mac. The current alone is not enough, macOS updates it about once a minute.
            return self.charging || self.drain == nil ? (self.charging ? .charging : .external) : .battery
        }
        if self.current < 0, let drain = self.drain, drain >= PowerFlow.threshold*2 {
            return self.adapter == nil ? .battery : .assisted
        }
        return self.charging ? .charging : .external
    }
}

/// macOS tells up to a minute late that the charging started or stopped. The charger itself reports it at once.
internal final class LiveCharger {
    static let shared = LiveCharger()
    static let key: String = "CHBI"
    
    private static let maxCurrent: UInt32 = 20_000 // mA
    private static let tolerance: Double = 1.1
    
    private let lock = NSLock()
    private var works: Bool = false // a sensor that never showed a current can not tell that the charging stopped
    private var pauses: Int = 0 // readings in a row without a current
    
    /// Corrects a reading. The sensors are nil when they are missing or zero.
    func apply(to reading: inout PowerReading, sensor: Double?, system: Double?) {
        guard reading.connected else { return }
        let current = LiveCharger.current(sensor)
        
        self.lock.lock()
        self.works = self.works || current != nil
        self.pauses = current == nil ? self.pauses + 1 : 0
        let stopped = self.works && self.pauses > 1 // one reading could be a failed one
        self.lock.unlock()
        
        guard let current else {
            if stopped {
                reading.charging = false
                reading.current = min(reading.current, 0)
                reading.charge = nil
            }
            return
        }
        
        // The charger reports what it allows. That is more than what flows when the adapter is at its limit.
        let allowed = reading.voltage * Double(current) / 1000
        let adapter = reading.adapter ?? .infinity
        reading.charging = true
        reading.current = current // the one from macOS can still be from before the adapter was connected
        reading.charge = min(allowed, adapter)
        if let system, adapter.isFinite, adapter > system {
            reading.charge = min(adapter - system, allowed * LiveCharger.tolerance, adapter)
        }
    }
    
    /// Apple silicon stores the number in little endian, the SMC reader expects big endian.
    static func current(_ sensor: Double?) -> Int? {
        guard let sensor, let raw = UInt32(exactly: sensor) else { return nil }
        let value = raw.byteSwapped
        return value > 0 && value <= LiveCharger.maxCurrent ? Int(value) : nil
    }
}

internal struct PowerFlow: Codable, Equatable {
    /// Flows below this many watts are noise and are not shown.
    static let threshold: Double = 1
    
    let state: PowerState
    let connected: Bool
    fileprivate(set) var adapter: Double? // W that come in
    fileprivate(set) var battery: Double? // W that enter or leave the battery, always positive
    let timeToEmpty: Int?
    
    var draining: Bool {
        self.state == .battery || self.state == .assisted
    }
    
    /// Power the Mac itself uses.
    var mac: Double? {
        switch self.state {
        case .battery: return self.battery
        case .external: return self.adapter
        case .charging:
            guard let adapter = self.adapter, let battery = self.battery else { return nil }
            return max(adapter - battery, 0)
        case .assisted:
            guard let adapter = self.adapter, let battery = self.battery else { return nil }
            return adapter + battery
        }
    }
    
    /// Two flows at once: the adapter feeds the Mac and the battery, or the adapter and the battery feed the Mac.
    var split: Bool {
        self.state == .assisted || (self.state == .charging && (self.mac ?? PowerFlow.threshold) >= PowerFlow.threshold)
    }
    
    /// The sum of both flows. A single flow has none, its own number already says it.
    var total: Double? {
        guard self.split else { return nil }
        return self.state == .charging ? self.adapter : self.mac
    }
    
    init(_ reading: PowerReading) {
        self.init(reading, state: reading.state)
    }
    
    fileprivate init(_ reading: PowerReading, state: PowerState) {
        self.state = state
        self.connected = reading.connected
        self.timeToEmpty = reading.timeToEmpty
        switch state {
        case .battery:
            self.adapter = 0
            self.battery = reading.drain
        case .external:
            self.adapter = reading.adapter
            self.battery = 0
        case .charging:
            self.adapter = reading.adapter
            self.battery = reading.gain
        case .assisted:
            self.adapter = reading.adapter
            self.battery = reading.drain
        }
    }
}

/// Keeps the numbers and the state calm. The sensors jump by about 1 W between two readings.
internal final class PowerFlowFilter {
    private static let samples: Int = 3 // readings in a row before the adapter counts as too weak, or as strong enough again
    private static let pause: TimeInterval = 10 // the last flow is too old after this
    
    private var flow: PowerFlow? = nil
    private var time: TimeInterval = 0
    private var charging: Bool = false
    private var seen: Int = 0
    
    func add(_ reading: PowerReading, at time: TimeInterval) -> PowerFlow {
        let flow = self.next(reading, at: time)
        self.flow = flow
        self.time = time
        self.charging = reading.charging
        return flow
    }
    
    private func next(_ reading: PowerReading, at time: TimeInterval) -> PowerFlow {
        guard let last = self.flow, time - self.time < PowerFlowFilter.pause else {
            self.seen = 0
            return PowerFlow(reading)
        }
        
        var state = reading.state
        let switched = reading.connected != last.connected || reading.charging != self.charging
        self.seen = switched || (state == .assisted) == (last.state == .assisted) ? 0 : self.seen + 1
        if state == .assisted && switched {
            // The sensors are late after the adapter was plugged in or the charging started.
            state = reading.charging ? .charging : .external
        } else if self.seen >= PowerFlowFilter.samples {
            self.seen = 0
        } else if self.seen > 0 {
            state = last.state
        }
        
        var flow = PowerFlow(reading, state: state)
        if state == last.state {
            flow.adapter = self.smooth(flow.adapter, last.adapter)
            flow.battery = self.smooth(flow.battery, last.battery)
        }
        return flow
    }
    
    private func smooth(_ value: Double?, _ last: Double?) -> Double? {
        guard let value, let last else { return value }
        guard abs(value - last) < max(5, last/2) else { return value } // a real change, not noise
        return last + (value - last) * 0.4
    }
}
