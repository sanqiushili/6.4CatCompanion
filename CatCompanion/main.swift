import AppKit

@MainActor
private func runApp() {
    let app = NSApplication.shared
    let delegate = AppDelegate()

    FileHandle.standardError.write(Data("CatCompanion: main.swift entered\n".utf8))
    app.setActivationPolicy(.regular)
    app.delegate = delegate
    app.run()
}

MainActor.assumeIsolated {
    runApp()
}
