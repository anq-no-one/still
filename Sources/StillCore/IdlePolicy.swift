import Foundation

public struct MachineState: Sendable, Equatable {
    public enum Power: Sendable, Equatable {
        case adapter
        case battery(level: Double)
    }

    public let power: Power
    public let thermal: ProcessInfo.ThermalState
    public let lowPowerMode: Bool
    public let cpuLoad: Double
    public let availableMemory: UInt64
    public let inCall: Bool

    public init(
        power: Power,
        thermal: ProcessInfo.ThermalState,
        lowPowerMode: Bool,
        cpuLoad: Double,
        availableMemory: UInt64,
        inCall: Bool
    ) {
        self.power = power
        self.thermal = thermal
        self.lowPowerMode = lowPowerMode
        self.cpuLoad = cpuLoad
        self.availableMemory = availableMemory
        self.inCall = inCall
    }
}

public struct IdlePolicy: Sendable {
    public enum Verdict: Sendable, Equatable {
        case run
        case wait(String)
    }

    public var maximumLoad: Double
    public var requiredMemory: UInt64
    public var minimumBattery: Double

    public init(maximumLoad: Double = 0.5, requiredMemory: UInt64 = 3 << 30, minimumBattery: Double = 0.8) {
        self.maximumLoad = maximumLoad
        self.requiredMemory = requiredMemory
        self.minimumBattery = minimumBattery
    }

    public func verdict(for state: MachineState) -> Verdict {
        if state.inCall { return .wait("a call is in progress") }
        if state.lowPowerMode { return .wait("Low Power Mode is on") }
        if case .battery(let level) = state.power, level < minimumBattery {
            return .wait("battery is below \(Int(minimumBattery * 100))%")
        }
        if state.thermal == .serious || state.thermal == .critical { return .wait("the Mac is hot") }
        if state.cpuLoad > maximumLoad { return .wait("the CPU is busy") }
        if state.availableMemory < requiredMemory { return .wait("free memory is low") }
        return .run
    }
}
