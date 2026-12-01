import StillCore
import SwiftUI

struct TranscriptionMenu: View {
    let scheduler: TranscriptionScheduler
    let isRecording: Bool

    private static let shownInQueue = 5

    var body: some View {
        let queue = scheduler.queue
        Section("Transcription") {
            if let meeting = queue.current {
                Text("Transcribing \(meeting.title)")
                if let startedAt = scheduler.startedAt {
                    Text("Started at \(startedAt.formatted(date: .omitted, time: .shortened))")
                }
            } else if let reason = scheduler.waitReason {
                Text("Waiting because \(reason)")
            }
            ForEach(queue.waiting.prefix(Self.shownInQueue)) { meeting in
                Text("Queued: \(meeting.title)")
            }
            if queue.waiting.count > Self.shownInQueue {
                Text("\(queue.waiting.count - Self.shownInQueue) more queued")
            }
            ForEach(queue.failed) { meeting in
                Text("Failed: \(meeting.title)")
            }
            if queue.current == nil && queue.waiting.isEmpty && queue.failed.isEmpty {
                Text("All meetings are transcribed")
            }
            if queue.canRush && !isRecording {
                Button(queue.failed.isEmpty ? "Transcribe Now" : "Transcribe Now and Retry Failed") {
                    scheduler.transcribeNow()
                }
            }
        }
        .onAppear { scheduler.poke() }
    }
}
