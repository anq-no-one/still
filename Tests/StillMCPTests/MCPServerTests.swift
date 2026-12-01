import Foundation
import Testing
import StillCore
@testable import StillMCP

@Suite struct MCPServerTests {
    let library: Library
    let server: MCPServer

    init() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "still-mcp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        library = Library(root: root)
        server = MCPServer(library: library)

        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let planning = Meeting(id: "planning", title: "Planning", app: "Microsoft Teams", startedAt: start, endedAt: start.addingTimeInterval(1800), recordedOn: "mac", tracks: [Track(role: .me, file: "me.m4a", startOffset: 0)])
        try library.create(planning)
        try library.save(Transcript(phrases: [
            Phrase(speaker: "Anna", start: 65, end: 68, text: "The release moves to Friday."),
            Phrase(speaker: "Me", start: 70, end: 71, text: "Friday works for me."),
        ]), of: planning)
        try library.create(Meeting(id: "standup", title: "Standup", app: "Zoom", startedAt: start.addingTimeInterval(-86400), endedAt: start, recordedOn: "mac"))
    }

    private func call(_ method: String, _ params: JSON = [:]) throws -> JSON {
        let request: JSON = ["jsonrpc": "2.0", "id": 1, "method": .string(method), "params": params]
        let reply = try #require(server.respond(to: try JSONEncoder().encode(request)))
        return try JSONDecoder().decode(JSON.self, from: reply)
    }

    private func text(_ reply: JSON) -> String? {
        if case .array(let content) = reply["result"]?["content"] { content.first?["text"]?.string } else { nil }
    }

    @Test func initializeAdvertisesTools() throws {
        let reply = try call("initialize", ["protocolVersion": "2025-06-18"])

        #expect(reply["result"]?["serverInfo"]?["name"]?.string == "still")
        #expect(reply["result"]?["capabilities"]?["tools"] != nil)
    }

    @Test func listsThreeReadOnlyTools() throws {
        guard case .array(let tools) = try call("tools/list")["result"]?["tools"] else { Issue.record("no tools"); return }

        #expect(tools.compactMap { $0["name"]?.string } == ["list_meetings", "get_transcript", "search_transcripts"])
    }

    @Test func listShowsSpeakersAndStatus() throws {
        let listing = try #require(text(try call("tools/call", ["name": "list_meetings", "arguments": [:]])))

        #expect(listing.contains("planning | "))
        #expect(listing.contains("speakers: Anna, Me"))
        #expect(listing.contains("standup | ") && listing.contains("not transcribed yet"))
    }

    @Test func lostAudioIsReportedInsteadOfAWaitingTranscript() throws {
        var lost = Meeting(id: "lost", title: "Lost", app: "Zoom", startedAt: Date(timeIntervalSince1970: 1_700_000_000), recordedOn: "mac",
                           tracks: [Track(role: .me, file: "me.caf", startOffset: 0)])
        lost.close(at: lost.startedAt.addingTimeInterval(60), audioReadable: false)
        try library.create(lost)

        let listing = try #require(text(try call("tools/call", ["name": "list_meetings", "arguments": ["query": "lost"]])))
        let reply = try #require(text(try call("tools/call", ["name": "get_transcript", "arguments": ["id": "lost"]])))

        #expect(listing.hasSuffix("| 1 min | audio lost"))
        #expect(reply.contains("can not be read"))
    }

    @Test func listFiltersBySpeaker() throws {
        let listing = try #require(text(try call("tools/call", ["name": "list_meetings", "arguments": ["query": "anna"]])))

        #expect(listing.contains("planning"))
        #expect(!listing.contains("standup"))
    }

    @Test func transcriptNamesWhoSaidEachLine() throws {
        let markdown = try #require(text(try call("tools/call", ["name": "get_transcript", "arguments": ["id": "planning"]])))

        #expect(markdown.contains("**[00:01:05] Anna:** The release moves to Friday."))
    }

    @Test func searchFindsLinesBySpeaker() throws {
        let all = try #require(text(try call("tools/call", ["name": "search_transcripts", "arguments": ["query": "friday"]])))
        let anna = try #require(text(try call("tools/call", ["name": "search_transcripts", "arguments": ["query": "friday", "speaker": "Anna"]])))

        #expect(all.split(separator: "\n").count == 2)
        #expect(anna == "planning [00:01:05] Anna: The release moves to Friday.")
    }

    @Test func unknownMeetingIsAToolError() throws {
        let reply = try call("tools/call", ["name": "get_transcript", "arguments": ["id": "../../etc"]])

        #expect(reply["result"]?["isError"] == .bool(true))
    }

    @Test func notificationsGetNoReplyAndGarbageGetsAParseError() throws {
        #expect(server.respond(to: Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)) == nil)
        let garbage = try #require(server.respond(to: Data("nope".utf8)))
        #expect(String(decoding: garbage, as: UTF8.self).contains("-32700"))
    }
}
