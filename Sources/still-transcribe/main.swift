import Foundation
import StillCore
import StillEngine

let arguments = CommandLine.arguments.dropFirst()
guard let id = arguments.first else {
    FileHandle.standardError.write(Data("usage: still-transcribe <meeting-id> [--device <name>]\n".utf8))
    exit(64)
}
let device = arguments.drop { $0 != "--device" }.dropFirst().first ?? Host.current().localizedName ?? "mac"
let library = Library(root: LibraryLocation.resolve())

do {
    let meeting = try library.meeting(id)
    try library.lease(id, to: device, at: Date())
    defer { library.releaseLease(of: id) }

    let transcriber = MeetingTranscriber(recognizer: ParakeetRecognizer(), separator: PyannoteSeparator())
    let transcript = try await transcriber.transcribe(meeting, in: library)
    try library.save(transcript, of: meeting)
    print("\(id): \(transcript.phrases.count) phrases, speakers: \(transcript.speakers.joined(separator: ", "))")
} catch {
    FileHandle.standardError.write(Data("\(id): \(error)\n".utf8))
    exit(1)
}
