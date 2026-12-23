import Foundation

public enum LibraryError: Error, Equatable {
    case invalidMeetingID(String)
    case missingMeeting(String)
    case expiredTranscriptionClaim
    case unavailableTranscriptionClaim
}

public enum MeetingStatus: Sendable, Equatable {
    case recording
    case waiting
    case audioLost
    case transcribed

    public init(meeting: Meeting, transcript: Transcript?) {
        if transcript != nil { self = .transcribed }
        else if meeting.audioLost { self = .audioLost }
        else if meeting.endedAt == nil { self = .recording }
        else { self = .waiting }
    }
}

public struct TranscriptionClaim: Sendable {
    let meetingID: String
    let token: UUID
}

public struct Library: Sendable {
    public static let staleLease: TimeInterval = 3 * 60 * 60

    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public func create(_ meeting: Meeting) throws {
        try FileManager.default.createDirectory(at: try folder(for: meeting.id), withIntermediateDirectories: true)
        try save(meeting)
    }

    public func save(_ meeting: Meeting) throws {
        try write(meeting, to: try file("meeting.json", of: meeting.id))
    }

    public func meeting(_ id: String) throws -> Meeting {
        let url = try file("meeting.json", of: id)
        guard let data = try? Data(contentsOf: url) else { throw LibraryError.missingMeeting(id) }
        return try Self.decoder.decode(Meeting.self, from: data)
    }

    public func meetings() -> [Meeting] {
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return folders
            .filter(Self.isValid)
            .compactMap { try? meeting($0) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    public func audio(of track: Track, in meeting: Meeting) throws -> URL {
        try file(track.file, of: meeting.id)
    }

    public func glossary() -> Glossary {
        Glossary((try? String(contentsOf: glossaryFile, encoding: .utf8)) ?? "")
    }

    public func editableGlossary() throws -> URL {
        if !FileManager.default.fileExists(atPath: glossaryFile.path) {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try Data(Glossary.template.utf8).write(to: glossaryFile, options: .atomic)
        }
        return glossaryFile
    }

    private var glossaryFile: URL {
        root.appending(path: "glossary.txt", directoryHint: .notDirectory)
    }

    public func cueWriter(for id: String) throws -> CueWriter {
        try CueWriter(url: try file("cues.jsonl", of: id))
    }

    public func cues(of id: String) -> [Cue] {
        guard let url = try? file("cues.jsonl", of: id),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return text.split(separator: "\n").compactMap { try? Self.decoder.decode(Cue.self, from: Data($0.utf8)) }
    }

    public func save(_ transcript: Transcript, of meeting: Meeting) throws {
        try write(transcript, to: try file("transcript.json", of: meeting.id))
        _ = try? exportMarkdown(transcript, of: meeting)
    }

    public func transcript(of id: String) -> Transcript? {
        guard let transcript = storedTranscript(of: id),
              transcript.verifiedInputs == true || !transcript.phrases.isEmpty else { return nil }
        return transcript
    }

    private func storedTranscript(of id: String) -> Transcript? {
        guard let url = try? file("transcript.json", of: id), let data = try? Data(contentsOf: url) else { return nil }
        return try? Self.decoder.decode(Transcript.self, from: data)
    }

    public func markdown(of id: String) -> String? {
        if let meeting = try? meeting(id), let transcript = transcript(of: id) {
            return transcript.markdown(for: meeting)
        }
        guard storedTranscript(of: id) == nil,
              let url = try? file("transcript.md", of: id) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    public func markdownFile(for meeting: Meeting) throws -> URL? {
        if let transcript = transcript(of: meeting.id) {
            return try exportMarkdown(transcript, of: meeting)
        }
        guard storedTranscript(of: meeting.id) == nil else { return nil }
        let url = try file("transcript.md", of: meeting.id)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func exportMarkdown(_ transcript: Transcript, of meeting: Meeting) throws -> URL {
        let url = try file("transcript.md", of: meeting.id)
        try Data(transcript.markdown(for: meeting).utf8).write(to: url, options: .atomic)
        return url
    }

    public func untranscribed(at now: Date) -> [Meeting] {
        meetings().filter { meeting in
            meeting.endedAt != nil
                && !meeting.audioLost
                && !meeting.tracks.isEmpty
                && transcript(of: meeting.id) == nil
                && !hasCurrentLease(meeting.id, at: now)
        }
    }

    @discardableResult
    public func recoverInterrupted(at now: Date, quietFor: TimeInterval = 120, canRead: (URL) -> Bool) -> [String] {
        meetings().compactMap { meeting in
            guard meeting.endedAt == nil else { return nil }
            return recover(meeting, at: now, quietFor: quietFor, canRead: canRead) ? meeting.id : nil
        }
    }

    private func recover(_ original: Meeting, at now: Date, quietFor: TimeInterval, canRead: (URL) -> Bool) -> Bool {
        guard let folder = try? folder(for: original.id),
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path),
              let last = lastWrite(in: folder, files: names),
              now.timeIntervalSince(last) >= quietFor else { return false }

        var meeting = original
        let inferred = [(Track.Role.me, "me.caf"), (.others, "others.caf"), (.room, "room.caf")]
        for (role, file) in inferred where !meeting.tracks.contains(where: { $0.role == role }) && names.contains(file) {
            meeting.tracks.append(Track(role: role, file: file, startOffset: 0))
        }
        let missing = meeting.tracks.filter { !names.contains($0.file) }
        guard missing.isEmpty || missing.count == meeting.tracks.count else { return false }
        let readable = meeting.tracks.filter { track in
            guard let url = try? audio(of: track, in: meeting) else { return false }
            return canRead(url)
        }
        let allReadable = !readable.isEmpty && readable.count == meeting.tracks.count
        guard allReadable || now.timeIntervalSince(last) >= Self.staleLease else { return false }
        guard let current = try? self.meeting(meeting.id), current == original,
              let currentNames = try? FileManager.default.contentsOfDirectory(atPath: folder.path),
              lastWrite(in: folder, files: currentNames) == last else { return false }

        if !readable.isEmpty { meeting.tracks = readable }
        meeting.close(at: last, audioReadable: !readable.isEmpty)
        return (try? save(meeting)) != nil
    }

    private func lastWrite(in folder: URL, files: [String]) -> Date? {
        files.compactMap { name in
            (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: name).path))?[.modificationDate] as? Date
        }.max()
    }

    public func claimTranscription(of id: String, token: UUID = UUID(), at now: Date) throws -> TranscriptionClaim? {
        try coordinateLease(of: id) { url in
            let meeting = try meeting(id)
            guard meeting.endedAt != nil, !meeting.audioLost, !meeting.tracks.isEmpty,
                  transcript(of: id) == nil, !Self.hasCurrentLease(at: url, now: now)
            else { return nil }
            try write(Lease(token: token, since: now), to: url)
            return TranscriptionClaim(meetingID: id, token: token)
        }
    }

    public func completeTranscription(_ transcript: Transcript, claim: TranscriptionClaim) throws {
        try coordinateLease(of: claim.meetingID) { url in
            guard Self.readLease(at: url)?.token == claim.token else { throw LibraryError.expiredTranscriptionClaim }
            let meeting = try meeting(claim.meetingID)
            if self.transcript(of: meeting.id) == nil {
                try save(transcript.verified(), of: meeting)
            }
        }
    }

    public func releaseTranscriptionClaim(of id: String, token: UUID) {
        try? coordinateLease(of: id) { url in
            guard Self.readLease(at: url)?.token == token else { return }
            try FileManager.default.removeItem(at: url)
        }
    }

    private func coordinateLease<Result>(of id: String, _ operation: (URL) throws -> Result) throws -> Result {
        let url = try file("lease.json", of: id)
        var coordinationError: NSError?
        var outcome: Swift.Result<Result, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { coordinated in
            outcome = Swift.Result { try operation(coordinated) }
        }
        if let coordinationError { throw coordinationError }
        guard let outcome else { throw LibraryError.unavailableTranscriptionClaim }
        return try outcome.get()
    }

    public func delete(_ id: String) throws {
        try FileManager.default.removeItem(at: try folder(for: id))
    }

    private func hasCurrentLease(_ id: String, at now: Date) -> Bool {
        guard let url = try? file("lease.json", of: id) else { return false }
        return Self.hasCurrentLease(at: url, now: now)
    }

    private static func hasCurrentLease(at url: URL, now: Date) -> Bool {
        guard let lease = readLease(at: url) else { return false }
        return now.timeIntervalSince(lease.since) < staleLease
    }

    private static func readLease(at url: URL) -> Lease? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(Lease.self, from: data)
    }

    private func folder(for id: String) throws -> URL {
        guard Self.isValid(id) else { throw LibraryError.invalidMeetingID(id) }
        return root.appending(path: id, directoryHint: .isDirectory)
    }

    private func file(_ name: String, of id: String) throws -> URL {
        try folder(for: id).appending(path: name, directoryHint: .notDirectory)
    }

    private func write<Value: Encodable>(_ value: Value, to url: URL) throws {
        try Self.encoder.encode(value).write(to: url, options: .atomic)
    }

    public static func isValid(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 80 && id.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

private struct Lease: Codable {
    let token: UUID?
    let since: Date
}

public final class CueWriter: @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    init(url: URL) throws {
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    deinit {
        try? handle.close()
    }

    public func append(_ cue: Cue) {
        guard var line = try? encoder.encode(cue) else { return }
        line.append(0x0A)
        lock.withLock { try? handle.write(contentsOf: line) }
    }
}
