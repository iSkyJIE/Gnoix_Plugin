import XCTest
@testable import YTDLPCore

/// Format selection mirrors yt-dlp `-f` presets. No network is used here.
final class FormatSelectorTests: XCTestCase {

    private func video(
        id: String, height: Int, fps: Double = 30, tbr: Double = 1000,
        ext: String = "mp4", audioCodec: String? = "none"
    ) -> MediaFormat {
        MediaFormat(
            formatID: id, ext: ext, resolution: "\(height)p",
            width: height * 16 / 9, height: height, fps: fps, tbr: tbr,
            urlString: "https://example.com/\(id).\(ext)",
            videoCodec: "avc1.640028", audioCodec: audioCodec
        )
    }

    private func audio(id: String, abr: Double, ext: String = "m4a") -> MediaFormat {
        MediaFormat(
            formatID: id, ext: ext, resolution: "audio only",
            tbr: abr, audioBitrate: abr,
            urlString: "https://example.com/\(id).\(ext)",
            videoCodec: "none", audioCodec: "mp4a.40.2"
        )
    }

    private func combined(id: String, height: Int, ext: String = "mp4") -> MediaFormat {
        MediaFormat(
            formatID: id, ext: ext, resolution: "\(height)p",
            width: height * 16 / 9, height: height, fps: 30, tbr: 800,
            urlString: "https://example.com/\(id).\(ext)",
            videoCodec: "avc1.42001E", audioCodec: "mp4a.40.2"
        )
    }

    func testBestVideoPicksHighestResolution() {
        let formats = [video(id: "136", height: 720), video(id: "137", height: 1080), video(id: "135", height: 480)]
        XCTAssertEqual(FormatSelector.bestVideo(from: formats)?.formatID, "137")
    }

    func testBestVideoRespectsMaxHeight() {
        let formats = [video(id: "136", height: 720), video(id: "137", height: 1080)]
        XCTAssertEqual(FormatSelector.bestVideo(from: formats, maxHeight: 720)?.formatID, "136")
    }

    func testBestVideoPrefersHigherFpsOnTie() {
        let formats = [video(id: "a", height: 720, fps: 30), video(id: "b", height: 720, fps: 60)]
        XCTAssertEqual(FormatSelector.bestVideo(from: formats)?.formatID, "b")
    }

    func testBestAudioPicksHighestBitrate() {
        let formats = [audio(id: "140", abr: 128), audio(id: "251", abr: 160, ext: "webm")]
        XCTAssertEqual(FormatSelector.bestAudio(from: formats)?.formatID, "251")
    }

    func testBestCombinedPrefersMp4OverWebm() {
        let formats = [combined(id: "43", height: 360, ext: "webm"), combined(id: "18", height: 360, ext: "mp4")]
        XCTAssertEqual(FormatSelector.bestCombined(from: formats)?.formatID, "18")
    }

    func testBestVideoPlusBestAudio() {
        let formats = [
            video(id: "137", height: 1080), video(id: "136", height: 720),
            audio(id: "140", abr: 128), audio(id: "251", abr: 160, ext: "webm"),
            combined(id: "18", height: 360),
        ]
        let selection = FormatSelector.select(from: formats, preference: .bestVideoPlusBestAudio)
        XCTAssertEqual(selection.video?.formatID, "137")
        XCTAssertEqual(selection.audio?.formatID, "251")
        XCTAssertNil(selection.combined)
    }

    func testBestPrefersCombinedThenFallsBack() {
        let withCombined = [video(id: "137", height: 1080), audio(id: "140", abr: 128), combined(id: "18", height: 360)]
        let selection = FormatSelector.select(from: withCombined, preference: .best)
        XCTAssertEqual(selection.combined?.formatID, "18")

        let videoOnly = [video(id: "137", height: 1080), audio(id: "140", abr: 128)]
        let fallback = FormatSelector.select(from: videoOnly, preference: .best)
        XCTAssertNil(fallback.combined)
        XCTAssertEqual(fallback.video?.formatID, "137")
        XCTAssertEqual(fallback.audio?.formatID, "140")
    }

    func testAudioOnlyPreference() {
        let formats = [video(id: "137", height: 1080), audio(id: "140", abr: 128)]
        let selection = FormatSelector.select(from: formats, preference: .audioOnly)
        XCTAssertNil(selection.video)
        XCTAssertEqual(selection.audio?.formatID, "140")
    }

    func testFormatsWithoutURLAreIgnored() {
        let noURL = MediaFormat(formatID: "999", ext: "mp4", resolution: "1080p", height: 1080, urlString: nil)
        let formats = [noURL, video(id: "136", height: 720)]
        XCTAssertEqual(FormatSelector.bestVideo(from: formats)?.formatID, "136")
    }
}
