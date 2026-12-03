import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Models
//
// Mirrors the data yt-dlp's extractors return (info dicts), reduced to what
// a download UI needs: identity, title, uploader, duration, thumbnail and
// the list of formats. yt-dlp concept: `YoutubeDL.extract_info()` ->
// `{'id', 'title', 'uploader', 'duration', 'thumbnail', 'formats': [...]}`.

/// One downloadable stream. yt-dlp concept: one entry of `info['formats']`.
public struct MediaFormat: Identifiable, Hashable, Codable, Sendable {
    /// yt-dlp `format_id` (YouTube: itag; generic: "http-0", "hls-0", ...).
    public let formatID: String
    public var id: String { formatID }

    /// File extension, e.g. "mp4", "webm", "m4a".
    public let ext: String
    /// Human label, e.g. "1080p", "720p60", "audio only".
    public let resolution: String
    public let width: Int?
    public let height: Int?
    /// Frames per second (video formats).
    public let fps: Double?
    /// Total bitrate in kbps (yt-dlp `tbr`).
    public let tbr: Double?
    /// Audio bitrate in kbps (yt-dlp `abr`).
    public let audioBitrate: Double?
    /// File size in bytes when the server reports it (yt-dlp `filesize`).
    public let filesize: Int64?
    /// Direct media URL. `nil` for ciphered / indirect formats.
    public let urlString: String?
    /// Transport: "https" or "m3u8" (HLS).
    public let mediaProtocol: String
    public let videoCodec: String?
    public let audioCodec: String?

    public var url: URL? {
        guard let urlString else { return nil }
        return URL(string: urlString)
    }

    /// Audio-only stream (yt-dlp: `vcodec == 'none'`).
    public var isAudioOnly: Bool {
        (videoCodec == nil || videoCodec == "none") && audioCodec != nil && audioCodec != "none"
    }

    /// Video-only stream (yt-dlp: `acodec == 'none'`).
    public var isVideoOnly: Bool {
        (audioCodec == nil || audioCodec == "none") && videoCodec != nil && videoCodec != "none"
    }

    /// Combined audio+video in one file (yt-dlp: both codecs present).
    public var isCombined: Bool { !isAudioOnly && !isVideoOnly }

    public init(
        formatID: String,
        ext: String,
        resolution: String,
        width: Int? = nil,
        height: Int? = nil,
        fps: Double? = nil,
        tbr: Double? = nil,
        audioBitrate: Double? = nil,
        filesize: Int64? = nil,
        urlString: String? = nil,
        mediaProtocol: String = "https",
        videoCodec: String? = nil,
        audioCodec: String? = nil
    ) {
        self.formatID = formatID
        self.ext = ext
        self.resolution = resolution
        self.width = width
        self.height = height
        self.fps = fps
        self.tbr = tbr
        self.audioBitrate = audioBitrate
        self.filesize = filesize
        self.urlString = urlString
        self.mediaProtocol = mediaProtocol
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
    }
}

/// Resolved video metadata. yt-dlp concept: the info dict of one video.
public struct VideoInfo: Identifiable, Hashable, Codable, Sendable {
    public var id: String { videoID }

    public let videoID: String
    public let title: String
    public let uploader: String?
    /// Duration in seconds (yt-dlp `duration`).
    public let duration: Double?
    public let thumbnailURLString: String?
    public let webpageURLString: String
    /// Which extractor produced this (e.g. "youtube", "generic").
    public let extractor: String
    /// All usable formats (ciphered formats are excluded; see
    /// `cipheredFormatCount`).
    public let formats: [MediaFormat]
    /// Formats that existed but were unusable because their URL is hidden
    /// behind a signature cipher (YouTube). yt-dlp would decipher these with
    /// the player JS; this port does not. They are counted, never faked.
    public let cipheredFormatCount: Int

    public var thumbnailURL: URL? {
        guard let thumbnailURLString else { return nil }
        return URL(string: thumbnailURLString)
    }

    public var webpageURL: URL? { URL(string: webpageURLString) }

    public init(
        videoID: String,
        title: String,
        uploader: String? = nil,
        duration: Double? = nil,
        thumbnailURLString: String? = nil,
        webpageURLString: String,
        extractor: String,
        formats: [MediaFormat],
        cipheredFormatCount: Int = 0
    ) {
        self.videoID = videoID
        self.title = title
        self.uploader = uploader
        self.duration = duration
        self.thumbnailURLString = thumbnailURLString
        self.webpageURLString = webpageURLString
        self.extractor = extractor
        self.formats = formats
        self.cipheredFormatCount = cipheredFormatCount
    }
}

// MARK: - Errors

/// Errors surfaced to the UI. Every case maps to a localized string in the
/// plugin (see `home.error.*` keys); nothing is silently swallowed.
public enum ExtractorError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case unsupportedHost(String)
    case networkFailure(String)
    case httpStatus(Int)
    case noFormats
    /// Every format was signature-ciphered (YouTube). Honest failure, not a
    /// silent empty list: yt-dlp would decipher the signature with the
    /// player JS; this port cannot.
    case cipheredOnly
    case parsingFailed(String)
    case playability(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url): return "Invalid URL: \(url)"
        case .unsupportedHost(let host): return "Unsupported host: \(host)"
        case .networkFailure(let detail): return "Network failure: \(detail)"
        case .httpStatus(let code): return "HTTP status \(code)"
        case .noFormats: return "No downloadable formats found"
        case .cipheredOnly: return "All formats are signature-encrypted"
        case .parsingFailed(let detail): return "Parsing failed: \(detail)"
        case .playability(let reason): return "Video not playable: \(reason)"
        }
    }

    /// Localization key used by the plugin UI (see Localizable.strings).
    public var localizationKey: String {
        switch self {
        case .invalidURL: return "home.error.invalidURL"
        case .unsupportedHost: return "home.error.unsupported"
        case .networkFailure, .httpStatus: return "home.error.network"
        case .noFormats: return "home.error.noFormats"
        case .cipheredOnly: return "home.error.cipheredOnly"
        case .parsingFailed, .playability: return "home.error.resolveFailed"
        }
    }
}
