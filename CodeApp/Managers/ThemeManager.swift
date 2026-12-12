//
//  ThemeManager.swift
//  Code
//
//  Created by Ken Chung on 6/12/2022.
//

import SwiftUI

class ThemeManager: ObservableObject {

    @AppStorage("editorLightTheme") var selectedLightTheme: String = "Light+"
    @AppStorage("editorDarkTheme") var selectedTheme: String = "Dark+"
    @AppStorage("preferredColorScheme") var preferredColorScheme: Int = 0

    var colorSchemePreference: ColorScheme? {
        preferredColorScheme == 1 ? .dark : preferredColorScheme == 2 ? .light : nil
    }

    @Published var themes: [Theme] = []
    @Published var currentTheme: Theme? = nil

    static var lightTheme: Theme? = nil
    static var darkTheme: Theme? = nil

    init() {
        loadBuiltInThemes()
    }

    func setTheme(theme: Theme) {
        if theme.isDark {
            ThemeManager.darkTheme = theme
            selectedTheme = theme.name
        } else {
            ThemeManager.lightTheme = theme
            selectedLightTheme = theme.name
        }
        currentTheme = theme

        let notification = Notification(
            name: Notification.Name("theme.updated")
        )
        NotificationCenter.default.post(notification)
    }

    static var userThemesDirectory: URL {
        let documents =
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return documents.appendingPathComponent("Themes", isDirectory: true)
    }

    func reloadThemes() {
        loadBuiltInThemes()
    }

    /// Copies a picked theme JSON into Documents/Themes, reloads and selects it.
    /// Invalid files are rejected (false) without touching existing themes.
    @discardableResult
    func importTheme(from sourceURL: URL) -> Bool {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        guard let data = try? Data(contentsOf: sourceURL),
            let json =
                try? JSONSerialization.jsonObject(with: data, options: .allowFragments)
                as? [String: Any],
            let name = json["name"] as? String,
            let type = json["type"] as? String,
            let colors = json["colors"] as? [String: String]
        else { return false }
        _ = colors

        let directory = ThemeManager.userThemesDirectory
        try? FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        var fileName = sourceURL.lastPathComponent
        if fileName.isEmpty { fileName = "ImportedTheme.json" }
        if sourceURL.pathExtension.lowercased() != "json" {
            fileName += ".json"
        }
        let destination = directory.appendingPathComponent(fileName)
        guard (try? data.write(to: destination, options: .atomic)) != nil else {
            return false
        }

        reloadThemes()
        if let imported = themes.first(where: {
            $0.name == name && $0.isDark == (type == "dark")
        }) {
            setTheme(theme: imported)
        }
        return true
    }

    private func loadBuiltInThemes() {
        themes.removeAll()

        var themesPaths: [URL] = []
        if let builtInPaths = try? FileManager.default.contentsOfDirectory(
            at: Resources.themes, includingPropertiesForKeys: nil)
        {
            themesPaths.append(contentsOf: builtInPaths)
        }
        if let userPaths = try? FileManager.default.contentsOfDirectory(
            at: ThemeManager.userThemesDirectory, includingPropertiesForKeys: nil)
        {
            themesPaths.append(
                contentsOf: userPaths.filter { $0.pathExtension.lowercased() == "json" })
        }

        for path in themesPaths {
            if let data = try? Data(contentsOf: path),
                let jsonArray = try? JSONSerialization.jsonObject(
                    with: data, options: .allowFragments) as? [String: Any],
                let name = jsonArray["name"] as? String,
                let type = jsonArray["type"] as? String,
                let colorArray = jsonArray["colors"] as? [String: String]
            {
                let previewColors = [
                    "editor.background", "activityBar.background", "statusBar.background",
                    "sideBar.background",
                ]
                let preview = previewColors.map { Color.init(hexString: colorArray[$0] ?? $0) }
                let result = (preview[0], preview[1], preview[2], preview[3])
                let theme = Theme(name: name, url: path, isDark: type == "dark", preview: result)

                // A user theme with the same name overrides the built-in one.
                if let existingIndex = themes.firstIndex(where: { $0.name == name }) {
                    themes.remove(at: existingIndex)
                }
                themes.append(theme)

                if selectedTheme == name && type == "dark" {
                    ThemeManager.darkTheme = theme
                    currentTheme = theme
                }
                if selectedLightTheme == name && type != "dark" {
                    ThemeManager.lightTheme = theme
                    currentTheme = theme
                }
            } else {
                print("READ ERROR: \(path)")
            }
        }
    }
}
