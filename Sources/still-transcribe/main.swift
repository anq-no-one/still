import Foundation
import StillCore
import StillEngine

let arguments = CommandLine.arguments.dropFirst()
guard let id = arguments.first else {
    FileHandle.standardError.write(Data("usage: still-transcribe <meeting-id> [--claim <uuid>]\n".utf8))
    exit(64)
}
let claimToken = arguments.drop { $0 != "--claim" }.dropFirst().first.flatMap(UUID.init(uuidString:)) ?? UUID()
let library = Library(root: LibraryLocation.resolve())

do {
    guard let claim = try library.claimTranscription(of: id, token: claimToken, at: Date()) else {
        exit(TranscriptionExit.retry)
    }
    defer { library.releaseTranscriptionClaim(of: id, token: claimToken) }

    let meeting = try library.meeting(id)
    let transcriber = MeetingTranscriber(recognizer: ParakeetRecognizer(), separator: PyannoteSeparator())
    let transcript = try await transcriber.transcribe(meeting, in: library)
    try library.completeTranscription(transcript, claim: claim)
    print("\(id): \(transcript.phrases.count) phrases, speakers: \(transcript.speakers.joined(separator: ", "))")
} catch TranscriptionInputError.unavailableAudio {
    exit(TranscriptionExit.retry)
} catch {
    FileHandle.standardError.write(Data("\(id): \(error)\n".utf8))
    exit(1)
}
