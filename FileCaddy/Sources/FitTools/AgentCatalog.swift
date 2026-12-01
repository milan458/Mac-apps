import FitCore
import Foundation

/// Every tool as AI apps see it, from the same registry and forms the app uses: a new tool in
/// `ToolRegistry` with a form in `ToolForms` shows up in the app, the CLI and MCP at once.
public enum AgentCatalog {
    public static let tools: [AgentTool] = {
        let base = ToolRegistry.all.map { AgentTool($0, fields: ToolForms.fields(for: $0.id)) }
        let aliases = ToolRegistry.shortcuts.compactMap { s -> AgentTool? in
            guard let tool = ToolRegistry.all.first(where: { $0.id == s.toolID }) else { return nil }
            return AgentTool(name: s.id, title: s.name,
                             summary: "\(s.name): \(tool.descriptor.name) with the “\(s.presetName)” preset.",
                             tool: tool, fields: ToolForms.fields(for: tool.id), preset: s.presetName)
        }
        return base + aliases
    }()

    public static func tool(named name: String) -> AgentTool? {
        tools.first { $0.name == name.lowercased() }
    }

    /// The home folder for config files: `$HOME` when set (as git and other CLIs do, so tests and
    /// sandboxes can point it elsewhere), else the account's home.
    public static var home: URL {
        if let h = ProcessInfo.processInfo.environment["HOME"], !h.isEmpty { return URL(fileURLWithPath: h, isDirectory: true) }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// The licence as the CLI and MCP server see it. Debug builds (`swift run`) are unlocked for development.
    public static func licenseState() -> LicenseState {
        #if DEBUG
        return .licensed(maskedKey: "debug build")
        #else
        return LicenseReader.state()
        #endif
    }

    /// Where the `filecaddy` command lives, for AI app configs: inside FileCaddy.app when this is
    /// the app or its bundled helper, else this executable (development builds).
    public static func commandPath(bundle: Bundle = .main) -> String {
        if bundle.bundleURL.pathExtension == "app" {
            return bundle.bundleURL.appendingPathComponent("Contents/Helpers/filecaddy").path
        }
        let exe = (bundle.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
        return exe.path
    }

    /// FileCaddy's version: from the enclosing app when run as its bundled helper.
    public static func version() -> String {
        let exe = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
        var url = exe
        while url.pathComponents.count > 1 {
            url.deleteLastPathComponent()
            if url.pathExtension == "app", let v = Bundle(url: url)?.infoDictionary?["CFBundleShortVersionString"] as? String {
                return v
            }
        }
        return (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "dev"
    }
}
