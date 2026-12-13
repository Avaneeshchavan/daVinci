import AppKit
import Foundation
import TerminalView
import UniformTypeIdentifiers

/// Opens the system file panel and imports one theme file. The file is
/// untrusted: it is read off the main thread, parsed defensively, and only a
/// complete palette reaches the library. A rejected file gets one alert with
/// the reason, never a partial save.
enum ThemeImportFailure: Error, Sendable {
    case theme(ThemeFileError)
    case unreadable

    var description: String {
        switch self {
        case .theme(let error): error.description
        case .unreadable: "The file could not be read."
        }
    }
}

@MainActor
enum ThemeImporter {
    static func present(
        store: ThemeStore,
        completion: @escaping @MainActor (TerminalThemeDefinition) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.title = "Import Theme"
        panel.prompt = "Import"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowsOtherFileTypes = true
        var types: [UTType] = [.plainText, .propertyList]
        if let toml = UTType(filenameExtension: "toml") { types.append(toml) }
        if let iterm = UTType(filenameExtension: "itermcolors") { types.append(iterm) }
        panel.allowedContentTypes = types
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            importFile(store: store, at: url, completion: completion)
        }
    }

    private static func importFile(
        store: ThemeStore,
        at url: URL,
        completion: @escaping @MainActor (TerminalThemeDefinition) -> Void
    ) {
        let store = store
        Task {
            let result = await Task.detached { () -> Result<TerminalThemeDefinition, ThemeImportFailure> in
                do {
                    let data = try Data(contentsOf: url)
                    let theme = try ThemeFile.parse(data: data, fileName: url.lastPathComponent)
                    return .success(try store.save(theme))
                } catch let error as ThemeFileError {
                    return .failure(.theme(error))
                } catch {
                    return .failure(.unreadable)
                }
            }.value
            switch result {
            case .success(let theme):
                completion(theme)
            case .failure(let error):
                let alert = NSAlert()
                alert.messageText = "The theme could not be imported."
                alert.informativeText = error.description
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        }
    }
}
