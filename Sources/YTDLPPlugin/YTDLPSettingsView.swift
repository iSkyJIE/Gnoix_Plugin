import SwiftUI
import YTDLPCore
import GnoixPluginKit

// MARK: - Settings view
//
// Format preference mirrors yt-dlp `-f` presets; the quality cap mirrors
// yt-dlp's `format_sort` height limit. Storage actions use only the injected
// `context.storage` — the module never touches the file system directly
// outside its own data/cache directories.

struct YTDLPSettingsView: View {
    let context: GnoixModuleContext
    @StateObject private var language = LanguageRefresh()

    @State private var formatPreference: FormatPreference = .bestVideoPlusBestAudio
    @State private var maxHeight: Int = 0 // 0 = unlimited
    @State private var cacheUsage: Int64 = 0
    @State private var cacheMessage: String?

    private static let formatPreferenceKey = "com.gnoix.plugin.ytdlp.formatPreference"
    private static let maxHeightKey = "com.gnoix.plugin.ytdlp.maxHeight"

    private let heightOptions = [0, 480, 720, 1080, 2160]

    var body: some View {
        List {
            Section(L.string("settings.format")) {
                Picker(L.string("settings.format"), selection: $formatPreference) {
                    Text(L.string("settings.format.best")).tag(FormatPreference.best)
                    Text(L.string("settings.format.bestVideoAudio")).tag(FormatPreference.bestVideoPlusBestAudio)
                    Text(L.string("settings.format.audioOnly")).tag(FormatPreference.audioOnly)
                }
                .onChange(of: formatPreference) { newValue in
                    context.preferences.set(newValue.rawValue, forKey: Self.formatPreferenceKey)
                }

                Picker(L.string("settings.maxHeight"), selection: $maxHeight) {
                    ForEach(heightOptions, id: \.self) { height in
                        Text(height == 0 ? L.string("settings.maxHeight.unlimited") : "\(height)p").tag(height)
                    }
                }
                .onChange(of: maxHeight) { newValue in
                    context.preferences.set(newValue, forKey: Self.maxHeightKey)
                }
            }

            Section(L.string("settings.storage")) {
                HStack {
                    Text(L.string("settings.cacheUsage"))
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: cacheUsage, countStyle: .file))
                        .foregroundStyle(.secondary)
                }
                Button(L.string("settings.clearCache"), role: .destructive) {
                    do {
                        try context.storage.clearCache()
                        cacheUsage = context.storage.currentUsageBytes()
                        cacheMessage = L.string("settings.cacheCleared")
                    } catch {
                        cacheMessage = error.localizedDescription
                    }
                }
                if let cacheMessage {
                    Text(cacheMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section(L.string("settings.about")) {
                HStack {
                    Text(L.string("settings.version"))
                    Spacer()
                    Text(YTDLPModule.descriptor.version)
                        .foregroundStyle(.secondary)
                }
                Text(L.string("settings.aboutText"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(L.string("settings.title"))
        .onAppear {
            if let raw = context.preferences.string(forKey: Self.formatPreferenceKey),
               let saved = FormatPreference(rawValue: raw) {
                formatPreference = saved
            }
            maxHeight = context.preferences.integer(forKey: Self.maxHeightKey)
            cacheUsage = context.storage.currentUsageBytes()
        }
        // Re-render when the host language changes (see Localization.swift).
        .id(language.tick)
    }
}
