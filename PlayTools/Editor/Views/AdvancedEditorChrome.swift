import UIKit
import UniformTypeIdentifiers
import QuartzCore

enum EditorGlassStyle {
    static let accent = UIColor(red: 0.35, green: 0.88, blue: 1, alpha: 1)
    static let secondary = UIColor(red: 0.70, green: 0.63, blue: 1, alpha: 1)
    static let text = UIColor(white: 0.98, alpha: 1)
    static let mutedText = UIColor(white: 0.82, alpha: 0.85)

    static func configurePanel(_ panel: UIVisualEffectView, radius: CGFloat = 22) {
        panel.effect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        panel.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.15, alpha: 0.25)
        panel.layer.cornerRadius = radius
        panel.layer.cornerCurve = .continuous
        panel.layer.borderWidth = 0.75
        panel.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        panel.clipsToBounds = true
    }

    static func styleButton(_ button: UIButton, prominent: Bool = false) {
        var configuration = UIButton.Configuration.tinted()
        configuration.baseForegroundColor = prominent ? accent : text
        configuration.baseBackgroundColor = (prominent ? accent : UIColor.white).withAlphaComponent(prominent ? 0.16 : 0.07)
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
            return attributes
        }
        configuration.background.cornerRadius = 10
        configuration.background.strokeWidth = 0.5
        configuration.background.strokeColor = UIColor.white.withAlphaComponent(0.14)
        button.configuration = configuration
        button.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
        button.configurationUpdateHandler = { control in
            guard var current = control.configuration else { return }
            let active = control.isSelected || control.isHighlighted
            if control.isEnabled {
                current.baseForegroundColor = active ? accent : (prominent ? accent : text)
                current.baseBackgroundColor = active ? accent.withAlphaComponent(0.22) :
                    (prominent ? accent : UIColor.white).withAlphaComponent(prominent ? 0.16 : 0.07)
                current.background.strokeColor = active ? accent.withAlphaComponent(0.55) : UIColor.white.withAlphaComponent(0.14)
            } else {
                current.baseForegroundColor = mutedText.withAlphaComponent(0.35)
                current.baseBackgroundColor = UIColor.white.withAlphaComponent(0.025)
                current.background.strokeColor = UIColor.white.withAlphaComponent(0.06)
            }
            control.configuration = current
        }
    }
}

final class AdvancedEditorChrome: UIVisualEffectView, UIDocumentPickerDelegate, UIDragInteractionDelegate {
    let layerHoldSwitch = UISwitch()
    private let titleBar = UILabel()
    private let captureLabel = UILabel()
    private let cancelBinding = UIButton(type: .system)
    private var folded = false
    var preferredHeight: CGFloat { folded ? 34 : 190 }
    private let profileButton = UIButton(type: .system)
    private weak var testButton: UIButton?
    private weak var cursorShortcutButton: UIButton?
    private let layers = UISegmentedControl(items: ["Default"])
    private let search = UISearchTextField(frame: .zero)
    private let palette = UIStackView()
    private let rows = UIStackView()
    private var toolbarWidths: [(control: UIView, constraint: NSLayoutConstraint)] = []
    private let sheen = CAGradientLayer()
    private var toggles: [String: UIButton] = [:]
    private var layerIDs: [String?] = [nil]
    private var primitiveButtons: [UIButton] = []
    private var pendingPicker = ""
    private var collapsed = false
    private let primitiveNames = ["Tap Button", "WASD Joystick", "Mouse-Look Aim", "Swipe Arc", "Pinch Zoom", "Macro sequence", "Layer Switcher"]
    init() {
        super.init(effect: UIBlurEffect(style: .systemThinMaterialDark))
        EditorGlassStyle.configurePanel(self)
        sheen.colors = [UIColor.white.withAlphaComponent(0.12).cgColor, EditorGlassStyle.secondary.withAlphaComponent(0.035).cgColor, UIColor.clear.cgColor]
        sheen.locations = [0, 0.45, 1]
        sheen.startPoint = CGPoint(x: 0, y: 0)
        sheen.endPoint = CGPoint(x: 0.9, y: 1)
        contentView.layer.insertSublayer(sheen, at: 0)
        rows.axis = .vertical
        rows.distribution = .fillEqually
        rows.spacing = 7
        contentView.addSubview(rows)
        titleBar.text = "PLAYTOOLS  /  INPUT STUDIO     ·     Drag to move · Double-click to fold"
        titleBar.textColor = EditorGlassStyle.text
        titleBar.font = .systemFont(ofSize: 11, weight: .bold)
        titleBar.isUserInteractionEnabled = true
        titleBar.accessibilityLabel = "PlayTools Input Studio"
        titleBar.accessibilityHint = "Drag to reposition. Double-click to collapse or expand."
        titleBar.lineBreakMode = .byTruncatingTail
        titleBar.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(movePanel(_:))))
        let fold = UITapGestureRecognizer(target: self, action: #selector(foldPanel))
        fold.numberOfTapsRequired = 2
        titleBar.addGestureRecognizer(fold)
        contentView.addSubview(titleBar)
        captureLabel.font = .systemFont(ofSize: 11, weight: .medium)
        captureLabel.textColor = EditorGlassStyle.mutedText
        contentView.addSubview(captureLabel)
        cancelBinding.setTitle("Cancel", for: .normal)
        EditorGlassStyle.styleButton(cancelBinding)
        EditorGlassStyle.styleButton(profileButton, prominent: true)
        layers.selectedSegmentTintColor = EditorGlassStyle.accent.withAlphaComponent(0.24)
        layers.backgroundColor = UIColor.white.withAlphaComponent(0.045)
        layers.setTitleTextAttributes([.foregroundColor: EditorGlassStyle.mutedText, .font: UIFont.systemFont(ofSize: 11, weight: .medium)], for: .normal)
        layers.setTitleTextAttributes([.foregroundColor: EditorGlassStyle.text, .font: UIFont.systemFont(ofSize: 11, weight: .semibold)], for: .selected)
        layerHoldSwitch.onTintColor = EditorGlassStyle.accent.withAlphaComponent(0.75)
        cancelBinding.addAction(UIAction { _ in
            if editor.captureShortcut != nil {
                editor.captureShortcut = nil
                editor.view.refreshChrome()
            } else if let pending = editor.pendingInput {
                editor.focusedControl = pending
                editor.removeControl()
            }
        }, for: .touchUpInside)
        contentView.addSubview(cancelBinding)
        profileButton.showsMenuAsPrimaryAction = true
        let first = UIStackView()
        first.spacing = 10
        first.alignment = .center
        first.addArrangedSubview(profileButton)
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
        second.addArrangedSubview(button("Layer hotkey") { [weak self] in self?.capture("layer") })
        let holdLabel = UILabel()
        holdLabel.text = "Hold"
        holdLabel.textColor = EditorGlassStyle.mutedText
        holdLabel.font = .systemFont(ofSize: 12)
        second.addArrangedSubview(holdLabel)
        layerHoldSwitch.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            let map = keymap.currentKeymap
            let shortcut = map.layers.first { $0.id == map.activeLayerID }?.hotkey
            keymap.updateLayerShortcut(id: map.activeLayerID, hotkey: shortcut, hold: self.layerHoldSwitch.isOn)
        }, for: .valueChanged)
        second.addArrangedSubview(layerHoldSwitch)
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
        search.placeholder = "Find control"
        search.accessibilityLabel = "Find control"
        search.textColor = EditorGlassStyle.text
        search.font = .systemFont(ofSize: 12)
        search.backgroundColor = UIColor.white.withAlphaComponent(0.055)
        search.tintColor = EditorGlassStyle.accent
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheen.frame = bounds
        CATransaction.commit()
        titleBar.frame = CGRect(x: 16, y: 0, width: bounds.width - 32, height: 34)
        let capturing = editor.pendingInput != nil || editor.captureShortcut != nil
        cancelBinding.isHidden = folded || !capturing
        cancelBinding.frame = CGRect(x: bounds.width - 82, y: 34, width: 74, height: 24)
        captureLabel.frame = CGRect(x: 12, y: 34, width: max(0, bounds.width - (capturing ? 98 : 24)), height: 24)
        rows.frame = CGRect(x: 10, y: 60, width: bounds.width - 20, height: max(0, bounds.height - 64))
        rows.isHidden = folded
        captureLabel.isHidden = folded
    }
    @objc private func movePanel(_ sender: UIPanGestureRecognizer) {
        guard let host = superview as? EditorView else { return }
        let delta = sender.translation(in: host)
        frame.origin.x += delta.x
        frame.origin.y += delta.y
        sender.setTranslation(.zero, in: host)
        host.setNeedsLayout()
    }
    @objc private func foldPanel() {
        folded.toggle()
        superview?.setNeedsLayout()
    }
    private func button(_ title: String, action: @escaping () -> Void) -> UIButton {
        let control = UIButton(type: .system)
        control.setTitle(title, for: .normal)
        EditorGlassStyle.styleButton(control, prominent: title == "Save & close" || title == "Preview selected")
        control.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return control
    }
    private func scroller(_ stack: UIStackView) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = true
        scroll.indicatorStyle = .white
        scroll.alwaysBounceHorizontal = true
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
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)])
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
        captureLabel.textColor = editor.captureShortcut != nil || editor.pendingInput != nil ? EditorGlassStyle.accent : EditorGlassStyle.mutedText
        if let shortcut = editor.captureShortcut {
            let name = shortcut == "mouseActivation" ? "mouse activation" : shortcut
            captureLabel.text = "Press a key for the \(name) shortcut"
        } else {
            captureLabel.text = editor.pendingInput == nil
                ? "Click canvas to add · double-click a control for settings"
                : "Press a key, click, or move the mouse rapidly"
        }
        testButton?.setTitle(editor.testMode ? "TEST ON - dry run" : "Test off", for: .normal)
        testButton?.isSelected = editor.testMode
        profileButton.setTitle("Profile: \(keymap.currentKeymapName)", for: .normal)
        profileButton.menu = UIMenu(children: keymap.profiles.enumerated().map { index, name in
            UIAction(title: name) { _ in editor.saveButtons(); keymap.selectProfile(at: index); editor.reloadControls() }
        })
        let map = keymap.currentKeymap
        let cursorKey = map.cursorToggleKeyCode.flatMap { KeyCodeNames.keyCodes[$0] } ?? "Off"
        cursorShortcutButton?.setTitle("Cursor hotkey: \(cursorKey)", for: .normal)
        layerIDs = [nil] + map.layers.map { Optional($0.id) }
        layers.removeAllSegments()
        layers.insertSegment(withTitle: "Default", at: 0, animated: false)
        for (index, layer) in map.layers.enumerated() {
            let shortcut = layer.hotkey.flatMap { KeyCodeNames.keyCodes[$0] }.map { " [\($0)]" } ?? ""
            layers.insertSegment(withTitle: layer.name + shortcut, at: index + 1, animated: false)
        }
        layers.selectedSegmentIndex = layerIDs.firstIndex(where: { $0 == map.activeLayerID }) ?? 0
        layerHoldSwitch.isOn = map.layers.first { $0.id == map.activeLayerID }?.holdModifier ?? false
        layerHoldSwitch.isEnabled = map.activeLayerID != nil
        for (control, width) in toolbarWidths {
            width.constant = toolbarWidth(for: control)
        }
        profileButton.accessibilityValue = editor.testMode ? "Test mode enabled: no game touches" : "Edit mode"
    }
    @objc private func selectLayer() {
        guard layerIDs.indices.contains(layers.selectedSegmentIndex) else { return }
        editor.selectLayer(layerIDs[layers.selectedSegmentIndex])
    }
    private func capture(_ target: String) {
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
            control.isHidden = collapsed || (!query.isEmpty && !(control.accessibilityIdentifier?.lowercased().contains(query) ?? false))
        }
    }
    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard let name = interaction.view?.accessibilityIdentifier else { return [] }
        return [UIDragItem(itemProvider: NSItemProvider(object: name as NSString))]
    }
    private func askName(_ title: String, completion: @escaping (String) -> Void) {
        editor.saveButtons()
        let dialog = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        dialog.addTextField { $0.placeholder = "Name" }
        dialog.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        dialog.addAction(UIAlertAction(title: "Save", style: .default) { [weak dialog] _ in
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
        let dialog = UIAlertController(title: "PlayTools Editor", message: message, preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: "OK", style: .default))
        parentViewController?.present(dialog, animated: true)
    }
}


