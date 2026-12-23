import Foundation
import os
import StillCore
import StillEngine

let arguments = CommandLine.arguments.dropFirst()
guard let id = arguments.first else {
    FileHandle.standardError.write(Data("usage: still-transcribe <meeting-id> [--claim <uuid>] [--app-version <version>]\n".utf8))
    exit(64)
}
func option(_ name: String) -> String? {
    arguments.drop { $0 != name }.dropFirst().first
}
let claimToken = option("--claim").flatMap(UUID.init(uuidString:)) ?? UUID()
let appVersion = option("--app-version") ?? "Still (unknown version)"
let library = Library(root: LibraryLocation.resolve())
let logger = Logger(subsystem: "com.andrii.still", category: "transcription")

do {
    guard let claim = try library.claimTranscription(of: id, token: claimToken, at: Date()) else {
        exit(TranscriptionExit.retry)
    }
    defer { library.releaseTranscriptionClaim(of: id, token: claimToken) }

    let meeting = try library.meeting(id)
    let transcriber = MeetingTranscriber(recognizer: ParakeetRecognizer(), separator: PyannoteSeparator())
    let transcript = try await transcriber.transcribe(meeting, in: library, by: appVersion)
    try library.completeTranscription(transcript, claim: claim)
    print("\(id): \(transcript.phrases.count) phrases, speakers: \(transcript.speakers.joined(separator: ", "))")
} catch TranscriptionInputError.unavailableAudio {
    logger.error("\(String(describing: TranscriptionInputError.unavailableAudio), privacy: .public)")
    exit(TranscriptionExit.retry)
} catch {
    logger.error("\(String(describing: error), privacy: .public)")
    FileHandle.standardError.write(Data("\(id): \(error)\n".utf8))
    exit(1)
}
