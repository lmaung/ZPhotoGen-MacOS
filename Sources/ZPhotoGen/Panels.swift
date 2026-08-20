import AppKit
import SwiftUI

extension GenerationModel {
    /// Asks for a model folder. NSOpenPanel is also what grants access to it,
    /// so the bookmark is taken from whatever the user picks here.
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Select the folder containing your Z-Image-Turbo models."
        panel.directoryURL = folderURL

        guard panel.runModal() == .OK, let url = panel.url else { return }
        select(folder: url)
    }

    func saveImage() {
        guard let data = pngData() else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "zphotogen-\(lastSeed ?? 0).png"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? data.write(to: url)
    }
}
