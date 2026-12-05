import FitCore
import SwiftUI

/// Find Large Files: pick the home folder or any folder to look in. Folders are added as they are
/// (not opened into their files), so the tool can walk them itself.
struct LargeFilesFolderField: View {
    let workspace: ToolWorkspace

    var body: some View {
        HStack(spacing: 10) {
            Button {
                workspace.add([FileManager.default.homeDirectoryForCurrentUser])
            } label: {
                Label("Look in My Home Folder", systemImage: "house")
            }
            Button {
                if let url = OpenPanel.chooseFolder(message: "Choose a folder or disk to look in") {
                    workspace.add([url])
                }
            } label: {
                Label("Choose a Folder…", systemImage: "folder")
            }
            Spacer(minLength: 0)
        }
        .controlSize(.large)
        .help("Lists the largest files and folders. Nothing is moved or deleted.")
    }
}
