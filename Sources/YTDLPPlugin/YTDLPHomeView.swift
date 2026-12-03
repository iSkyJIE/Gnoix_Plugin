import SwiftUI
import UIKit
import YTDLPCore
import GnoixPluginKit

// MARK: - Home view
//
// Paste a link -> resolve -> pick a format -> play in the host web player
// or download into the module's data directory. All user-visible strings
// go through `L.string(_:)` (plugin bundle, zh-Hans + en); no hardcoded
// Chinese-only UI. History is kept in `context.preferences` (max 20).

struct HistoryEntry: Codable, Identifiable {
    var id: String { url }
    let url: String
    let title: String
    let date: Date
}

@MainActor
final class YTDLPViewModel: ObservableObject {
    let context: GnoixModuleContext
    private let downloadService = DownloadService()

    @Published var urlText = ""
    @Published var isResolving = false
    @Published var video: VideoInfo?
    @Published var selectedFormatID: String?
    @Published var errorKey: String?
    @Published var downloadProgress: Double?
    @Published var downloadedFileName: String?
    @Published var history: [HistoryEntry] = []
    @Published var showPlayer = false

    private static let historyKey = "com.gnoix.plugin.ytdlp.history"
    private static let formatPreferenceKey = "com.gnoix.plugin.ytdlp.formatPreference"
    private static let maxHeightKey = "com.gnoix.plugin.ytdlp.maxHeight"

    init(context: GnoixModuleContext) {
        self.context = context
        loadHistory()
    }

    var formatPreference: FormatPreference {
        FormatPreference(rawValue: context.preferences.string(forKey: Self.formatPreferenceKey) ?? "")
            ?? .bestVideoPlusBestAudio
    }

    var maxHeight: Int? {
        let value = context.preferences.integer(forKey: Self.maxHeightKey)
        return value > 0 ? value : nil
    }

    var selectedFormat: MediaFormat? {
        video?.formats.first { $0.formatID == selectedFormatID }
    }

    /// Default pick for the current settings (yt-dlp `-f` equivalent).
    var suggestedSelection: FormatSelection? {
        guard let video else { return nil }
        return FormatSelector.select(from: video.formats, preference: formatPreference, maxHeight: maxHeight)
    }

    func pasteFromClipboard() {
        if let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            urlText = text
        }
    }

    func resolve() async {
        let input = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            errorKey = "home.error.invalidURL"
            return
        }
        guard context.network.isConnected else {
            errorKey = "home.error.network"
            return
        }
        isResolving = true
        errorKey = nil
        video = nil
        selectedFormatID = nil
        downloadedFileName = nil
        defer { isResolving = false }
        do {
            let info = try await ExtractorRegistry.extract(urlString: input)
            video = info
            // Pre-select the format the current `-f` preference would pick.
            if let selection = FormatSelector.select(from: info.formats, preference: formatPreference, maxHeight: maxHeight).downloadTargets.first {
                selectedFormatID = selection.formatID
            } else {
                selectedFormatID = info.formats.first?.formatID
            }
            addToHistory(url: input, title: info.title)
            context.logger.log("Resolved \(info.videoID) via \(info.extractor): \(info.formats.count) formats", level: .info, tag: "YTDLPPlugin")
        } catch let error as ExtractorError {
            errorKey = error.localizationKey
            context.logger.log("Resolve failed: \(error.localizedDescription)", level: .warn, tag: "YTDLPPlugin")
        } catch {
            errorKey = "home.error.resolveFailed"
            context.logger.log("Resolve failed: \(error.localizedDescription)", level: .warn, tag: "YTDLPPlugin")
        }
    }

    func downloadSelected() async {
        guard let video, let format = selectedFormat ?? suggestedSelection?.downloadTargets.first else { return }
        await download(formats: [format], video: video)
    }

    func downloadBest() async {
        guard let video, let selection = suggestedSelection, !selection.downloadTargets.isEmpty else { return }
        await download(formats: selection.downloadTargets, video: video)
    }

    private func download(formats: [MediaFormat], video: VideoInfo) async {
        downloadProgress = 0
        downloadedFileName = nil
        errorKey = nil
        defer { downloadProgress = nil }
        do {
            let downloadsDir = context.storage.dataDirectory.appendingPathComponent("Downloads", isDirectory: true)
            var saved: [String] = []
            for (index, format) in formats.enumerated() {
                let url = try await downloadService.download(format, video: video, to: downloadsDir) { [weak self] fraction in
                    Task { @MainActor in
                        self?.downloadProgress = (Double(index) + fraction) / Double(formats.count)
                    }
                }
                saved.append(url.lastPathComponent)
            }
            downloadedFileName = saved.joined(separator: ", ")
            context.logger.log("Downloaded: \(saved.joined(separator: ", "))", level: .info, tag: "YTDLPPlugin")
        } catch {
            errorKey = "home.error.network"
            context.logger.log("Download failed: \(error.localizedDescription)", level: .error, tag: "YTDLPPlugin")
        }
    }

    // MARK: History (preferences, max 20 entries)

    private func loadHistory() {
        guard let json = context.preferences.string(forKey: Self.historyKey),
              let data = json.data(using: .utf8),
              let entries = try? JSONDecoder().decode([HistoryEntry].self, from: data) else {
            history = []
            return
        }
        history = entries
    }

    private func saveHistory() {
        guard let data = try? JSONEncoder().encode(history),
              let json = String(data: data, encoding: .utf8) else { return }
        context.preferences.set(json, forKey: Self.historyKey)
    }

    private func addToHistory(url: String, title: String) {
        history.removeAll { $0.url == url }
        history.insert(HistoryEntry(url: url, title: title, date: Date()), at: 0)
        history = Array(history.prefix(20))
        saveHistory()
    }

    func clearHistory() {
        history = []
        context.preferences.removeObject(forKey: Self.historyKey)
    }
}

struct YTDLPHomeView: View {
    let context: GnoixModuleContext
    @StateObject private var viewModel: YTDLPViewModel
    @StateObject private var language = LanguageRefresh()

    init(context: GnoixModuleContext) {
        self.context = context
        _viewModel = StateObject(wrappedValue: YTDLPViewModel(context: context))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField(L.string("home.urlPlaceholder"), text: $viewModel.urlText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        Button(L.string("home.paste")) { viewModel.pasteFromClipboard() }
                    }
                    Button {
                        Task { await viewModel.resolve() }
                    } label: {
                        if viewModel.isResolving {
                            ProgressView(L.string("home.resolving"))
                        } else {
                            Text(L.string("home.resolve"))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .disabled(viewModel.isResolving || viewModel.urlText.isEmpty)
                    Text(L.string("home.hint"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let errorKey = viewModel.errorKey {
                    Section {
                        Label(L.string(errorKey), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }

                if let video = viewModel.video {
                    Section(L.string("home.formats")) {
                        videoCard(video)
                        if video.cipheredFormatCount > 0 {
                            Label(L.string("home.cipheredNote"), systemImage: "lock")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(video.formats) { format in
                            formatRow(format, selected: viewModel.selectedFormatID == format.formatID)
                                .contentShape(Rectangle())
                                .onTapGesture { viewModel.selectedFormatID = format.formatID }
                        }
                    }

                    Section {
                        Button(L.string("home.downloadBest")) {
                            Task { await viewModel.downloadBest() }
                        }
                        Button(L.string("home.downloadSelected")) {
                            Task { await viewModel.downloadSelected() }
                        }
                        .disabled(viewModel.selectedFormat == nil)
                        Button(L.string("home.play")) { viewModel.showPlayer = true }
                    }

                    if let progress = viewModel.downloadProgress {
                        Section {
                            ProgressView(value: progress) {
                                Text(L.string("home.downloading"))
                            }
                        }
                    }
                    if let fileName = viewModel.downloadedFileName {
                        Section {
                            Label("\(L.string("home.downloaded")): \(fileName)", systemImage: "checkmark.circle")
                        }
                    }
                }

                if !viewModel.history.isEmpty {
                    Section(L.string("home.history")) {
                        ForEach(viewModel.history) { entry in
                            Button(entry.title) {
                                viewModel.urlText = entry.url
                                Task { await viewModel.resolve() }
                            }
                            .lineLimit(1)
                        }
                        Button(L.string("home.clearHistory"), role: .destructive) {
                            viewModel.clearHistory()
                        }
                    }
                } else {
                    Section(L.string("home.history")) {
                        Text(L.string("home.emptyHistory"))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(L.string("plugin.title"))
            .sheet(isPresented: $viewModel.showPlayer) {
                if let url = viewModel.video?.webpageURLString {
                    GnoixPlayerSurfaceRegistry.makeWebPlayer(url: url)
                }
            }
        }
        // Re-render when the host language changes (see Localization.swift).
        .id(language.tick)
    }

    private func videoCard(_ video: VideoInfo) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let thumbnail = video.thumbnailURL {
                AsyncImage(url: thumbnail) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    Color.secondary.opacity(0.2).frame(height: 120)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            Text(video.title).font(.headline)
            HStack(spacing: 12) {
                if let uploader = video.uploader {
                    Label(uploader, systemImage: "person")
                }
                if let duration = video.duration {
                    Label(formatDuration(duration), systemImage: "clock")
                }
                Label(video.extractor, systemImage: "globe")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func formatRow(_ format: MediaFormat, selected: Bool) -> some View {
        HStack {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(context.theme.accentColor)
            VStack(alignment: .leading) {
                Text(formatLabel(format)).font(.subheadline)
                Text(formatDetail(format))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let size = format.filesize {
                Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text(L.string("home.sizeUnknown"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func formatLabel(_ format: MediaFormat) -> String {
        if format.isAudioOnly { return "\(format.resolution) · \(L.string("home.audioOnly"))" }
        if format.isVideoOnly { return "\(format.resolution) · \(L.string("home.videoOnly"))" }
        return "\(format.resolution) · \(L.string("home.combined"))"
    }

    private func formatDetail(_ format: MediaFormat) -> String {
        var parts: [String] = ["\(format.ext.uppercased())", "ID \(format.formatID)"]
        if let tbr = format.tbr { parts.append("\(Int(tbr)) kbps") }
        if let fps = format.fps { parts.append("\(Int(fps)) fps") }
        return parts.joined(separator: " · ")
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
