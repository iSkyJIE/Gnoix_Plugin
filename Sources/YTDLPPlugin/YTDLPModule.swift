import SwiftUI
import GnoixPluginKit

// MARK: - YT-DLP module
//
// Implements the host `GnoixModule` contract and nothing else. All services
// come from the injected `GnoixModuleContext` (preferences, theme, storage,
// network, logger); this module uses no host singletons directly and does
// not import any other module.

@MainActor
public final class YTDLPModule: GnoixModule {

    public static let descriptor = GnoixModuleDescriptor(
        id: "com.gnoix.plugin.ytdlp",
        title: "YT-DLP",
        iconSystemName: "arrow.down.circle",
        order: 10,
        version: "0.1.0"
    )

    /// Video downloads need a large local cache.
    public static let capabilities: Set<GnoixCapability> = [.largeCache]

    /// Last context handed to a view, kept only for lifecycle logging.
    private var lastContext: GnoixModuleContext?

    public init() {}

    public func makeRootView(context: GnoixModuleContext) -> AnyView {
        lastContext = context
        return AnyView(YTDLPHomeView(context: context))
    }

    public func makeSettingsView(context: GnoixModuleContext) -> AnyView? {
        AnyView(YTDLPSettingsView(context: context))
    }

    public func moduleDidActivate() {
        lastContext?.logger.log("YT-DLP module activated", level: .info, tag: "YTDLPPlugin")
    }

    public func moduleDidDeactivate() {
        lastContext?.logger.log("YT-DLP module deactivated", level: .info, tag: "YTDLPPlugin")
    }

    public func moduleWillUnload() {
        lastContext?.logger.log("YT-DLP module unloading", level: .info, tag: "YTDLPPlugin")
        lastContext = nil
    }
}
