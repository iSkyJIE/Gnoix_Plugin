import Foundation
import GnoixPluginKit

// MARK: - Plugin entry point
//
// The host finds this class with `NSClassFromString(manifest.entryClass)`
// and calls `register()`. The class name must match `manifest.json`
// `entryClass` ("YTDLPPluginEntry") exactly, and the registered module id
// must match `manifest.json` `id` ("com.gnoix.plugin.ytdlp") — the loader
// verifies the module appears in `ModuleRegistry.shared.sortedModules`
// under that id, otherwise the load is reported as failed.

/// @objc name is the contract: it is what `manifest.json` points at.
@objc(YTDLPPluginEntry)
@MainActor
public final class YTDLPPluginEntry: NSObject, GnoixPluginEntryPoint {

    public static func register() {
        ModuleRegistry.shared.register(RegisteredModule(
            descriptor: YTDLPModule.descriptor,
            capabilities: YTDLPModule.capabilities,
            makeModule: { YTDLPModule() }
        ))
    }
}
