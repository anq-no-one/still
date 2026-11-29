import Foundation
import Testing
@testable import StillCore

@Suite struct IdlePolicyTests {
    let policy = IdlePolicy()

    private func state(
        power: MachineState.Power = .adapter,
        thermal: ProcessInfo.ThermalState = .nominal,
        lowPower: Bool = false,
        load: Double = 0.1,
        memory: UInt64 = 8 << 30,
        inCall: Bool = false
    ) -> MachineState {
        MachineState(power: power, thermal: thermal, lowPowerMode: lowPower, cpuLoad: load, availableMemory: memory, inCall: inCall)
    }

    @Test func runsOnAnIdleMacOnAdapter() {
        #expect(policy.verdict(for: state()) == .run)
        #expect(policy.verdict(for: state(power: .battery(level: 0.9))) == .run)
    }

    @Test func waitsWhileTheMacIsBusy() {
        #expect(policy.verdict(for: state(inCall: true)) != .run)
        #expect(policy.verdict(for: state(load: 0.9)) != .run)
        #expect(policy.verdict(for: state(memory: 1 << 30)) != .run)
        #expect(policy.verdict(for: state(thermal: .serious)) != .run)
        #expect(policy.verdict(for: state(lowPower: true)) != .run)
        #expect(policy.verdict(for: state(power: .battery(level: 0.5))) != .run)
    }
}

@Suite struct CallDetectorTests {
    let now = Date(timeIntervalSince1970: 0)

    private func teams(mic: Bool, out: Bool = true) -> AudioProcessActivity {
        AudioProcessActivity(bundleID: "com.microsoft.teams2", usesMicrophone: mic, playsAudio: out)
    }

    @Test func startsWhenACallAppHoldsTheMicrophoneAndPlaysAudio() {
        var detector = CallDetector()

        #expect(detector.observe([teams(mic: true, out: false)], meetingTabOpen: false, at: now).isEmpty)
        #expect(detector.observe([teams(mic: true)], meetingTabOpen: false, at: now) == [.started(.teams)])
        #expect(detector.observe([teams(mic: true)], meetingTabOpen: false, at: now).isEmpty)
    }

    @Test func helperProcessesCountForTheirApp() {
        var detector = CallDetector()
        let helper = AudioProcessActivity(bundleID: "com.google.Chrome.helper", usesMicrophone: true, playsAudio: true)

        #expect(detector.observe([helper], meetingTabOpen: false, at: now).isEmpty)
        #expect(detector.observe([helper], meetingTabOpen: true, at: now).map { if case .started(let app) = $0 { app.name } else { "" } } == ["Google Chrome"])
    }

    @Test func endsOnlyAfterTheMicrophoneStaysFreeForTheGracePeriod() {
        var detector = CallDetector(releaseGrace: 8)
        _ = detector.observe([teams(mic: true)], meetingTabOpen: false, at: now)

        #expect(detector.observe([teams(mic: false)], meetingTabOpen: false, at: now.addingTimeInterval(5)).isEmpty)
        #expect(detector.observe([], meetingTabOpen: false, at: now.addingTimeInterval(9)) == [.ended(.teams)])
        #expect(detector.activeCalls.isEmpty)
    }
}
