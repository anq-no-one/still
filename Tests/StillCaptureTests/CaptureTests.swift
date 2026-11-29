import Foundation
import Testing
@testable import StillCapture

@Suite struct HTTPRequestTests {
    private func request(_ body: String, origin: String = CaptionBridge.extensionOrigin, length: Int? = nil) -> Data {
        Data("POST /captions HTTP/1.1\r\nHost: 127.0.0.1\r\nOrigin: \(origin)\r\nContent-Length: \(length ?? body.utf8.count)\r\n\r\n\(body)".utf8)
    }

    @Test func readsMethodPathOriginAndBody() {
        let parsed = HTTPRequest.parse(request(#"{"a":1}"#))

        #expect(parsed == .complete(HTTPRequest(method: "POST", path: "/captions", origin: CaptionBridge.extensionOrigin, body: Data(#"{"a":1}"#.utf8))))
    }

    @Test func waitsForTheWholeBody() {
        #expect(HTTPRequest.parse(request("{", length: 10)) == .incomplete)
        #expect(HTTPRequest.parse(Data("POST /captions HTTP/1.1\r\nOrigin: x".utf8)) == .incomplete)
    }
}

@Suite struct MeetCaptionLayoutTests {
    @Test func smallerSingleLinesAreNames() {
        let names = MeetCaptionLayout.nameBlocks(lines: [1, 1, 1, 2], heights: [16, 25, 15, 0])

        #expect(names == [true, false, true, false])
    }

    @Test func withoutSizesNamesAlternateFromTheNewestCaption() {
        let names = MeetCaptionLayout.nameBlocks(lines: [1, 1, 1, 1, 1], heights: [0, 0, 0, 0, 0])

        #expect(names == [false, true, false, true, false])
    }
}
