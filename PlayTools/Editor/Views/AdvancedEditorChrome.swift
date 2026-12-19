import UIKit
import UniformTypeIdentifiers

private final class PlayToolsResources: NSObject {}

private let editorResources = Bundle(for: PlayToolsResources.self)

func editorText(_ text: String) -> String {
    editorResources.localizedString(forKey: text, value: text, table: "Playtools")
}

enum EditorStyle {
    static let accent = UIColor.systemGreen
    static let secondary = UIColor.systemPink
    static let text = UIColor.white
    static let mutedText = UIColor(white: 0.78, alpha: 1)

    static func configurePanel(_ panel: UIView) {
        panel.backgroundColor = UIColor(white: 0.12, alpha: 1)
        panel.layer.cornerRadius = 8
        panel.layer.borderWidth = 1
        panel.layer.borderColor = UIColor(white: 0.25, alpha: 1).cgColor
        panel.clipsToBounds = true
    }

    static func styleButton(_ button: UIButton, prominent: Bool = false) {
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.systemFont(ofSize: 11, weight: .medium)
            return attributes
        }
        configuration.background.cornerRadius = 5
        configuration.cornerStyle = .fixed
        configuration.baseForegroundColor = text
        button.configuration = configuration
        button.titleLabel?.font = .systemFont(ofSize: 11, weight: .medium)
        button.configurationUpdateHandler = { control in
            guard var current = control.configuration else { return }
            let active = control.isSelected || control.isHighlighted
            current.baseForegroundColor = control.isEnabled ? text : mutedText.withAlphaComponent(0.5)
            current.background.backgroundColor = active || prominent
                ? accent.withAlphaComponent(active ? 0.64 : 0.46)
                : UIColor(white: 0.22, alpha: 1)
            control.configuration = current
        }
        button.setNeedsUpdateConfiguration()
    }
}

final class AdvancedEditorChrome: UIView, UIDocumentPickerDelegate, UIDragInteractionDelegate {
    private let titleBar = UILabel()
    private let captureLabel = UILabel()
    private let cancelBinding = UIButton(type: .system)
    private var folded = false
    private(set) var draggedOrigin: CGPoint?
    var preferredHeight: CGFloat {
        if folded { return 34 }
        return editor.view?.inspector.pickMacroPoint != nil ? 62 : 214
    }
    private let buttonJitterMenu = UIButton(type: .system)
    private let joystickJitterMenu = UIButton(type: .system)
    private let profileButton = UIButton(type: .system)
    private weak var testButton: UIButton?
    private weak var cursorShortcutButton: UIButton?
    private weak var layerShortcutButton: UIButton?
    private weak var deleteLayerButton: UIButton?
    private weak var undoButton: UIButton?
    private weak var redoButton: UIButton?
    private let layerModeButton = UIButton(type: .system)
    private let layerCursorButton = UIButton(type: .system)
    private let conflictsButton = UIButton(type: .system)
    private let layers = UISegmentedControl(items: [editorText("Default")])
    private let search = UISearchTextField(frame: .zero)
    private let palette = UIStackView()
    private let rows = UIStackView()
    private var toolbarWidths: [(control: UIView, constraint: NSLayoutConstraint)] = []
    private var toggles: [String: UIButton] = [:]
    private var layerIDs: [String?] = [nil]
    private var primitiveButtons: [UIButton] = []
    private var pendingPicker = ""
    private var collapsed = false
    private let primitiveNames = ["Tap Button", "WASD Joystick", "Mouse-Look Aim", "Swipe Arc", "Pinch Zoom", "Macro sequence", "Layer Switcher"]
    init() {
        super.init(frame: .zero)
        EditorStyle.configurePanel(self)
        rows.axis = .vertical
        rows.distribution = .fillEqually
        rows.spacing = 7
        addSubview(rows)
        titleBar.text = "PlayTools Plus"
        titleBar.textColor = EditorStyle.text
        titleBar.font = .systemFont(ofSize: 11, weight: .bold)
        titleBar.isUserInteractionEnabled = true
        titleBar.accessibilityLabel = "PlayTools Plus editor"
        titleBar.accessibilityHint = editorText("Drag to reposition. Double-click to collapse or expand.")
        titleBar.lineBreakMode = .byTruncatingTail
        titleBar.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(movePanel(_:))))
        let fold = UITapGestureRecognizer(target: self, action: #selector(foldPanel))
        fold.numberOfTapsRequired = 2
        titleBar.addGestureRecognizer(fold)
        addSubview(titleBar)
        captureLabel.adjustsFontSizeToFitWidth = true
        captureLabel.minimumScaleFactor = 0.75
        captureLabel.font = .systemFont(ofSize: 11, weight: .medium)
        captureLabel.textColor = EditorStyle.mutedText
        addSubview(captureLabel)
        cancelBinding.setTitle(editorText("Cancel"), for: .normal)
        EditorStyle.styleButton(cancelBinding)
        EditorStyle.styleButton(profileButton, prominent: true)
        layers.selectedSegmentTintColor = EditorStyle.accent.withAlphaComponent(0.24)
        layers.backgroundColor = UIColor.white.withAlphaComponent(0.045)
        layers.setTitleTextAttributes([.foregroundColor: EditorStyle.mutedText, .font: UIFont.systemFont(ofSize: 11, weight: .medium)], for: .normal)
        layers.setTitleTextAttributes([.foregroundColor: EditorStyle.text, .font: UIFont.systemFont(ofSize: 11, weight: .semibold)], for: .selected)
        cancelBinding.addAction(UIAction { _ in
            if editor.view.inspector.pickMacroPoint != nil {
                editor.view.inspector.pickMacroPoint = nil
                editor.view.inspector.refresh()
                editor.view.refreshChrome()
            } else if editor.captureShortcut != nil {
                editor.captureShortcut = nil
                editor.view.refreshChrome()
            } else if let pending = editor.pendingInput {
                editor.focusedControl = pending
                editor.removeControl()
            }
        }, for: .touchUpInside)
        addSubview(cancelBinding)
        profileButton.showsMenuAsPrimaryAction = true
        let first = UIStackView()
        first.spacing = 10
        first.alignment = .center
        first.addArrangedSubview(profileButton)
        for menu in [buttonJitterMenu, joystickJitterMenu] {
            EditorStyle.styleButton(menu)
            menu.showsMenuAsPrimaryAction = true
            first.addArrangedSubview(menu)
        }
        let undo = button("Undo move") { editor.view.undoMove() }
        let redo = button("Redo move") { editor.view.undoMove(redo: true) }
        undoButton = undo
        redoButton = redo
        let about = button("About") { [weak self] in self?.showAbout() }
        EditorStyle.styleButton(conflictsButton)
        conflictsButton.showsMenuAsPrimaryAction = true
        for item in [about, conflictsButton, undo, redo] {
            first.addArrangedSubview(item)
        }
        first.addArrangedSubview(button("Duplicate profile") { [weak self] in self?.askName("Duplicate profile") { keymap.duplicateProfile(name: $0); editor.reloadControls() } })
        first.addArrangedSubview(button("Import JSON") { [weak self] in self?.pick("json") })
        first.addArrangedSubview(button("Export JSON") { [weak self] in self?.exportJSON() })
        first.addArrangedSubview(button("Reference image") { [weak self] in self?.pick("image") })
        first.addArrangedSubview(button("Clear image") { editor.view.referenceImage.image = nil })
        first.addArrangedSubview(button("Fit aspect") {
            editor.saveButtons()
            var map = keymap.currentKeymap
            map.fitAspectRatio.toggle()
            keymap.currentKeymap = map
            editor.view.setNeedsLayout()
        })
        for title in ["Grid", "Snap", "Crosshair"] {
            let toggle = button(title) { [weak self] in
                if title == "Grid" { editor.view.gridEnabled.toggle() }
                if title == "Snap" { editor.view.snapEnabled.toggle() }
                if title == "Crosshair" { editor.view.centerLines.toggle() }
                editor.view.canvas.setNeedsDisplay()
                self?.refreshToggleStates()
            }
            toggles[title] = toggle
            first.addArrangedSubview(toggle)
        }
        rows.addArrangedSubview(scroller(first))
        let second = UIStackView()
        second.spacing = 8
        second.alignment = .center
        layers.addTarget(self, action: #selector(selectLayer), for: .valueChanged)
        second.addArrangedSubview(layers)
        second.addArrangedSubview(button("+ Layer") { [weak self] in self?.askName("New layer") { editor.saveButtons(); keymap.addLayer(name: $0); editor.reloadControls() } })
        second.addArrangedSubview(button("Duplicate layer") { [weak self] in self?.askName("Duplicate layer") { editor.saveButtons(); keymap.duplicateLayer(name: $0); editor.reloadControls() } })
        let deleteLayer = button("Delete layer") { [weak self] in self?.confirmLayerDeletion() }
        deleteLayerButton = deleteLayer
        second.addArrangedSubview(deleteLayer)
        let layerShortcut = button("Layer hotkey") { [weak self] in self?.capture("layer") }
        layerShortcutButton = layerShortcut
        second.addArrangedSubview(layerShortcut)
        for setting in [layerModeButton, layerCursorButton] {
            EditorStyle.styleButton(setting)
            setting.showsMenuAsPrimaryAction = true
            second.addArrangedSubview(setting)
        }
        let cursorShortcut = button("Cursor hotkey") { [weak self] in self?.capture("cursor") }
        cursorShortcutButton = cursorShortcut
        second.addArrangedSubview(cursorShortcut)
        second.addArrangedSubview(button("HUD hotkey") { [weak self] in self?.capture("hud") })
        let test = button("Test off") { editor.toggleTestMode() }
        testButton = test
        second.addArrangedSubview(test)
        second.addArrangedSubview(button("Preview selected") { editor.view.previewSelected() })
        second.addArrangedSubview(button("HUD mode") { AdvancedInputRuntime.shared.cycleHUD() })
        second.addArrangedSubview(button("Save & close") { ModeAutomaton.onCmdK() })
        rows.addArrangedSubview(scroller(second))
        palette.spacing = 8
        palette.alignment = .center
        palette.addArrangedSubview(button("Palette ▾") { [weak self] in self?.collapsed.toggle(); self?.filterPalette() })
        search.placeholder = editorText("Find control")
        search.accessibilityLabel = editorText("Find control")
        search.textColor = EditorStyle.text
        search.font = .systemFont(ofSize: 12)
        search.backgroundColor = UIColor.white.withAlphaComponent(0.055)
        search.tintColor = EditorStyle.accent
        search.borderStyle = .none
        search.layer.cornerRadius = 10
        search.clipsToBounds = true
        search.clearButtonMode = .whileEditing
        search.addAction(UIAction { [weak self] _ in self?.filterPalette() }, for: .editingChanged)
        search.widthAnchor.constraint(equalToConstant: 180).isActive = true
        search.heightAnchor.constraint(equalToConstant: 30).isActive = true
        palette.addArrangedSubview(search)
        for name in primitiveNames {
            let item = button(name) { [weak self] in self?.addPrimitive(name, at: CGPoint(x: screen.contentRect.midX, y: screen.contentRect.midY)) }
            item.accessibilityIdentifier = name
            item.addInteraction(UIDragInteraction(delegate: self))
            primitiveButtons.append(item)
            palette.addArrangedSubview(item)
        }
        let presets = button("Presets") {}
        presets.menu = UIMenu(children: ["FPS", "MOBA", "Action RPG"].map { name in
            UIAction(title: name) { _ in editor.applyPreset(name) }
        })
        presets.showsMenuAsPrimaryAction = true
        palette.addArrangedSubview(presets)
        rows.addArrangedSubview(scroller(palette))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews()
        titleBar.frame = CGRect(x: 16, y: 0, width: bounds.width - 32, height: 34)
        let pickingPoint = editor.view?.inspector.pickMacroPoint != nil
        let capturing = editor.pendingInput != nil || editor.captureShortcut != nil || pickingPoint
        cancelBinding.isHidden = folded || !capturing
        cancelBinding.frame = CGRect(x: bounds.width - 82, y: 34, width: 74, height: 24)
        captureLabel.frame = CGRect(x: 12, y: 34, width: max(0, bounds.width - (capturing ? 98 : 24)), height: 24)
        rows.frame = CGRect(x: 10, y: 60, width: bounds.width - 20, height: max(0, bounds.height - 64))
        rows.isHidden = folded || pickingPoint
        captureLabel.isHidden = folded
    }
    @objc private func movePanel(_ sender: UIPanGestureRecognizer) {
        guard let host = superview as? EditorView else { return }
        let delta = sender.translation(in: host)
        draggedOrigin = CGPoint(x: frame.minX + delta.x, y: frame.minY + delta.y)
        sender.setTranslation(.zero, in: host)
        host.setNeedsLayout()
    }
    @objc private func foldPanel() {
        folded.toggle()
        superview?.setNeedsLayout()
    }
    private func button(_ title: String, action: @escaping () -> Void) -> UIButton {
        let control = UIButton(type: .system)
        control.setTitle(editorText(title), for: .normal)
        EditorStyle.styleButton(control, prominent: title == "Save & close" || title == "Preview selected")
        control.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return control
    }
    private func scroller(_ stack: UIStackView) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = true
        scroll.indicatorStyle = .white
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.alwaysBounceHorizontal = false
        scroll.isDirectionalLockEnabled = true
        stack.axis = .horizontal
        stack.distribution = .fill
        scroll.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        // The scroll content grows with its controls, even when the panel is narrow.
        for control in stack.arrangedSubviews where control !== search {
            let width = control.widthAnchor.constraint(equalToConstant: toolbarWidth(for: control))
            // UIStackView temporarily collapses hidden palette items with a required zero width.
            width.priority = UILayoutPriority(999)
            width.isActive = true
            toolbarWidths.append((control, width))
        }
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor, constant: -8)])
        return scroll
    }
    private func toolbarWidth(for control: UIView) -> CGFloat {
        if let button = control as? UIButton {
            let title = button.title(for: .normal) ?? ""
            let font = button.titleLabel?.font ?? .systemFont(ofSize: 11, weight: .semibold)
            let textWidth = (title as NSString).size(withAttributes: [.font: font]).width
            let insets = button.configuration?.contentInsets ?? .zero
            return max(44, ceil(textWidth + insets.leading + insets.trailing))
        }
        return max(1, ceil(control.intrinsicContentSize.width))
    }

    private func refreshToggleStates() {
        toggles["Grid"]?.isSelected = editor.view.gridEnabled
        toggles["Snap"]?.isSelected = editor.view.snapEnabled
        toggles["Crosshair"]?.isSelected = editor.view.centerLines
    }
    func refresh() {
        refreshToggleStates()
        captureLabel.textColor = editor.captureShortcut != nil || editor.pendingInput != nil || editor.view?.inspector.pickMacroPoint != nil ? EditorStyle.accent : EditorStyle.mutedText
        if editor.view?.inspector.pickMacroPoint != nil {
            captureLabel.text = editorText("Click the canvas to place the macro point")
        } else if let shortcut = editor.captureShortcut {
            let name = shortcut == "mouseActivation" ? "mouse activation" : shortcut
            captureLabel.text = String(format: editorText("Press a key for the %@ shortcut"), editorText(name))
        } else {
            captureLabel.text = editor.pendingInput == nil
                ? editorText("Click canvas to add · double-click a control for settings")
                : editorText("Press a key, click, or move the mouse rapidly")
        }
        testButton?.setTitle(editorText(editor.testMode ? "TEST ON - dry run" : "Test off"), for: .normal)
        testButton?.isSelected = editor.testMode
        profileButton.setTitle(String(format: editorText("Profile: %@"), keymap.currentKeymapName), for: .normal)
        profileButton.menu = UIMenu(children: keymap.profiles.enumerated().map { index, name in
            UIAction(title: name) { _ in editor.saveButtons(); keymap.selectProfile(at: index); editor.reloadControls() }
        })
        let map = keymap.currentKeymap
        updateJitterMenu(buttonJitterMenu, title: "Button jitter", level: map.buttonJitter)
        updateJitterMenu(joystickJitterMenu, title: "Stick jitter", level: map.joystickJitter)
        let cursorKey = map.cursorToggleKeyCode.flatMap { KeyCodeNames.keyCodes[$0] } ?? editorText("Off")
        cursorShortcutButton?.setTitle(String(format: editorText("Cursor hotkey: %@"), cursorKey), for: .normal)
        layerIDs = [nil] + map.layers.map { Optional($0.id) }
        layers.removeAllSegments()
        layers.insertSegment(withTitle: editorText("Default"), at: 0, animated: false)
        for (index, layer) in map.layers.enumerated() {
            let shortcut = layer.hotkey.flatMap { KeyCodeNames.keyCodes[$0] }.map { " [\($0)]" } ?? ""
            layers.insertSegment(withTitle: layer.name + shortcut, at: index + 1, animated: false)
        }
        layers.selectedSegmentIndex = layerIDs.firstIndex(where: { $0 == map.activeLayerID }) ?? 0
        refreshLayerSettings(map.layers.first { $0.id == map.activeLayerID })
        refreshHistory()
        refreshConflicts()
        for (control, width) in toolbarWidths {
            width.constant = toolbarWidth(for: control)
        }
        profileButton.accessibilityValue = editor.testMode ? "Test mode enabled: no game touches" : "Edit mode"
    }
    func refreshHistory() {
        let history = editor.view.dragHistory
        undoButton?.isEnabled = history.canUndo
        redoButton?.isEnabled = history.canRedo
    }

    private func refreshLayerSettings(_ layer: InputLayer?) {
        layerShortcutButton?.isEnabled = layer != nil
        deleteLayerButton?.isEnabled = layer != nil
        layerModeButton.isEnabled = layer != nil
        layerCursorButton.isEnabled = layer != nil
        let mode = layer?.holdModifier == true ? "Hold" : "Toggle"
        layerModeButton.setTitle(String(format: editorText("Layer mode: %@"), editorText(mode)), for: .normal)
        let cursor = layer?.cursorMode ?? .inherit
        let cursorTitle = editorText(cursor.rawValue.capitalized)
        layerCursorButton.setTitle(String(format: editorText("Layer cursor: %@"), cursorTitle), for: .normal)
        layerModeButton.menu = UIMenu(children: ["Toggle", "Hold"].map { choice in
            UIAction(title: editorText(choice), state: mode == choice ? .on : .off) { [weak self] _ in
                guard let layer = layer else { return }
                let current = keymap.currentKeymap.layers.first { $0.id == layer.id }
                keymap.updateLayerShortcut(id: layer.id, hotkey: current?.hotkey, hold: choice == "Hold")
                self?.refresh()
            }
        } + [UIAction(title: editorText("Clear layer hotkey"), attributes: layer?.hotkey == nil ? .disabled : []) {
            [weak self] _ in
            guard let layer = layer else { return }
            keymap.updateLayerShortcut(id: layer.id, hotkey: nil, hold: layer.holdModifier)
            self?.refresh()
        }])
        layerCursorButton.menu = UIMenu(children: LayerCursorMode.allCases.map { choice in
            UIAction(title: editorText(choice.rawValue.capitalized), state: cursor == choice ? .on : .off) { [weak self] _ in
                guard let layer = layer else { return }
                keymap.updateLayerCursor(id: layer.id, mode: choice)
                self?.refresh()
            }
        })
    }

    private func confirmLayerDeletion() {
        let map = keymap.currentKeymap
        guard let layer = map.layers.first(where: { $0.id == map.activeLayerID }) else { return }
        let title = String(format: editorText("Delete layer %@?"), layer.name)
        let message = editorText("This removes the layer, its controls, and any layer switchers or macros that reference it.")
        let dialog = UIAlertController(title: title, message: message, preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: editorText("Cancel"), style: .cancel))
        dialog.addAction(UIAlertAction(title: editorText("Delete layer"), style: .destructive) { [weak self] _ in
            editor.saveButtons()
            do {
                try keymap.deleteLayer(id: layer.id)
                editor.reloadControls()
            } catch {
                self?.alert(error.localizedDescription)
            }
        })
        parentViewController?.present(dialog, animated: true)
    }

    private func showAbout() {
        let version = editorResources.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = editorResources.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        let commit = editorResources.infoDictionary?["PlayToolsSourceCommit"] as? String
        let ref = commit.flatMap { $0.isEmpty ? nil : String($0.prefix(7)) } ?? editorText("Local build")
        let app = Bundle.main.bundleIdentifier ?? "—"
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        let message = [
            String(format: editorText("Version %@ · Build %@"), version, build),
            String(format: editorText("Commit: %@"), ref), app, system
        ].joined(separator: "\n")
        let dialog = UIAlertController(title: editorText("About PlayTools Plus"), message: message, preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: editorText("Copy diagnostics"), style: .default) { _ in
            UIPasteboard.general.string = "PlayTools Plus\n" + message + "\n" + editorResources.bundleURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        })
        dialog.addAction(UIAlertAction(title: editorText("Done"), style: .cancel))
        parentViewController?.present(dialog, animated: true)
    }

    func refreshConflicts() {
        let conflicts = editor.bindingConflicts()
        let title = conflicts.isEmpty ? editorText("Bindings") :
            String(format: editorText("Binding conflicts: %d"), Int32(conflicts.count))
        conflictsButton.setTitle(title, for: .normal)
        conflictsButton.isSelected = !conflicts.isEmpty
        let items: [UIMenuElement] = conflicts.map { conflict in
            UIMenu(title: conflict.key, children: conflict.entries.map { entry in
                UIAction(title: entry.title, handler: { _ in entry.reveal() })
            })
        }
        conflictsButton.menu = UIMenu(children: items.isEmpty ?
            [UIAction(title: editorText("No binding conflicts in this layer"), attributes: .disabled) { _ in }] : items)
        if let item = toolbarWidths.first(where: { $0.control === conflictsButton }) {
            item.constraint.constant = toolbarWidth(for: conflictsButton)
        }
    }

    private func updateJitterMenu(_ menu: UIButton, title: String, level: JitterLevel?) {
        let levelTitle = editorText(level?.rawValue.capitalized ?? "Legacy")
        menu.setTitle(String(format: editorText("%@: %@"), editorText(title), levelTitle), for: .normal)
        menu.menu = UIMenu(title: editorText(title), children: JitterLevel.allCases.map { choice in
            UIAction(title: editorText(choice.rawValue.capitalized), state: choice == level ? .on : .off) { [weak self, weak menu] _ in
                guard let self = self, let menu = menu else { return }
                editor.saveButtons()
                var map = keymap.currentKeymap
                if menu === self.buttonJitterMenu { map.buttonJitter = choice }
                else { map.joystickJitter = choice }
                keymap.currentKeymap = map
                editor.scheduleTestRefresh()
                self.refresh()
            }
        })
    }

    @objc private func selectLayer() {
        guard layerIDs.indices.contains(layers.selectedSegmentIndex) else { return }
        editor.selectLayer(layerIDs[layers.selectedSegmentIndex])
    }
    func capture(_ target: String) {
        if target == "layer", keymap.currentKeymap.activeLayerID == nil {
            alert("Select a named layer first. Default is restored when a toggle layer is switched off.")
            return
        }
        editor.view.endEditing(true)
        if let pending = editor.pendingInput {
            editor.focusedControl = pending
            editor.removeControl()
        }
        editor.captureShortcut = target
        refresh()
        setNeedsLayout()
    }
    func addPrimitive(_ name: String, at point: CGPoint) {
        switch name {
        case "Tap Button":
            editor.addButton(point)
            if let control = editor.focusedControl {
                var options = control.editableOptions
                options.triggerMode = .tap
                control.editableOptions = options
            }
        case "WASD Joystick": editor.addJoystick(point)
        case "Mouse-Look Aim": editor.addMouseArea(point)
        case "Swipe Arc": editor.addGesture(.swipe, at: point)
        case "Pinch Zoom": editor.addGesture(.pinch, at: point)
        case "Macro sequence", "Macro Chain": editor.addGesture(.tapChain, at: point)
        case "Layer Switcher": editor.addLayerControl(at: point)
        default: return
        }
        editor.view.refreshSelection()
    }
    private func filterPalette() {
        let query = search.text?.lowercased() ?? ""
        for control in primitiveButtons {
            let identifiers = [control.accessibilityIdentifier, control.title(for: .normal)].compactMap { $0 }
            control.isHidden = collapsed || (!query.isEmpty && !identifiers.contains { $0.lowercased().contains(query) })
        }
    }
    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard let name = interaction.view?.accessibilityIdentifier else { return [] }
        return [UIDragItem(itemProvider: NSItemProvider(object: name as NSString))]
    }
    private func askName(_ title: String, completion: @escaping (String) -> Void) {
        editor.saveButtons()
        let dialog = UIAlertController(title: editorText(title), message: nil, preferredStyle: .alert)
        dialog.addTextField { $0.placeholder = editorText("Name") }
        dialog.addAction(UIAlertAction(title: editorText("Cancel"), style: .cancel))
        dialog.addAction(UIAlertAction(title: editorText("Save"), style: .default) { [weak dialog] _ in
            let name = dialog?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { return }
            completion(name)
        })
        parentViewController?.present(dialog, animated: true)
    }
    private func pick(_ kind: String) {
        pendingPicker = kind
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: kind == "image" ? [.image] : [.json], asCopy: true)
        picker.delegate = self
        parentViewController?.present(picker, animated: true)
    }
    private func exportJSON() {
        do {
            editor.saveButtons()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("PlayTools-\(UUID().uuidString).json")
            try keymap.exportCurrentProfile().write(to: url, options: .atomic)
            pendingPicker = "export"
            let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
            picker.delegate = self
            parentViewController?.present(picker, animated: true)
        } catch { alert(error.localizedDescription) }
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard pendingPicker != "export", let url = urls.first else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard ((attributes[.size] as? NSNumber)?.intValue ?? 0) < 64 * 1024 * 1024 else {
                alert("Choose a file smaller than 64 MB.")
                return
            }
            let data = try Data(contentsOf: url)
            if pendingPicker == "image" {
                guard let image = UIImage(data: data) else { alert("The selected image could not be read."); return }
                editor.saveButtons()
                var map = keymap.currentKeymap
                map.referenceAspectRatio = image.size.width / max(1, image.size.height)
                map.fitAspectRatio = true
                keymap.currentKeymap = map
                editor.view.referenceImage.image = image
                editor.view.setNeedsLayout()
            } else {
                editor.saveButtons()
                try keymap.importProfile(data, name: url.deletingPathExtension().lastPathComponent)
                editor.reloadControls()
            }
        } catch { alert(error.localizedDescription) }
    }
    private func alert(_ message: String) {
        let dialog = UIAlertController(title: editorText("PlayTools Editor"), message: editorText(message), preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: "OK", style: .default))
        parentViewController?.present(dialog, animated: true)
    }
}


