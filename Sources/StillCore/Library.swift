import Foundation

public enum LibraryError: Error, Equatable {
    case invalidMeetingID(String)
    case missingMeeting(String)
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
        try Data(transcript.markdown(for: meeting).utf8).write(to: try file("transcript.md", of: meeting.id), options: .atomic)
    }

    public func transcript(of id: String) -> Transcript? {
        guard let url = try? file("transcript.json", of: id), let data = try? Data(contentsOf: url) else { return nil }
        return try? Self.decoder.decode(Transcript.self, from: data)
    }

    public func markdown(of id: String) -> String? {
        guard let url = try? file("transcript.md", of: id) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    public func untranscribed(by device: String, at now: Date) -> [Meeting] {
        meetings().filter { meeting in
            meeting.endedAt != nil
                && !meeting.tracks.isEmpty
                && transcript(of: meeting.id) == nil
                && !isLeased(meeting.id, toSomeoneOtherThan: device, at: now)
        }
    }

    /// Closes recordings an interrupted app left open, so they get transcribed instead of lingering.
    /// A recording is interrupted when it has no end time and none of its files changed for `quietFor` seconds
    /// (a recording still being written by another Still keeps touching them). Only recordings whose audio
    /// `canRead` accepts are closed; the end time is the last write to any of its files.
    @discardableResult
    public func recoverInterrupted(at now: Date, quietFor: TimeInterval = 120, canRead: (URL) -> Bool) -> [String] {
        var recovered: [String] = []
        for var meeting in meetings() where meeting.endedAt == nil && !meeting.tracks.isEmpty {
            guard let urls = try? meeting.tracks.map({ try audio(of: $0, in: meeting) }),
                  urls.allSatisfy(canRead),
                  let folder = try? folder(for: meeting.id),
                  let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
            else { continue }
            let written = names.compactMap { name in
                (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: name).path))?[.modificationDate] as? Date
            }
            guard let last = written.max(), now.timeIntervalSince(last) >= quietFor else { continue }
            meeting.endedAt = max(last, meeting.startedAt)
            if (try? save(meeting)) != nil { recovered.append(meeting.id) }
        }
        return recovered
    }

    public func lease(_ id: String, to device: String, at now: Date) throws {
        try write(Lease(device: device, since: now), to: try file("lease.json", of: id))
    }

    public func releaseLease(of id: String) {
        guard let url = try? file("lease.json", of: id) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    public func delete(_ id: String) throws {
        try FileManager.default.removeItem(at: try folder(for: id))
    }

    private func isLeased(_ id: String, toSomeoneOtherThan device: String, at now: Date) -> Bool {
        guard let url = try? file("lease.json", of: id),
              let data = try? Data(contentsOf: url),
              let lease = try? Self.decoder.decode(Lease.self, from: data)
        else { return false }
        return lease.device != device && now.timeIntervalSince(lease.since) < Self.staleLease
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
    let device: String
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
