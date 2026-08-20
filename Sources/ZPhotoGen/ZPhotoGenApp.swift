import SwiftUI

@main
struct ZPhotoGenApp: App {
    @StateObject private var model = GenerationModel()

    var body: some Scene {
        Window("ZPhotoGen", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 940, minHeight: 640)
                .task { model.restoreSavedFolder() }
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Choose Model Folder…") { model.chooseFolder() }
                    .keyboardShortcut("o")
                Button("Save Image…") { model.saveImage() }
                    .keyboardShortcut("s")
                    .disabled(model.image == nil)
            }
        }
    }
}
