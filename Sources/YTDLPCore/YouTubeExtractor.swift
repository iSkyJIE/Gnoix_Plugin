import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - YouTube extractor
//
// Swift port of yt-dlp's YouTube extractor (`yt_dlp/extractor/youtube.py`,
// `YoutubeIE`), reduced to the one path that works without login, cookies,
// a PO token or signature deciphering:
//
//   POST https://www.youtube.com/youtubei/v1/player  (Innertube, WEB client)
//   -> streamingData.formats + streamingData.adaptiveFormats
//   -> videoDetails for title / uploader / duration / thumbnail
//
// Honest limits (see docs/YTDLP-MAPPING.md):
//   * Formats whose URL is hidden behind `signatureCipher` are NOT usable
//     here — yt-dlp deciphers them with the player JS (`base.js`); this
//     port has no JS engine and no decipher implementation. They are
//     counted in `VideoInfo.cipheredFormatCount` and reported, never faked.
//   * No login / cookies / age-gate bypass / PO token: age-restricted,
//     private and login-gated videos fail with the playability reason.
//   * The WEB client version below rotates; yt-dlp bumps it in
//     `yt_dlp/extractor/youtube/_base.py`. If YouTube starts rejecting the
//     player call, bump `innertubeClientVersion` from upstream first.

public struct YouTubeExtractor: VideoExtractor {
    public let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: Innertube constants

    /// Public WEB API key baked into YouTube's own web pages and used by
    /// yt-dlp. It only authorises the player call; it is not a secret and
    /// not user credentials.
    private static let innertubeAPIKey = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
    private static let playerEndpoint = URL(string: "https://www.youtube.com/youtubei/v1/player")!
    private static let oEmbedEndpoint = URL(string: "https://www.youtube.com/oembed")!
    /// WEB client version. Bump from yt-dlp upstream when it goes stale.
    private static let innertubeClientVersion = "2.20250101.00.00"

    private static let hosts: Set<String> = [
        "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com",
        "youtu.be", "youtube-nocookie.com", "www.youtube-nocookie.com",
    ]

    public func canHandle(url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return Self.hosts.contains(host) && Self.videoID(from: url) != nil
    }

    /// Extract a YouTube video ID from watch / youtu.be / shorts / embed /
    /// live URLs. yt-dlp concept: `YoutubeIE._match_id()`.
    public static func videoID(from url: URL) -> String? {
        let host = url.host?.lowercased() ?? ""
        if host == "youtu.be" {
            let id = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return id.isEmpty ? nil : id
        }
        if let queryID = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "v" })?.value,
           !queryID.isEmpty {
            return queryID
        }
        // /shorts/<id>, /embed/<id>, /live/<id>, /v/<id>
        let segments = url.pathComponents.filter { $0 != "/" }
        if segments.count >= 2, ["shorts", "embed", "live", "v"].contains(segments[0]) {
            return segments[1]
        }
        return nil
    }

    public func extract(url: URL) async throws -> VideoInfo {
        guard let videoID = Self.videoID(from: url) else {
            throw ExtractorError.invalidURL(url.absoluteString)
        }
        let response = try await fetchPlayerResponse(videoID: videoID)
        return try await parsePlayerResponse(response, videoID: videoID, webpageURL: url)
    }

    // MARK: Network

    private func fetchPlayerResponse(videoID: String) async throws -> PlayerResponse {
        // NOTE: `URL.appending(queryItems:)` does not exist in
        // swift-corelibs-foundation on Linux (Swift 5.10), so build the URL
        // with URLComponents, which exists on both platforms.
        var components = URLComponents(url: Self.playerEndpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "key", value: Self.innertubeAPIKey)]
        guard let playerURL = components?.url else {
            throw ExtractorError.networkFailure("Cannot build player URL")
        }
        var request = URLRequest(url: playerURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "context": ["client": [
                "clientName": "WEB",
                "clientVersion": Self.innertubeClientVersion,
            ]],
            "videoId": videoID,
            "contentCheckOk": true,
            "racyCheckOk": true,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.fetchData(for: request)
        } catch {
            throw ExtractorError.networkFailure(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw ExtractorError.networkFailure("No HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ExtractorError.httpStatus(http.statusCode)
        }
        do {
            return try JSONDecoder().decode(PlayerResponse.self, from: data)
        } catch {
            throw ExtractorError.parsingFailed(error.localizedDescription)
        }
    }

    /// oEmbed fallback for title / author / thumbnail when the player
    /// response has no usable `videoDetails` (yt-dlp also falls back to
    /// the watch page / oEmbed for metadata).
    private func fetchOEmbed(videoID: String) async -> OEmbedResponse? {
        var components = URLComponents(url: Self.oEmbedEndpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=\(videoID)"),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components?.url else { return nil }
        guard let (data, _) = try? await session.fetchData(from: url) else { return nil }
        return try? JSONDecoder().decode(OEmbedResponse.self, from: data)
    }

    // MARK: Parsing (also used directly by tests, no network)

    /// Parse a decoded Innertube player response into a `VideoInfo`.
    /// Throws `.playability` / `.cipheredOnly` / `.noFormats` honestly
    /// instead of returning a half-empty result.
    public func parsePlayerResponse(_ response: PlayerResponse, videoID: String, webpageURL: URL) async throws -> VideoInfo {
        if let status = response.playabilityStatus?.status, status != "OK" {
            throw ExtractorError.playability(response.playabilityStatus?.reason ?? status)
        }

        var formats: [MediaFormat] = []
        var cipheredCount = 0
        for raw in (response.streamingData?.formats ?? []) + (response.streamingData?.adaptiveFormats ?? []) {
            if let format = Self.format(from: raw) {
                formats.append(format)
            } else if raw.signatureCipher != nil {
                cipheredCount += 1
            }
        }

        if formats.isEmpty {
            if cipheredCount > 0 { throw ExtractorError.cipheredOnly }
            throw ExtractorError.noFormats
        }

        var title = response.videoDetails?.title
        var uploader = response.videoDetails?.author
        var thumbnail = response.videoDetails?.thumbnail?.thumbnails?.last?.url
        let duration = response.videoDetails?.lengthSeconds.flatMap(Double.init)

        if title == nil || title?.isEmpty == true {
            if let oEmbed = await fetchOEmbed(videoID: videoID) {
                title = oEmbed.title
                uploader = uploader ?? oEmbed.authorName
                thumbnail = thumbnail ?? oEmbed.thumbnailURL
            }
        }

        return VideoInfo(
            videoID: videoID,
            title: (title?.isEmpty == false) ? title! : videoID,
            uploader: uploader,
            duration: duration,
            thumbnailURLString: thumbnail,
            webpageURLString: webpageURL.absoluteString,
            extractor: "youtube",
            formats: formats,
            cipheredFormatCount: cipheredCount
        )
    }

    /// One Innertube format entry -> `MediaFormat`, or `nil` when the entry
    /// carries no direct URL (signatureCipher: needs deciphering, which
    /// this port does not do).
    static func format(from raw: RawFormat) -> MediaFormat? {
        guard let urlString = raw.url, !urlString.isEmpty else { return nil }
        let (ext, videoCodec, audioCodec) = parseMimeType(raw.mimeType)
        let height = raw.height
        let resolution: String
        if let qualityLabel = raw.qualityLabel, !qualityLabel.isEmpty {
            resolution = qualityLabel
        } else if let height {
            resolution = "\(height)p"
        } else if audioCodec != nil && (videoCodec == nil || videoCodec == "none") {
            resolution = "audio only"
        } else {
            resolution = "unknown"
        }
        return MediaFormat(
            formatID: String(raw.itag),
            ext: ext,
            resolution: resolution,
            width: raw.width,
            height: height,
            fps: raw.fps.map(Double.init),
            tbr: raw.bitrate.map { Double($0) / 1000.0 },
            audioBitrate: raw.audioQuality == nil ? nil : (raw.bitrate.map { Double($0) / 1000.0 }),
            filesize: raw.contentLength.flatMap(Int64.init),
            urlString: urlString,
            mediaProtocol: "https",
            videoCodec: videoCodec,
            audioCodec: audioCodec
        )
    }

    /// `video/mp4; codecs="avc1.640028, mp4a.40.2"` -> ("mp4", "avc1.640028", "mp4a.40.2").
    static func parseMimeType(_ mimeType: String?) -> (ext: String, videoCodec: String?, audioCodec: String?) {
        guard let mimeType else { return ("mp4", nil, nil) }
        let parts = mimeType.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        let typePart = parts.first ?? "video/mp4"
        let ext = typePart.split(separator: "/").last.map(String.init) ?? "mp4"
        var videoCodec: String?
        var audioCodec: String?
        if let codecsPart = parts.first(where: { $0.hasPrefix("codecs=") }) {
            let codecs = codecsPart
                .replacingOccurrences(of: "codecs=", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            for codec in codecs {
                if codec.hasPrefix("avc") || codec.hasPrefix("vp") || codec.hasPrefix("av01") {
                    videoCodec = codec
                } else if codec.hasPrefix("mp4a") || codec == "opus" || codec.hasPrefix("vorbis") {
                    audioCodec = codec
                }
            }
        }
        // Audio-only mime types carry no video codec at all.
        if typePart.hasPrefix("audio/") { videoCodec = "none" }
        if typePart.hasPrefix("video/") && audioCodec == nil && videoCodec == nil {
            // Video-only container (e.g. itag 137): audio codec is absent.
            audioCodec = "none"
        }
        return (ext, videoCodec, audioCodec)
    }

    // MARK: - Decodable wire types

    public struct PlayerResponse: Decodable {
        public let playabilityStatus: PlayabilityStatus?
        public let streamingData: StreamingData?
        public let videoDetails: VideoDetails?
    }

    public struct PlayabilityStatus: Decodable {
        public let status: String?
        public let reason: String?
    }

    public struct StreamingData: Decodable {
        public let formats: [RawFormat]?
        public let adaptiveFormats: [RawFormat]?
    }

    public struct RawFormat: Decodable {
        public let itag: Int
        public let mimeType: String?
        public let bitrate: Int?
        public let width: Int?
        public let height: Int?
        public let fps: Int?
        public let quality: String?
        public let qualityLabel: String?
        public let url: String?
        public let signatureCipher: String?
        public let audioQuality: String?
        public let contentLength: String?
        public let approxDurationMs: String?
    }

    public struct VideoDetails: Decodable {
        public let videoId: String?
        public let title: String?
        public let lengthSeconds: String?
        public let channelId: String?
        public let author: String?
        public let isLiveContent: Bool?
        public let thumbnail: Thumbnails?
    }

    public struct Thumbnails: Decodable {
        public let thumbnails: [Thumbnail]?
    }

    public struct Thumbnail: Decodable {
        public let url: String?
        public let width: Int?
        public let height: Int?
    }

    public struct OEmbedResponse: Decodable {
        public let title: String?
        public let authorName: String?
        public let thumbnailURL: String?

        enum CodingKeys: String, CodingKey {
            case title
            case authorName = "author_name"
            case thumbnailURL = "thumbnail_url"
        }
    }
}
