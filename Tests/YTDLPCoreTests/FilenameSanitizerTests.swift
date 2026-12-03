import XCTest
@testable import YTDLPCore

/// Filename template `%(title)s-%(id)s.%(ext)s` + sanitising. No network.
final class FilenameSanitizerTests: XCTestCase {

    func testTemplate() {
        let video = VideoInfo(
            videoID: "dQw4w9WgXcQ", title: "Test Video",
            webpageURLString: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            extractor: "youtube", formats: []
        )
        let format = MediaFormat(formatID: "137", ext: "mp4", resolution: "1080p")
        XCTAssertEqual(FilenameSanitizer.filename(for: video, format: format), "Test Video-dQw4w9WgXcQ.mp4")
    }

    func testIllegalCharactersReplaced() {
        XCTAssertEqual(FilenameSanitizer.sanitize("a/b\\c:d*e?f\"g<h>i|j"), "a_b_c_d_e_f_g_h_i_j")
    }

    func testLeadingTrailingDotsAndSpacesStripped() {
        XCTAssertEqual(FilenameSanitizer.sanitize("...hello world..."), "hello world")
    }

    func testEmptyBecomesVideo() {
        XCTAssertEqual(FilenameSanitizer.sanitize("///"), "video")
        XCTAssertEqual(FilenameSanitizer.sanitize(""), "video")
    }

    func testLongNameCapped() {
        let long = String(repeating: "a", count: 300)
        XCTAssertLessThanOrEqual(FilenameSanitizer.sanitize(long).count, 200)
    }

    func testChineseTitleKept() {
        // Full-width punctuation is legal on APFS, so it is kept as-is;
        // only ASCII filesystem-illegal characters are replaced.
        XCTAssertEqual(FilenameSanitizer.sanitize("测试视频：第一集"), "测试视频：第一集")
        XCTAssertEqual(FilenameSanitizer.sanitize("测试/视频"), "测试_视频")
    }
}
