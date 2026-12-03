import XCTest
@testable import YTDLPCore

/// YouTube Innertube player-response parsing, using the bundled fixture —
/// no network. The fixture contains a combined 360p format, 1080p/720p
/// video-only formats, two audio-only formats, and one ciphered 1080p VP9
/// format that must be counted, not used.
final class YouTubeParsingTests: XCTestCase {

    private func fixtureData() throws -> Data {
        guard let url = Bundle.module.url(forResource: "youtube-player", withExtension: "json", subdirectory: "Fixtures") else {
            XCTFail("Missing fixture Tests/YTDLPCoreTests/Fixtures/youtube-player.json")
            throw ExtractorError.parsingFailed("fixture missing")
        }
        return try Data(contentsOf: url)
    }

    func testParsesFormatsAndMetadata() async throws {
        let data = try fixtureData()
        let response = try JSONDecoder().decode(YouTubeExtractor.PlayerResponse.self, from: data)
        let extractor = YouTubeExtractor()
        let info = try await extractor.parsePlayerResponse(
            response,
            videoID: "dQw4w9WgXcQ",
            webpageURL: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!
        )

        XCTAssertEqual(info.videoID, "dQw4w9WgXcQ")
        XCTAssertEqual(info.title, "Test Video Title")
        XCTAssertEqual(info.uploader, "Test Channel")
        XCTAssertEqual(info.duration, 60)
        XCTAssertEqual(info.extractor, "youtube")
        XCTAssertEqual(info.formats.count, 5)
        XCTAssertEqual(info.cipheredFormatCount, 1)

        // Best video is the 1080p mp4 (itag 137); the ciphered VP9 (itag 248)
        // must not appear at all.
        XCTAssertFalse(info.formats.contains { $0.formatID == "248" })
        XCTAssertEqual(FormatSelector.bestVideo(from: info.formats)?.formatID, "137")
        XCTAssertEqual(FormatSelector.bestAudio(from: info.formats)?.formatID, "251")
        XCTAssertEqual(FormatSelector.bestCombined(from: info.formats)?.formatID, "18")
    }

    func testVideoIDExtraction() {
        XCTAssertEqual(
            YouTubeExtractor.videoID(from: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42")!),
            "dQw4w9WgXcQ"
        )
        XCTAssertEqual(
            YouTubeExtractor.videoID(from: URL(string: "https://youtu.be/dQw4w9WgXcQ")!),
            "dQw4w9WgXcQ"
        )
        XCTAssertEqual(
            YouTubeExtractor.videoID(from: URL(string: "https://www.youtube.com/shorts/dQw4w9WgXcQ")!),
            "dQw4w9WgXcQ"
        )
        XCTAssertNil(YouTubeExtractor.videoID(from: URL(string: "https://www.youtube.com/")!))
    }

    func testNonOKPlayabilityThrows() async throws {
        let data = try fixtureData()
        // Rebuild the fixture response with a LOGIN_REQUIRED status.
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        json["playabilityStatus"] = ["status": "LOGIN_REQUIRED", "reason": "Please sign in"]
        json.removeValue(forKey: "streamingData")
        let altered = try JSONSerialization.data(withJSONObject: json)
        let response = try JSONDecoder().decode(YouTubeExtractor.PlayerResponse.self, from: altered)
        let extractor = YouTubeExtractor()
        do {
            _ = try await extractor.parsePlayerResponse(
                response, videoID: "dQw4w9WgXcQ",
                webpageURL: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!
            )
            XCTFail("Expected a playability error")
        } catch let error as ExtractorError {
            XCTAssertEqual(error, .playability("Please sign in"))
        }
    }
}
