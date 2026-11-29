#if os(macOS)
import Darwin
import Foundation
import IOKit.ps
import StillCore

public enum MachineMonitor {
    public static func state(inCall: Bool) -> MachineState {
        MachineState(
            power: power(),
            thermal: ProcessInfo.processInfo.thermalState,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            cpuLoad: cpuLoad(),
            availableMemory: availableMemory(),
            inCall: inCall
        )
    }

    static func cpuLoad() -> Double {
        var loads = [Double](repeating: 0, count: 3)
        guard getloadavg(&loads, 3) > 0 else { return 1 }
        return loads[0] / Double(max(1, ProcessInfo.processInfo.activeProcessorCount))
    }

    static func availableMemory() -> UInt64 {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let pages = UInt64(stats.free_count) + UInt64(stats.inactive_count) + UInt64(stats.purgeable_count) + UInt64(stats.speculative_count)
        return pages * UInt64(getpagesize())
    }

    static func power() -> MachineState.Power {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return .adapter }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }
            if details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue { return .adapter }
            let current = details[kIOPSCurrentCapacityKey] as? Double ?? 0
            let maximum = details[kIOPSMaxCapacityKey] as? Double ?? 100
            return .battery(level: maximum > 0 ? current / maximum : 0)
        }
        return .adapter
    }
}
#endif
