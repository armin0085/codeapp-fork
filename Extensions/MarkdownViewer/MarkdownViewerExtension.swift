//
//  MarkdownViewerExtension.swift
//  Code
//
//  Created by Ken Chung on 23/11/2022.
//

import MarkdownView
import SwiftUI

// TODO: Localization

private struct MarkdownPreview: UIViewRepresentable {

    weak var view: MarkdownView?

    func updateUIView(_ uiView: MarkdownView, context: Context) {
        uiView.changeBackgroundColor(color: UIColor(id: "editor.background"))
    }

    func makeUIView(context: Context) -> MarkdownView {
        return view ?? MarkdownView()
    }
}

class MarkdownEditorInstance: EditorInstanceWithURL {

    let mdView = MarkdownView()

    func load(content: String) {
        mdView.load(markdown: content, backgroundColor: UIColor(id: "editor.background"))
    }

    init(url: URL, content: String, title: String) {
        super.init(view: AnyView(MarkdownPreview(view: mdView).id(UUID())), title: title, url: url)
        load(content: content)
    }
}

class MarkdownViewerExtension: CodeAppExtension {

    override func onInitialize(app: MainApp, contribution: CodeAppExtension.Contribution) {
        let item = ToolbarItem(
            extenionID: "MARKDOWN",
            icon: "newspaper",
            onClick: {
                guard let content = app.activeTextEditor?.content,
                    let url = app.activeTextEditor?.url
                else {
                    return
                }
                let instance = MarkdownEditorInstance(
                    url: url,
                    content: content, title: "Preview: " + url.lastPathComponent)
                instance.fileWatch?.folderDidChange = { _ in
                    Task {
                        let contentData = try await app.workSpaceStorage.contents(at: url)
                        if let content = String(data: contentData, encoding: .utf8) {
                            await MainActor.run {
                                instance.load(content: content)
                            }
                        }
                    }
                }
                instance.fileWatch?.startMonitoring()

                DispatchQueue.main.async {
                    app.appendAndFocusNewEditor(editor: instance, alwaysInNewTab: true)
                }
            },
            shouldDisplay: { app in
                ["md", "markdown"].contains(app.activeTextEditor?.languageIdentifier.lowercased())
            }
        )
        contribution.toolBar.registerItem(item: item)

        let printItem = ToolbarItem(
            extenionID: "MARKDOWN",
            icon: "printer",
            onClick: {
                guard let instance = app.activeEditor as? MarkdownEditorInstance else {
                    return
                }
                codeAppPresentPrint(
                    formatter: instance.mdView.viewPrintFormatter(),
                    jobName: instance.title)
            },
            shouldDisplay: { app in
                app.activeEditor is MarkdownEditorInstance
            }
        )
        contribution.toolBar.registerItem(item: printItem)
    }

}

// MARK: - A4 print helper (shared with SimpleWebPreview)

func codeAppPresentPrint(formatter: UIPrintFormatter, jobName: String) {
    let printInfo = UIPrintInfo(dictionary: nil)
    printInfo.jobName = jobName
    printInfo.outputType = .general
    printInfo.orientation = .portrait
    // Note: UIPrintInfo has no paperSize property on iOS; the print dialog
    // defaults (usually A4 in this locale) apply.

    let controller = UIPrintInteractionController.shared
    controller.printInfo = printInfo
    controller.printFormatter = formatter

    // UIPrintInteractionController requires an anchor view on iPad.
    var anchorView: UIView?
    for scene in UIApplication.shared.connectedScenes {
        guard let windowScene = scene as? UIWindowScene else { continue }
        if let keyWindow = windowScene.windows.first(where: { $0.isKeyWindow }) {
            anchorView = keyWindow.rootViewController?.view
            break
        }
    }
    guard let anchorView = anchorView else { return }
    controller.present(from: anchorView.bounds, in: anchorView, animated: true) { _, _, _ in }
}

// MARK: - RTL Kit (Persian)

/// Cursor/selection helpers for Persian text. The editor protocol has no
/// replace-all operation, so actions work on the current selection; with
/// no selection the guillemet actions insert the pair and leave the caret
/// between them. Selection replacement uses pasteText, which replaces the
/// selection in both editor implementations (insertTextAtCurrentCursor
/// passes raw text to atob() in the Monaco implementation).
class RTLKitExtension: CodeAppExtension {

    override func onInitialize(app: MainApp, contribution: CodeAppExtension.Contribution) {
        func item(icon: String, action: @escaping () async -> Void) -> ToolbarItem {
            ToolbarItem(
                extenionID: "RTL_KIT",
                icon: icon,
                onClick: {
                    Task {
                        await action()
                    }
                },
                shouldDisplay: { currentApp in
                    currentApp.activeEditor is TextEditorInstance
                }
            )
        }

        contribution.toolBar.registerItem(
            item: item(icon: "keyboard") {
                // ZWNJ (U+200C). pasteText replaces the selection, so only
                // insert when nothing is selected.
                let selected = await app.monacoInstance.getSelectedValue()
                guard selected.isEmpty else { return }
                await app.monacoInstance.pasteText(text: "\u{200C}")
            })

        contribution.toolBar.registerItem(
            item: item(icon: "quote.bubble") {
                let selected = await app.monacoInstance.getSelectedValue()
                if selected.isEmpty {
                    await app.monacoInstance.pasteText(text: "«»")
                    await app.monacoInstance.moveCursor(direction: .left)
                } else {
                    await app.monacoInstance.pasteText(text: "«\(selected)»")
                }
            })

        contribution.toolBar.registerItem(
            item: item(icon: "arrow.left.arrow.right") {
                let selected = await app.monacoInstance.getSelectedValue()
                if selected.isEmpty {
                    await app.monacoInstance.pasteText(text: "«»")
                    await app.monacoInstance.moveCursor(direction: .left)
                } else {
                    let fixed = selected.replacingOccurrences(of: "»«", with: "«»")
                    await app.monacoInstance.pasteText(text: fixed)
                }
            })

        contribution.toolBar.registerItem(
            item: item(icon: "textformat.123") {
                let selected = await app.monacoInstance.getSelectedValue()
                guard !selected.isEmpty else { return }
                await app.monacoInstance.pasteText(text: Self.convertNumerals(selected))
            })
    }

    private static let persianDigits = "۰۱۲۳۴۵۶۷۸۹"

    /// Converts Latin digits to Persian digits, or Persian digits back to
    /// Latin when the text already contains Persian digits.
    private static func convertNumerals(_ text: String) -> String {
        let persian = Array(persianDigits)
        let hasPersian = text.contains { persian.contains($0) }
        return String(
            text.map { character -> Character in
                if hasPersian {
                    if let index = persian.firstIndex(of: character) {
                        return Character(String(index))
                    }
                    return character
                }
                if character.isNumber, let value = character.wholeNumberValue, value < 10 {
                    return persian[value]
                }
                return character
            })
    }
}
