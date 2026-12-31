import XCTest
@testable import Earmark

/// Player against a stubbed Audiobookshelf API: two single-file books with chapters at 0 and 100 s.
@MainActor
final class PlayerTests: XCTestCase {
    private var player: Player!
    private let api = API(server: URL(string: "http://abs.test")!, token: "t")

    override func setUp() async throws {
        URLProtocol.registerClass(StubABS.self)
        player = Player()
    }

    override func tearDown() async throws {
        player.pause()
        URLProtocol.unregisterClass(StubABS.self)
    }

    private func book(_ id: String) async throws -> AbsLibraryItem { try await api.item(id) }

    func testOpenResumesAtTheSavedPosition() async throws {
        await player.open(try await book("a"), api: api)
        XCTAssertNil(player.error)
        XCTAssertEqual(player.position, 40)
        XCTAssertEqual(player.currentChapter?.title, "First")
    }

    func testOpenAtAChapterIgnoresTheSavedPosition() async throws {
        await player.open(try await book("a"), api: api, at: 100)
        XCTAssertEqual(player.position, 100)
        XCTAssertEqual(player.currentChapter?.title, "Second")
    }

    // Both books keep these positions in file 0, so the file has to change with the book.
    func testOpeningAnotherBookLoadsItsAudio() async throws {
        await player.open(try await book("a"), api: api)
        XCTAssertEqual(player.streamURL?.path, "/api/items/a/file/a1")
        await player.open(try await book("b"), api: api, at: 100)
        XCTAssertEqual(player.item?.id, "b")
        XCTAssertEqual(player.streamURL?.path, "/api/items/b/file/b1")
    }
}

private final class StubABS: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "abs.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let path = request.url!.path, id = request.url!.lastPathComponent
        var status = 200, body = "{}"
        if path.hasPrefix("/api/me/progress/") {
            body = #"{"libraryItemId":"\#(id)","currentTime":40,"duration":300,"progress":0.13,"isFinished":false}"#
        } else if path == "/api/items/\(id)" {
            body = #"{"id":"\#(id)","media":{"duration":300,"metadata":{"title":"Book \#(id)"},"# +
                #""chapters":[{"id":0,"start":0,"end":100,"title":"First"},{"id":1,"start":100,"end":300,"title":"Second"}],"# +
                #""audioFiles":[{"index":1,"ino":"\#(id)1","duration":300}]}}"#
        } else {
            status = 404
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
