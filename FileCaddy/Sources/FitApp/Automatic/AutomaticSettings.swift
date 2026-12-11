import AppKit
import FitCore
import FitTools
import SwiftUI

/// Settings › Automatic: Watched Folders and Optimise Copied Images.
struct AutomaticSettings: View {
    @Environment(AppModel.self) private var model
    @State private var toolID = "compress-images"
    /// "" means the tool's last-used settings.
    @State private var presetName = ""
    @State private var problem: String?

    private static let maxSides = [0, 3840, 2560, 1920, 1280]

    var body: some View {
        @Bindable var prefs = model.preferences
        Form {
            Section("Watched folders") {
                if prefs.watchedFolders.isEmpty {
                    Text("No folders yet. Add one below, and files you drop straight into it are run through the tool you choose.")
                        .font(.caption)
                        .foregroundStyle(.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(prefs.watchedFolders) { folder in
                    WatchedFolderRow(folder: folder)
                }
                HStack {
                    Picker("Run", selection: $toolID) {
                        ForEach(WatchCenter.tools, id: \.id) { Text($0.descriptor.name).tag($0.id) }
                    }
                    Picker("With", selection: $presetName) {
                        Text("My last settings").tag("")
                        ForEach(ToolRegistry.tool(id: toolID)?.presetNames ?? [], id: \.self) { Text($0).tag($0) }
                    }
                    .frame(maxWidth: 220)
                }
                .onChange(of: toolID) { presetName = "" }
                HStack {
                    Button("Add Folder…", action: addFolder)
                    if let problem {
                        Text(problem).font(.caption).foregroundStyle(.red)
                    }
                }
                Text("Files are run once they've finished copying or downloading. Results go to a “FileCaddy” folder inside the watched folder; files already there when you add it are left alone. FileCaddy needs to be open, but its window can be closed. Passwords aren't saved, so they aren't used here.")
                    .font(.caption)
                    .foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Copied images") {
                Toggle("Shrink images I copy", isOn: $prefs.optimiseCopiedImages)
                Picker("Strength", selection: $prefs.copiedImageStrength) {
                    Text("Light").tag("light")
                    Text("Balanced").tag("balanced")
                    Text("Strong").tag("strong")
                }
                .pickerStyle(.segmented)
                .disabled(!prefs.optimiseCopiedImages)
                Picker("Largest side", selection: $prefs.copiedImageMaxSide) {
                    ForEach(Self.maxSides, id: \.self) { side in
                        Text(side == 0 ? "Keep the size" : "\(side) px").tag(side)
                    }
                }
                .disabled(!prefs.optimiseCopiedImages)
                if let last = model.clipboard.lastResult {
                    Text("Last copied image: \(last).").font(.caption).foregroundStyle(.quiet)
                }
                Text("When you copy a picture (a screenshot with ⌃⇧⌘4, or Copy Image in a browser), FileCaddy swaps it for a smaller copy made by Compress Images. Screenshots stay PNG, so Largest side makes the biggest difference. Copied files, GIFs and anything a password manager copies are left alone. It all happens on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .settingsForm()
    }

    private func addFolder() {
        problem = nil
        guard let url = OpenPanel.chooseFolder(message: "Choose a folder to watch") else { return }
        problem = model.watches.add(folder: url, toolID: toolID, presetName: presetName.isEmpty ? nil : presetName)
    }
}

/// One watched folder: on/off, where it is, what it runs, and what it last did.
private struct WatchedFolderRow: View {
    @Environment(AppModel.self) private var model
    let folder: WatchedFolder

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: Binding(get: { folder.enabled }, set: { model.watches.setEnabled(folder.id, $0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.url.lastPathComponent).fontWeight(.semibold)
                Text(model.watches.label(for: folder)).font(.caption)
                Text(folder.path).font(.caption).foregroundStyle(.quiet).lineLimit(1).truncationMode(.middle)
                if let status = model.watches.status[folder.id] {
                    Text(status).font(.caption).foregroundStyle(.quiet)
                }
            }
            Spacer()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([folder.url])
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .help("Show in Finder")
            Button(role: .destructive) {
                model.watches.remove(folder.id)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Stop watching this folder")
        }
        .padding(.vertical, 2)
    }
}
