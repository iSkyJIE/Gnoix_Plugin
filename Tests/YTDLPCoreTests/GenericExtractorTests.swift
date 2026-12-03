import XCTest
@testable import YTDLPCore

/// Generic extractor HTML parsing, using the bundled fixture — no network.
final class GenericExtractorTests: XCTestCase {

    private func fixtureHTML() throws -> String {
        guard let url = Bundle.module.url(forResource: "generic-page", withExtension: "html", subdirectory: "Fixtures"),
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            XCTFail("Missing fixture Tests/YTDLPCoreTests/Fixtures/generic-page.html")
            throw ExtractorError.parsingFailed("fixture missing")
        }
        return html
    }

    func testParsesOgVideoAndSources() throws {
        let html = try fixtureHTML()
        let info = try GenericExtractor.parseHTML(html, baseURL: URL(string: "https://example.com/watch/42")!)

        XCTAssertEqual(info.title, "Example Video Title")
        XCTAssertEqual(info.extractor, "generic")
        XCTAssertEqual(info.thumbnailURLString, "https://example.com/thumb.jpg")
        // og:video:secure_url (mp4) first, then the <source> mp4, then the
        // JSON-LD HLS URL — all three must be found, de-duplicated.
        XCTAssertEqual(info.formats.count, 3)
        XCTAssertTrue(info.formats.contains { $0.urlString == "https://cdn.example.com/video.mp4" })
        XCTAssertTrue(info.formats.contains { $0.mediaProtocol == "m3u8" })
    }

    func testPageWithoutMediaThrowsNoFormats() {
        let html = "<html><head><title>Nothing here</title></head><body>Hello</body></html>"
        XCTAssertThrowsError(try GenericExtractor.parseHTML(html, baseURL: URL(string: "https://example.com/")!)) { error in
            XCTAssertEqual(error as? ExtractorError, .noFormats)
        }
    }

    func testDirectMediaURL() {
        let extractor = GenericExtractor()
        let info = extractor.directVideo(url: URL(string: "https://cdn.example.com/clip.mp4")!)
        XCTAssertEqual(info.formats.count, 1)
        XCTAssertEqual(info.formats.first?.ext, "mp4")
        XCTAssertEqual(info.formats.first?.urlString, "https://cdn.example.com/clip.mp4")
    }

    func testEntityDecoding() {
        XCTAssertEqual(GenericExtractor.decodeEntities("Tom &amp; Jerry &quot;Hi&quot;"), "Tom & Jerry \"Hi\"")
    }
}
