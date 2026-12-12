//
//  RunestoneImplementation.swift
//  Code
//
//  Created by Ken Chung on 23/03/2024.
//

import GameController
import Runestone
import SwiftUI
import TreeSitterAstroRunestone
import TreeSitterBashRunestone
import TreeSitterCPPRunestone
import TreeSitterCRunestone
import TreeSitterCSSRunestone
import TreeSitterCSharpRunestone
import TreeSitterCommentRunestone
import TreeSitterElixirRunestone
import TreeSitterElmRunestone
import TreeSitterGoRunestone
import TreeSitterHTMLRunestone
import TreeSitterHaskellRunestone
import TreeSitterJSDocRunestone
import TreeSitterJSON5Runestone
import TreeSitterJSONRunestone
import TreeSitterJavaRunestone
import TreeSitterJavaScriptRunestone
import TreeSitterJuliaRunestone
import TreeSitterLaTeXRunestone
import TreeSitterLuaRunestone
import TreeSitterMarkdownInlineRunestone
import TreeSitterMarkdownRunestone
import TreeSitterOCamlRunestone
import TreeSitterPHPRunestone
import TreeSitterPerlRunestone
import TreeSitterPythonRunestone
import TreeSitterRRunestone
import TreeSitterRegexRunestone
import TreeSitterRubyRunestone
import TreeSitterRustRunestone
import TreeSitterSCSSRunestone
import TreeSitterSQLRunestone
import TreeSitterSvelteRunestone
import TreeSitterSwiftRunestone
import TreeSitterTOMLRunestone
import TreeSitterTSXRunestone
import TreeSitterTypeScriptRunestone
import TreeSitterYAMLRunestone

class DynamicTheme: Runestone.Theme {

    var lightTheme: Runestone.Theme
    var darkTheme: Runestone.Theme
    var editorFont: UIFont

    init(light: Runestone.Theme, dark: Runestone.Theme, font: UIFont) {
        self.lightTheme = light
        self.darkTheme = dark
        self.editorFont = font

        self.backgroundColor = UIColor(dynamicProvider: { trait in
            UIColor(id: "editor.background")
        })
        self.textColor = UIColor(dynamicProvider: { trait in
            trait.userInterfaceStyle == .light ? light.textColor : dark.textColor
        })
        self.gutterBackgroundColor = UIColor(dynamicProvider: { trait in
            trait.userInterfaceStyle == .light
                ? light.gutterBackgroundColor : dark.gutterBackgroundColor
        })
        self.gutterHairlineColor = UIColor(dynamicProvider: { trait in
            trait.userInterfaceStyle == .light
                ? light.gutterHairlineColor : dark.gutterHairlineColor
        })
        self.lineNumberColor = UIColor(dynamicProvider: { trait in
            trait.userInterfaceStyle == .light ? light.lineNumberColor : dark.lineNumberColor
        })
        self.lineNumberFont = editorFont
        self.selectedLineBackgroundColor = UIColor(dynamicProvider: { trait in
            trait.userInterfaceStyle == .light
                ? light.selectedLineBackgroundColor : dark.selectedLineBackgroundColor
        })
        self.selectedLinesLineNumberColor = UIColor(dynamicProvider: { trait in
            trait.userInterfaceStyle == .light
                ? light.selectedLinesLineNumberColor : dark.selectedLinesLineNumberColor
        })
        self.selectedLinesGutterBackgroundColor = UIColor(dynamicProvider: { trait in
            trait.userInterfaceStyle == .light
                ? light.selectedLinesGutterBackgroundColor : dark.selectedLinesGutterBackgroundColor
        })
        self.invisibleCharactersColor = UIColor(dynamicProvider: { trait in
            trait.userInterfaceStyle == .light
                ? light.invisibleCharactersColor : dark.invisibleCharactersColor
        })
        self.pageGuideHairlineColor = UIColor(dynamicProvider: { trait in
            trait.userInterfaceStyle == .light
                ? light.pageGuideHairlineColor : dark.pageGuideHairlineColor
        })
        self.pageGuideBackgroundColor = UIColor(dynamicProvider: { trait in
            trait.userInterfaceStyle == .light
                ? light.pageGuideBackgroundColor : dark.pageGuideBackgroundColor
        })
        self.markedTextBackgroundColor = UIColor(dynamicProvider: { trait in
            trait.userInterfaceStyle == .light
                ? light.markedTextBackgroundColor : dark.markedTextBackgroundColor
        })
    }

    var backgroundColor: UIColor

    var font: UIFont {
        editorFont
    }

    var textColor: UIColor

    var gutterBackgroundColor: UIColor

    var gutterHairlineColor: UIColor

    var lineNumberColor: UIColor

    var lineNumberFont: UIFont

    var selectedLineBackgroundColor: UIColor

    var selectedLinesLineNumberColor: UIColor

    var selectedLinesGutterBackgroundColor: UIColor

    var invisibleCharactersColor: UIColor

    var pageGuideHairlineColor: UIColor

    var pageGuideBackgroundColor: UIColor

    var markedTextBackgroundColor: UIColor

    func textColor(for highlightName: String) -> UIColor? {
        return UIColor(dynamicProvider: { trait in
            return
                (trait.userInterfaceStyle == .light
                ? self.lightTheme.textColor(for: highlightName)
                : self.darkTheme.textColor(for: highlightName)) ?? UIColor.white
        })
    }
}

class RunestoneTheme: Runestone.Theme {

    private var vsTheme: Theme
    private var baseTheme = DefaultTheme()
    private var editorFont: UIFont
    var backgroundColor: UIColor? {
        guard let color = UIColor(hex: vsColors["editor.background"] ?? "") else { return nil }
        // Translucent editor over the wallpaper when one is active; the
        // dim slider darkens the image behind it for readability.
        return WallpaperStore.shared.isActive ? color.withAlphaComponent(0.62) : color
    }

    init(vsTheme: Theme) {
        self.vsTheme = vsTheme
        self.editorFont = UIFont()
    }

    private var vsColors: [String: String] {
        vsTheme.dictionary as? [String: String] ?? [:]
    }

    private lazy var vsTokenColors: [String: String] = {
        var result: [String: String] = [:]
        guard let tokenColors = vsTheme.dictionary["tokenColors"] as? [[String: Any]] else {
            return result
        }
        for tokenColor in tokenColors {
            var scopes = tokenColor["scope"] as? [String]
            if let scope = tokenColor["scope"] as? String {
                scopes = [scope]
            }
            guard let scopes,
                let settings = tokenColor["settings"] as? [String: Any],
                let foreground = settings["foreground"] as? String
            else {
                continue
            }
            for scope in scopes {
                result[scope] = foreground
            }
        }
        return result
    }()

    var font: UIFont {
        editorFont
    }

    var textColor: UIColor {
        UIColor(hex: vsColors["editor.foreground"] ?? "") ?? baseTheme.textColor
    }

    var gutterBackgroundColor: UIColor {
        UIColor.clear
    }

    var gutterHairlineColor: UIColor {
        UIColor.clear
    }

    var lineNumberColor: UIColor {
        UIColor(hex: vsColors["editorLineNumber.foreground"] ?? "") ?? baseTheme.lineNumberColor
    }

    var lineNumberFont: UIFont {
        editorFont
    }

    var selectedLineBackgroundColor: UIColor {
        UIColor(hex: vsColors["editor.background"] ?? "") ?? baseTheme.selectedLineBackgroundColor
    }

    var selectedLinesLineNumberColor: UIColor {
        UIColor(hex: vsColors["editorLineNumber.activeForeground"] ?? "")
            ?? baseTheme.selectedLinesLineNumberColor
    }

    var selectedLinesGutterBackgroundColor: UIColor {
        UIColor(hex: vsColors["editor.background"] ?? "")
            ?? baseTheme.selectedLinesGutterBackgroundColor
    }

    var invisibleCharactersColor: UIColor {
        baseTheme.invisibleCharactersColor
    }

    var pageGuideHairlineColor: UIColor {
        UIColor(hex: vsColors["editor.background"] ?? "")
            ?? baseTheme.pageGuideHairlineColor
    }

    var pageGuideBackgroundColor: UIColor {
        UIColor(hex: vsColors["editor.background"] ?? "")
            ?? baseTheme.pageGuideBackgroundColor
    }

    var markedTextBackgroundColor: UIColor {
        UIColor(hex: vsColors["editor.selectionBackground"] ?? "")
            ?? baseTheme.markedTextBackgroundColor
    }

    func textColor(for highlightName: String) -> UIColor? {
        // https://github.com/yonihemi/TM2Runestone/blob/main/Sources/TM2Runestone/Convert.swift
        let mapping = [
            "delimeter": "punctuation.separator",
            "text.strong_emphasis": "markup.bold",
            "text.emphasis": "markup.italic",
            "text.title": "markup.heading",
            "text.link": "markup.underline.link",

            "attribute": "entity.other.attribute-name",
            "constant": "support.constant",
            "constant.builtin": "constant.language",
            "constructor": "",
            "comment": "comment",
            "delimiter": "",
            "escape": "constant.character.escape",
            "field": "",
            "function": "entity.name.function",
            "function.builtin": "entity.name.function",
            "function.method": "entity.name.function",
            "keyword": "keyword",
            "number": "constant.numeric",
            "operator": "keyword.operator",
            "property": "variable",
            "punctuation.bracket": "punctuation",
            "punctuation.delimiter": "punctuation",
            "punctuation.special": "punctuation",
            "string": "string",
            "string.special": "constant.other.symbol",
            "tag": "entity.name.tag",
            "type": "storage.type",
            "type.builtin": "storage.type",
            "variable": "variable",
            "variable.builtin": "variable",

        ]
        guard let tokenName = mapping[highlightName],
            let hex = vsTokenColors[tokenName]
        else {
            return baseTheme.textColor
        }
        return UIColor(hex: hex)
    }

}

struct URLTextState {
    var url: String
    var version: Int
    var state: TextViewState
    var contentOffset: CGPoint
    var selectedTextRange: UITextRange?

    init(url: String, state: TextViewState) {
        self.url = url
        self.version = 0
        self.state = state
        self.contentOffset = .zero
        self.selectedTextRange = nil
    }
}

struct RunestoneViewState: Codable {
    var url: String
    var offsetX: Double
    var offsetY: Double
    var selectionLocation: Int
    var selectionLength: Int
}

class RunestoneImplementation: NSObject {
    private var textView: TextView

    var options: EditorOptions {
        didSet {
            configureTextViewForOptions(options: options)
        }
    }
    var theme: EditorTheme {
        didSet {
            updateEditorTheme()
        }
    }
    private var runeStoneTheme: DynamicTheme

    weak var delegate: EditorImplementationDelegate? {
        didSet {
            delegate?.didFinishInitialising()
        }
    }
    private var states: [String: URLTextState] = [:]
    private var currentURL: String? = nil
    private var isInDiffMode = false
    private var pressedKeyCodes: Set<GCKeyCode> = []

    private var runestoneActions: [MonacoEditorAction] {
        [
            MonacoEditorAction(id: "runestone.goToLine", label: "Go to Line…"),
            MonacoEditorAction(id: "runestone.find", label: "Find…"),
            MonacoEditorAction(id: "runestone.toggleWordWrap", label: "Toggle Word Wrap"),
            MonacoEditorAction(id: "runestone.fontSize.increase", label: "Increase Font Size"),
            MonacoEditorAction(id: "runestone.fontSize.decrease", label: "Decrease Font Size"),
            MonacoEditorAction(id: "runestone.undo", label: "Undo"),
            MonacoEditorAction(id: "runestone.redo", label: "Redo"),
        ]
    }

    @MainActor private func saveCurrentTextViewState() {
        guard let currentURL, var state = states[currentURL] else { return }
        state.contentOffset = textView.contentOffset
        state.selectedTextRange = textView.selectedTextRange
        states[currentURL] = state
    }

    private func topViewController() -> UIViewController? {
        guard let window = textView.window,
            var presenter = window.rootViewController
        else { return nil }
        while let presentedViewController = presenter.presentedViewController {
            presenter = presentedViewController
        }
        return presenter
    }

    private func executeRunestoneAction(id: String) async {
        switch id {
        case "runestone.goToLine":
            await _toggleGoToLineWidget()
        case "runestone.find":
            await openSearchWidget()
        case "runestone.toggleWordWrap":
            // options didSet reconfigures the text view (isLineWrappingEnabled)
            options.wordWrap = options.wordWrap == .off ? .on : .off
        case "runestone.fontSize.increase":
            if options.fontSize < 30 {
                options.fontSize += 1
            }
        case "runestone.fontSize.decrease":
            if options.fontSize > 10 {
                options.fontSize -= 1
            }
        case "runestone.undo":
            await undo()
        case "runestone.redo":
            await redo()
        default:
            break
        }
    }

    @MainActor func setState(state: URLTextState) {
        if currentURL != nil && currentURL != state.url {
            saveCurrentTextViewState()
        }
        isInDiffMode = false
        states[state.url] = state
        currentURL = state.url
        self.textView.setState(state.state)
        self.textView.contentOffset = state.contentOffset
        self.textView.selectedTextRange = state.selectedTextRange
    }

    init(options: EditorOptions, theme: EditorTheme) {
        self.options = options
        self.theme = theme
        self.runeStoneTheme = DynamicTheme(
            light: theme.light != nil ? RunestoneTheme(vsTheme: theme.light!) : DefaultTheme(),
            dark: theme.dark != nil ? RunestoneTheme(vsTheme: theme.dark!) : DefaultTheme(),
            font: UIFont(name: options.fontFamily, size: CGFloat(options.fontSize))
                ?? DefaultTheme().font
        )

        let textView = TextView()
        textView.showLineNumbers = true
        textView.autocapitalizationType = .none
        textView.autocorrectionType = .no
        textView.spellCheckingType = .no
        textView.backgroundColor = runeStoneTheme.backgroundColor
        textView.smartDashesType = .no
        textView.smartQuotesType = .no
        textView.smartInsertDeleteType = .no
        self.textView = textView

        super.init()

        textView.editorDelegate = self
        textView.delegate = self
        configureTextViewForOptions(options: options)
    }

    private func updateEditorTheme() {
        runeStoneTheme.lightTheme =
            theme.light != nil ? RunestoneTheme(vsTheme: theme.light!) : DefaultTheme()
        runeStoneTheme.darkTheme =
            theme.dark != nil ? RunestoneTheme(vsTheme: theme.dark!) : DefaultTheme()
        textView.redisplayVisibleLines()
    }

    func configureTextViewForOptions(options: EditorOptions) {
        runeStoneTheme.editorFont =
            UIFont(name: options.fontFamily, size: CGFloat(options.fontSize)) ?? DefaultTheme().font
        textView.isEditable = !options.readOnly
        textView.showLineNumbers = options.lineNumbersEnabled
        textView.isLineWrappingEnabled = !(options.wordWrap == .off)
        if let currentState = states[currentURL ?? ""] {
            textView.setState(currentState.state)
        }
        if options.toolBarEnabled {
            let toolbar = UIHostingController(
                rootView: EditorKeyboardToolBar(editorImplementation: self))
            toolbar.view.frame = CGRect(
                x: 0, y: 0, width: (textView.bounds.width), height: 40)
            textView.inputAccessoryView = toolbar.view
        } else {
            textView.inputAccessoryView = nil
        }
    }
}

extension RunestoneImplementation: EditorImplementation {
    var view: UIView {
        textView
    }

    func setModel(url: String) async {
        await MainActor.run {
            if let state = states[url] {
                setState(state: state)
            }
        }
    }

    func setModelToEmpty() async {
        await MainActor.run {
            self.isInDiffMode = false
            self.textView.text = ""
        }
    }

    private func detectLangauge(url: String) -> TreeSitterLanguage? {
        if url.hasSuffix(".astro") {
            return .astro
        } else if url.hasSuffix(".bash") {
            return .bash
        } else if url.hasSuffix(".c") || url.hasSuffix(".h") {
            return .c
        } else if url.hasSuffix(".cpp") || url.hasSuffix(".hpp") {
            return .cpp
        } else if url.hasSuffix(".cs") {
            return .cSharp
        } else if url.hasSuffix(".css") {
            return .css
        } else if url.hasSuffix(".ex") {
            return .elixir
        } else if url.hasSuffix(".elm") {
            return .elm
        } else if url.hasSuffix(".go") {
            return .go
        } else if url.hasSuffix(".hs") {
            return .haskell
        } else if url.hasSuffix(".html") {
            return .html
        } else if url.hasSuffix(".java") {
            return .java
        } else if url.hasSuffix(".js") {
            return .javaScript
        } else if url.hasSuffix(".json5") {
            return .json5
        } else if url.hasSuffix(".json") {
            return .json
        } else if url.hasSuffix(".jl") {
            return .julia
        } else if url.hasSuffix(".tex") {
            return .latex
        } else if url.hasSuffix(".lua") {
            return .lua
        } else if url.hasSuffix(".md") {
            return .markdown
        } else if url.hasSuffix(".ml") {
            return .ocaml
        } else if url.hasSuffix(".pl") {
            return .perl
        } else if url.hasSuffix(".php") {
            return .php
        } else if url.hasSuffix(".py") {
            return .python
        } else if url.hasSuffix(".regex") {
            return .regex
        } else if url.hasSuffix(".r") {
            return .r
        } else if url.hasSuffix(".rb") {
            return .ruby
        } else if url.hasSuffix(".rs") {
            return .rust
        } else if url.hasSuffix(".scss") {
            return .scss
        } else if url.hasSuffix(".sql") {
            return .sql
        } else if url.hasSuffix(".svelte") {
            return .svelte
        } else if url.hasSuffix(".swift") {
            return .swift
        } else if url.hasSuffix(".toml") {
            return .toml
        } else if url.hasSuffix(".tsx") {
            return .tsx
        } else if url.hasSuffix(".ts") {
            return .typeScript
        } else if url.hasSuffix(".yaml") {
            return .yaml
        }
        return nil
    }

    func createNewModel(url: String, value: String) async {
        if await Task(operation: { @MainActor in
            if let currentState = states[url] {
                self.setState(state: currentState)
                if value != self.textView.text {
                    self.textView.text = value
                }
                return true
            } else {
                return false
            }
        }).value {
            return
        }
        await Task.detached(priority: .userInitiated) {
            if let language = self.detectLangauge(url: url) {
                let state = URLTextState(
                    url: url,
                    state: TextViewState(
                        text: value,
                        theme: self.runeStoneTheme,
                        language: language
                    ))
                await self.setState(state: state)
            } else {
                let state = URLTextState(
                    url: url,
                    state: TextViewState(
                        text: value,
                        theme: self.runeStoneTheme
                    ))
                await self.setState(state: state)
            }
        }.value
    }

    func renameModel(oldURL: String, updatedURL: String) async {
        guard var state = states[oldURL] else { return }
        states.removeValue(forKey: oldURL)
        state.url = updatedURL
        states[updatedURL] = state
        if currentURL == oldURL {
            currentURL = updatedURL
        }
    }

    func setValueForModel(url: String, value: String) async {
        let currentState = states[currentURL ?? ""]
        guard let originalState = states[url] else { return }
        Task { @MainActor in
            self.setState(state: originalState)
            self.textView.text = value
            if let currentState {
                self.setState(state: currentState)
            }

        }
    }

    func removeAllModels() async {
        states.removeAll()
        isInDiffMode = false
    }

    func getViewState() async -> String {
        return await MainActor.run {
            saveCurrentTextViewState()
            guard let currentURL, let state = states[currentURL] else { return "{}" }
            let selectionRange = textView.selectedRange
            let viewState = RunestoneViewState(
                url: currentURL,
                offsetX: Double(state.contentOffset.x),
                offsetY: Double(state.contentOffset.y),
                selectionLocation: selectionRange.location,
                selectionLength: selectionRange.length)
            guard let data = try? JSONEncoder().encode(viewState),
                let encoded = String(data: data, encoding: .utf8)
            else { return "{}" }
            return encoded
        }
    }

    func setVSTheme(theme: Theme) async {
        await MainActor.run {
            if theme.isDark {
                self.theme.dark = theme
            } else {
                self.theme.light = theme
            }
            updateEditorTheme()
            self.textView.backgroundColor = self.runeStoneTheme.backgroundColor
        }
    }

    func focus() async {
        await textView.becomeFirstResponder()
    }

    func blur() async {
        await textView.resignFirstResponder()
    }

    func searchTermInEditor(term: String) async {
        guard !term.isEmpty else { return }
        await MainActor.run {
            let results = textView.search(
                for: SearchQuery(
                    text: term, matchMethod: .contains, isCaseSensitive: false))
            guard let firstMatch = results.first else { return }
            textView.selectedRange = firstMatch.range
            textView.scrollRangeToVisible(firstMatch.range)
        }
    }

    func scrollToLine(line: Int) async {
        // Callers pass 1-based lines (grep in SearchContainer, Monaco revealLine);
        // Runestone's goToLine takes a 0-based line index.
        await MainActor.run {
            _ = textView.goToLine(max(0, line - 1))
        }
    }

    func openSearchWidget() async {
        await MainActor.run {
            if #available(iOS 16.0, *) {
                textView.isFindInteractionEnabled = true
                _ = textView.becomeFirstResponder()
                textView.findInteraction?.presentFindNavigator(showingReplace: false)
            }
        }
    }

    func undo() async {
        await MainActor.run {
            self.textView.undoManager?.undo()
        }
    }

    func redo() async {
        await MainActor.run {
            self.textView.undoManager?.redo()
        }
    }

    func getSelectedValue() async -> String {
        return await MainActor.run {
            if let range = textView.selectedTextRange {
                return textView.text(in: range) ?? ""
            }
            return ""
        }
    }

    func pasteText(text: String) async {
        await MainActor.run {
            self.textView.insertText(text)
        }
    }

    func insertTextAtCurrentCursor(text: String) async {
        await MainActor.run {
            self.textView.insertText(text)
        }
    }

    func moveCursor(direction: CursorDirection) async {
        await MainActor.run {
            guard
                let textLocation = textView.textLocation(at: textView.selectedRange.location)
            else { return }
            var line = textLocation.lineNumber
            var column = textLocation.column
            switch direction {
            case .left:
                column -= 1
            case .right:
                column += 1
            case .up:
                line -= 1
            case .down:
                line += 1
            }
            guard line >= 0, column >= 0 else { return }
            // location(at:) returns nil past end-of-line; clamp column to fit
            var targetColumn = column
            while targetColumn > 0,
                textView.location(
                    at: TextLocation(lineNumber: line, column: targetColumn)) == nil
            {
                targetColumn -= 1
            }
            guard
                let newLocation = textView.location(
                    at: TextLocation(lineNumber: line, column: targetColumn))
            else { return }
            textView.selectedRange = NSRange(location: newLocation, length: 0)
        }
    }

    func editorInFocus() async -> Bool {
        return await MainActor.run {
            textView.isFirstResponder
        }
    }

    func invalidateDecorations() async {
        // No-op: Runestone 0.5.2 exposes no per-line gutter decoration API.
        // Theme only offers global gutterBackgroundColor and the selected-lines-only
        // selectedLinesGutterBackgroundColor; GutterBackgroundView/LineNumberView are
        // internal. TextView.highlightedRanges draws behind text (not the gutter) and
        // is owned by the find interaction, so it cannot carry git gutter colors
        // without clobbering search highlights. This method also receives no
        // changed-line data through EditorImplementation (Monaco computes its
        // decorations in JS internally). Diff/LSP remain Monaco-only below.
    }

    func switchToDiffMode(
        originalContent: String, modifiedContent: String, originalUrl: String, modifiedUrl: String
    ) async {
        await MainActor.run {
            isInDiffMode = true
            textView.text =
                "Diff view is only available in Monaco Editor. Switch the editor engine in the top-right menu to compare versions."
            textView.isEditable = false
        }
    }

    func switchToInlineDiffView() async {

    }

    func switchToNormalMode() async {
        await MainActor.run {
            isInDiffMode = false
            textView.isEditable = !options.readOnly
        }
    }

    func moveToNextDiff() async {

    }

    func moveToPreviousDiff() async {

    }

    func isEditorInDiffMode() async -> Bool {
        return isInDiffMode
    }

    func connectLanguageService(
        serverURL: URL, serverArgs: [String], pwd: URL, languageIdentifier: String
    ) {

    }

    func disconnectLanguageService() {

    }

    var isLanguageServiceConnected: Bool { false }

    func _applyCustomShortcuts() async {
        guard let keyboard = GCKeyboard.coalesced?.keyboardInput else { return }
        let storedShortcuts =
            UserDefaults.standard.value(forKey: "thebaselab.custom.keyboard.shortcuts")
            as? [String: [GCKeyCode]] ?? [:]
        let bindings = runestoneActions.compactMap {
            action -> (id: String, keys: Set<GCKeyCode>)? in
            guard let keyCodes = storedShortcuts[action.id], !keyCodes.isEmpty else {
                return nil
            }
            return (id: action.id, keys: Set(keyCodes))
        }
        guard !bindings.isEmpty else { return }
        pressedKeyCodes.removeAll()
        keyboard.keyChangedHandler = { [weak self] _, _, keyCode, pressed in
            guard let self else { return }
            if pressed {
                self.pressedKeyCodes.insert(keyCode)
            } else {
                self.pressedKeyCodes.remove(keyCode)
                return
            }
            guard self.textView.isFirstResponder,
                let binding = bindings.first(where: { $0.keys == self.pressedKeyCodes })
            else { return }
            Task { @MainActor in
                await self.executeRunestoneAction(id: binding.id)
            }
        }
    }

    func _toggleCommandPalatte() async {
        await MainActor.run {
            guard let presenter = topViewController() else { return }
            let alert = UIAlertController(
                title: "Command Palette", message: nil, preferredStyle: .actionSheet)
            for action in runestoneActions {
                alert.addAction(
                    UIAlertAction(title: action.label, style: .default) { [weak self] _ in
                        guard let self else { return }
                        Task { await self.executeRunestoneAction(id: action.id) }
                    })
            }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            if let popover = alert.popoverPresentationController {
                popover.sourceView = textView
                popover.sourceRect = CGRect(
                    x: textView.bounds.midX, y: textView.bounds.midY, width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            presenter.present(alert, animated: true)
        }
    }

    func _toggleGoToLineWidget() async {
        await MainActor.run {
            guard let presenter = topViewController() else { return }
            let alert = UIAlertController(
                title: "Go to Line", message: "Enter line number", preferredStyle: .alert)
            alert.addTextField { textField in
                textField.keyboardType = .numberPad
                textField.placeholder = "Line number"
                textField.clearButtonMode = .whileEditing
            }
            let lineTextField = alert.textFields?.first
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(
                UIAlertAction(title: "Go", style: .default) { [weak self, weak lineTextField] _ in
                    guard let self,
                        let text = lineTextField?.text,
                        let line = Int(text.trimmingCharacters(in: .whitespaces))
                    else { return }
                    Task { await self.scrollToLine(line: line) }
                })
            presenter.present(alert, animated: true)
        }
    }

    func _restoreEditorState(state: String) async {
        guard let data = state.data(using: .utf8),
            let decoded = try? JSONDecoder().decode(RunestoneViewState.self, from: data)
        else { return }
        await MainActor.run {
            guard decoded.url == currentURL, states[decoded.url] != nil else {
                // Not the active file (yet): stash the offset for when it opens
                if var storedState = states[decoded.url] {
                    storedState.contentOffset = CGPoint(x: decoded.offsetX, y: decoded.offsetY)
                    states[decoded.url] = storedState
                }
                return
            }
            // Selection first: setting it may auto-scroll to the caret, so the
            // saved content offset is applied afterwards and wins.
            let textLength = (textView.text as NSString).length
            let location = min(max(0, decoded.selectionLocation), textLength)
            let length = min(max(0, decoded.selectionLength), textLength - location)
            textView.selectedRange = NSRange(location: location, length: length)
            textView.contentOffset = CGPoint(x: decoded.offsetX, y: decoded.offsetY)
            saveCurrentTextViewState()
        }
    }

    func _getMonacoActions() async -> [MonacoEditorAction] {
        return runestoneActions
    }

}

extension RunestoneImplementation: TextViewDelegate {
    func textViewDidChange(_ textView: TextView) {
        guard let delegate, let currentURL else { return }

        var updatedState = states[currentURL]!
        updatedState.version += 1
        states[currentURL] = updatedState

        delegate.editorImplementation(
            contentDidChangeForModelURL: currentURL, content: textView.text,
            versionID: updatedState.version)
    }

    func textViewDidChangeSelection(_ textView: TextView) {
        if let textLocation = textView.textLocation(at: textView.selectedRange.location) {
            delegate?.editorImplementation(
                cursorPositionDidChange: textLocation.lineNumber + 1,
                column: textLocation.column + 1)
        }
        guard let currentURL, var modifiedState = states[currentURL] else { return }
        modifiedState.selectedTextRange = textView.selectedTextRange
        states[currentURL] = modifiedState
    }
}

extension RunestoneImplementation: UIScrollViewDelegate {
    func didEndScrolling() {
        guard let currentURL, var modifiedState = states[currentURL] else { return }
        modifiedState.contentOffset = textView.contentOffset
        states[currentURL] = modifiedState
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        didEndScrolling()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { didEndScrolling() }
    }
}
