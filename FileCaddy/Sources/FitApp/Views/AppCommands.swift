import FitCore
import FitTools
import SwiftUI

/// Menu bar: File › Open… (⌘O), a Tools menu with ⌘1–⌘9 for the top tools and Snip Screen,
/// Go › Home, Tools, Files (⇧⌘H, ⇧⌘T, ⇧⌘F).
public struct AppCommands: Commands {
    let model: AppModel

    /// The nine tools that get ⌘1…⌘9, in order.
    public static let topTools = ["compress-video", "compress-pdf", "compress-images", "convert-images", "merge-pdfs",
                                  "trim", "convert-video", "extract-text", "resize-images"]

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open…") {
                let urls = OpenPanel.chooseFiles()
                if !urls.isEmpty { model.receive(urls) }
            }
            .keyboardShortcut("o", modifiers: .command)
        }

        CommandGroup(after: .textEditing) {
            Button("Find a Tool") { model.searchRequests += 1 }
                .keyboardShortcut("f", modifiers: .command)
        }

        CommandMenu("Tools") {
            ForEach(Array(Self.topTools.enumerated()), id: \.element) { index, id in
                Button(ToolNames.name(for: id)) { model.open(id) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
            Divider()
            ForEach(SnipMode.allCases, id: \.self) { mode in
                Button(mode.title) { model.snips.capture(mode) }
            }
            Menu("Snip After a Delay") {
                ForEach(SnipCenter.delays, id: \.self) { seconds in
                    Button("\(seconds) Seconds") { model.snips.capture(.region, delay: seconds) }
                }
            }
            Button(model.recorder.isRecording ? "Stop Recording" : "Record Screen…") { model.recorder.start() }
            Divider()
            Button("Open Large CSV…") { model.largeCSV.open() }
            Divider()
            ForEach(ToolCategory.allCases, id: \.self) { category in
                let tools = ToolRegistry.tools(in: category)
                if !tools.isEmpty {
                    Menu(category.title) {
                        ForEach(tools) { tool in
                            Button(tool.descriptor.name) { model.open(tool.id) }
                        }
                        if category == .images {
                            ForEach(ToolRegistry.shortcuts) { shortcut in
                                Button(shortcut.name) { model.open(shortcut.id) }
                            }
                        }
                    }
                }
            }
        }

        CommandMenu("Go") {
            Button("Home") { model.route = .home }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Button("Tools") { model.route = .tools }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Button("Files") { model.route = .files }
                .keyboardShortcut("f", modifiers: [.command, .shift])
        }
    }
}
