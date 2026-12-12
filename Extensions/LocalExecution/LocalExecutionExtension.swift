//
//  LocalExecutionExtension.swift
//  Code
//
//  Created by Ken Chung on 19/11/2022.
//

import Foundation

private let EXTENSION_ID = "LOCAL_EXECUTION"

private let LOCAL_EXECUTION_COMMANDS = [
    "py": ["python3 -u {url}"],
    "js": ["node {url}"],
    "c": ["clang {url}", "wasm a.out"],
    "cpp": ["clang++ {url}", "wasm a.out"],
    "php": ["php {url}"],
    "java": [
        "javac {url}",
        "java -classpath \"{url_parent}\" \"{last_path_component_without_extension}\"",
    ],
]

class LocalExecutionExtension: CodeAppExtension {
    override func onInitialize(app: MainApp, contribution: CodeAppExtension.Contribution) {
        let toolbarItem = ToolbarItem(
            extenionID: EXTENSION_ID,
            icon: "play",
            onClick: {
                Task {
                    await self.runCodeLocally(app: app)
                }
            },
            shortCut: .init("r", modifiers: [.command]),
            panelToFocusOnTap: "TERMINAL",
            shouldDisplay: { app in
                guard let activeTextEditor = app.activeTextEditor else { return false }
                return (activeTextEditor.url.isFileURL || activeTextEditor.url.scheme == "sftp")
                    && LOCAL_EXECUTION_COMMANDS[activeTextEditor.languageIdentifier] != nil
            }
        )
        contribution.toolBar.registerItem(item: toolbarItem)
    }

    private func runCodeLocally(app: MainApp) async {

        guard let activeTerminal = app.terminalManager.activeTerminal else {
            app.notificationManager.showErrorMessage("Cannot run: no active terminal.")
            return
        }

        guard let executor = await activeTerminal.executor else {
            app.notificationManager.showErrorMessage(
                "Cannot run: terminal '\(await activeTerminal.name)' has no executor.")
            return
        }

        guard executor.state == .idle else {
            app.notificationManager.showWarningMessage(
                "Cannot run: terminal '\(await activeTerminal.name)' executor is \(executor.state.displayName) (expected idle)."
            )
            return
        }

        guard let activeTextEditor = app.activeTextEditor else {
            return
        }

        guard let commands = LOCAL_EXECUTION_COMMANDS[activeTextEditor.languageIdentifier] else {
            return
        }

        await app.saveCurrentFile()

        if activeTextEditor.url.scheme == "sftp" {
            runCodeOnServer(
                app: app, activeTerminal: activeTerminal, commands: commands,
                editorURL: activeTextEditor.url)
            return
        }

        let sanitizedUrl = activeTextEditor.url.path.replacingOccurrences(of: " ", with: #"\ "#)
        let urlParent = activeTextEditor.url.deletingLastPathComponent().path
        let lastPathComponentWithoutExtension = activeTextEditor.url.deletingPathExtension()
            .lastPathComponent
            .replacingOccurrences(of: " ", with: #"\ "#)
        let parsedCommands = commands.map {
            $0
                .replacingOccurrences(of: "{url}", with: sanitizedUrl)
                .replacingOccurrences(of: "{url_parent}", with: urlParent)
                .replacingOccurrences(
                    of: "{last_path_component_without_extension}",
                    with: lastPathComponentWithoutExtension)
        }

        if app.terminalOptions.value.shouldShowCompilerPath {
            activeTerminal.executeScript(
                "localEcho.println(`\(parsedCommands.joined(separator: " && "))`);readLine('');")
        } else {
            let commandName =
                parsedCommands.first?.components(separatedBy: " ").first
                ?? activeTextEditor.languageIdentifier
            activeTerminal.executeScript("localEcho.println(`\(commandName)`);readLine('');")
        }
        executor.evaluateCommands(parsedCommands)
    }

    /// Run-on-server: reuse the file-extension command templates, but type
    /// them into the active remote terminal (PTY) instead of the local
    /// iOS executor. Output streams back into the terminal panel.
    private func runCodeOnServer(
        app: MainApp, activeTerminal: TerminalInstance, commands: [String], editorURL: URL
    ) {
        guard
            let provider = activeTerminal.terminalServiceProvider
                as? SFTPTerminalServiceProvider
        else {
            app.notificationManager.showErrorMessage(
                "Cannot run on server: the active terminal is not connected to a remote host.")
            return
        }

        func singleQuoted(_ value: String) -> String {
            "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        // Templates already wrap these placeholders in double quotes.
        func doubleQuotedContent(_ value: String) -> String {
            value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "$", with: "\\$")
                .replacingOccurrences(of: "`", with: "\\`")
        }

        let parsedCommands = commands.map {
            $0
                .replacingOccurrences(of: "{url}", with: singleQuoted(editorURL.path))
                .replacingOccurrences(
                    of: "{url_parent}",
                    with: doubleQuotedContent(editorURL.deletingLastPathComponent().path))
                .replacingOccurrences(
                    of: "{last_path_component_without_extension}",
                    with: doubleQuotedContent(
                        editorURL.deletingPathExtension().lastPathComponent))
        }

        provider.executeOnServer(
            commands: parsedCommands,
            workingDirectory: editorURL.deletingLastPathComponent().path)
    }
}
