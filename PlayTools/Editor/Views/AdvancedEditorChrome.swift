import UIKit
import UniformTypeIdentifiers

final class AdvancedEditorChrome: UIVisualEffectView, UISearchBarDelegate, UIDocumentPickerDelegate, UIDragInteractionDelegate {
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
    private let search = UISearchBar()
    private let palette = UIStackView()
    private let rows = UIStackView()
    private var layerIDs: [String?] = [nil]
    private var primitiveButtons: [UIButton] = []
    private var pendingPicker = ""
    private var collapsed = false
    private let primitiveNames = ["Tap Button", "WASD Joystick", "Mouse-Look Aim", "Swipe Arc", "Pinch Zoom", "Macro Chain", "Layer Switcher"]
    init() {
        super.init(effect: UIBlurEffect(style: .systemThinMaterialDark))
        layer.cornerRadius = 12
        clipsToBounds = true
        rows.axis = .vertical
        rows.distribution = .fillEqually
        rows.spacing = 2
        contentView.addSubview(rows)
        titleBar.text = "PlayTools tools · drag to move · double-click to fold"
        titleBar.textColor = .white
        titleBar.font = .systemFont(ofSize: 12, weight: .semibold)
        titleBar.isUserInteractionEnabled = true
        titleBar.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(movePanel(_:))))
        let fold = UITapGestureRecognizer(target: self, action: #selector(foldPanel))
        fold.numberOfTapsRequired = 2
        titleBar.addGestureRecognizer(fold)
        contentView.addSubview(titleBar)
        captureLabel.font = .systemFont(ofSize: 11)
        captureLabel.textColor = .systemYellow
        contentView.addSubview(captureLabel)
        cancelBinding.setTitle("Cancel", for: .normal)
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
            first.addArrangedSubview(button(title) {
                if title == "Grid" { editor.view.gridEnabled.toggle() }
                if title == "Snap" { editor.view.snapEnabled.toggle() }
                if title == "Crosshair" { editor.view.centerLines.toggle() }
                editor.view.canvas.setNeedsDisplay()
            })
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
        holdLabel.textColor = .white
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
        search.delegate = self
        search.searchBarStyle = .minimal
        search.widthAnchor.constraint(equalToConstant: 180).isActive = true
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
        titleBar.frame = CGRect(x: 12, y: 0, width: bounds.width - 24, height: 34)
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
        control.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        control.tintColor = .white
        control.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return control
    }
    private func scroller(_ stack: UIStackView) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)])
        return scroll
    }
    func refresh() {
        if let shortcut = editor.captureShortcut {
            captureLabel.text = "Press a key for the \(shortcut) shortcut"
        } else {
            captureLabel.text = editor.pendingInput == nil
                ? "Click canvas to add · double-click a control for settings"
                : "Press a key, click, or move the mouse rapidly"
        }
        testButton?.setTitle(editor.testMode ? "TEST ON - dry run" : "Test off", for: .normal)
        testButton?.tintColor = editor.testMode ? .systemTeal : .white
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
        case "Macro Chain": editor.addGesture(.tapChain, at: point)
        case "Layer Switcher": editor.addLayerControl(at: point)
        default: return
        }
        editor.view.refreshSelection()
    }
    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) { filterPalette() }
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


