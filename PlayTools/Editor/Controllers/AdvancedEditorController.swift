import GameController
import UIKit

extension EditorController {
    var selectedEditingControl: ControlElement? {
        if let child = focusedControl as? ChildButtonModel { return child.parent.button.model }
        return focusedControl
    }
    func handleEditorKey(_ code: Int) {
        if let target = captureShortcut {
            if target == "mouseActivation" {
                if let mouse = selectedEditingControl as? MouseAreaModel {
                    mouse.setKey(code: code)
                    saveButtons()
                    scheduleTestRefresh()
                }
                captureShortcut = nil
                view.refreshChrome()
                view.refreshSelection()
                return
            }
            saveButtons()
            if target == "layer" {
                keymap.updateLayerShortcut(id: keymap.currentKeymap.activeLayerID, hotkey: code,
                                           hold: view.chrome.layerHoldSwitch.isOn)
            } else {
                var map = keymap.currentKeymap
                if target == "cursor" {
                    map.cursorToggleKeyCode = code
                    map.cursorShortcutCustomized = true
                } else {
                    map.hudToggleKeyCode = code
                }
                keymap.currentKeymap = map
            }
            captureShortcut = nil
            view.refreshChrome()
            return
        }
        if testMode { view.previewKey(code); return }
        if bindPendingInput(code: code) { return }
        let nudge = 1 / max(1, editorWindow?.screen.scale ?? UIScreen.main.scale)
        switch GCKeyCode(rawValue: code) {
        case .leftArrow: selectedEditingControl?.move(deltaY: 0, deltaX: -nudge)
        case .rightArrow: selectedEditingControl?.move(deltaY: 0, deltaX: nudge)
        case .upArrow: selectedEditingControl?.move(deltaY: -nudge, deltaX: 0)
        case .downArrow: selectedEditingControl?.move(deltaY: nudge, deltaX: 0)
        default: focusedControl?.setKey(code: code)
        }
        view.refreshSelection()
    }
    func reloadControls() {
        finishInputCapture()
        controls.forEach { $0.remove() }
        controls.removeAll()
        focusedControl = nil
        showButtons()
        view.refreshChrome()
        view.refreshSelection()
    }
    func selectLayer(_ id: String?) {
        saveButtons()
        keymap.selectLayer(id: id)
        reloadControls()
    }
    func toggleTestMode() {
        testRefreshWork?.cancel()
        testMode.toggle()
        saveButtons()
        AdvancedInputRuntime.shared.setTesting(testMode)
        view.refreshChrome()
    }
    func addGesture(_ kind: GestureKind, at center: CGPoint) {
        guard editorMode else { return }
        var gesture = GestureMapping(kind: kind, transform: KeyModelTransform(size: 0.08,
            xCoord: min(1, max(0, center.x.relativeX)), yCoord: min(1, max(0, center.y.relativeY))))
        gesture.endPoint = NormalizedPoint(x: min(1, gesture.transform.xCoord + 0.15), y: gesture.transform.yCoord)
        if kind == .swipe {
            gesture.controlPoint = NormalizedPoint(x: min(1, gesture.transform.xCoord + 0.075),
                                                   y: max(0, gesture.transform.yCoord - 0.1))
        }
        if kind == .tapChain {
            gesture.tapSteps = [TapStep(point: NormalizedPoint(x: gesture.transform.xCoord,
                                                              y: gesture.transform.yCoord), delayMS: 0),
                                TapStep(point: gesture.endPoint, delayMS: 150)]
        }
        addControlToView(control: GestureElementModel(data: gesture))
    }
    func applyPreset(_ name: String) {
        addJoystick(CGPoint(x: CGFloat(0.18).absoluteX, y: CGFloat(0.76).absoluteY))
        switch name {
        case "MOBA":
            addLMB(CGPoint(x: CGFloat(0.74).absoluteX, y: CGFloat(0.8).absoluteY))
            focusedControl?.setKey(code: GCKeyCode.keyQ.rawValue)
            addLMB(CGPoint(x: CGFloat(0.84).absoluteX, y: CGFloat(0.7).absoluteY))
            focusedControl?.setKey(code: GCKeyCode.keyE.rawValue)
        case "Action RPG":
            addLMB(CGPoint(x: CGFloat(0.84).absoluteX, y: CGFloat(0.82).absoluteY))
            focusedControl?.setKey(code: GCKeyCode.spacebar.rawValue)
            addGesture(.swipe, at: CGPoint(x: CGFloat(0.78).absoluteX, y: CGFloat(0.55).absoluteY))
        default:
            addMouseArea(CGPoint(x: CGFloat(0.7).absoluteX, y: CGFloat(0.45).absoluteY))
            addLMB(CGPoint(x: CGFloat(0.9).absoluteX, y: CGFloat(0.75).absoluteY))
        }
        view.refreshChrome()
    }
}

final class GestureElementModel: ControlModel<GestureMapping> {
    override init(data: GestureMapping) {
        super.init(data: data)
        updateTitle()
    }
    override func setKey(code: Int, name: String) {
        data.keyCode = code
        data.keyName = name
        updateTitle()
    }
    func updateTitle() {
        let name = data.kind == .tapChain ? "Macro · \(data.resolvedMacroSteps.count) steps" : data.kind == .swipe ? "Swipe" : "Pinch"
        button.setTitle("\(data.keyName)\n\(name)", for: .normal)
    }
}

extension EditorController {
    func addLayerControl(at point: CGPoint) {
        saveButtons()
        var map = keymap.currentKeymap
        if map.layers.isEmpty {
            map.layers.append(InputLayer(name: "Combat"))
            keymap.currentKeymap = map
        }
        addLMB(point)
        guard let control = focusedControl as? ButtonModel else { return }
        var options = control.editableOptions
        options.layerSwitcher = true
        options.layerTargetID = map.layers.first?.id
        options.triggerMode = .toggle
        control.editableOptions = options
        control.setKey(code: GCKeyCode.F6.rawValue)
        view.refreshChrome()
        view.refreshSelection()
    }
}

extension EditorController {
    func scheduleTestRefresh() {
        guard editorMode, testMode else { return }
        testRefreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.editorMode, self.testMode else { return }
            self.saveButtons()
            ActionDispatcher.build()
        }
        testRefreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }
}

// New controls remain visible while their first input is captured.
extension EditorController {
    func createPendingButton(at point: CGPoint) {
        finishInputCapture()
        addButton(point)
        pendingInput = focusedControl
        pendingInput?.button.setTitle("Press input", for: .normal)
        motionStartedAt = 0
        motionDistance = 0
        view.refreshChrome()
    }

    func finishInputCapture() {
        pendingInput = nil
        motionStartedAt = 0
        motionDistance = 0
        choosingJoystick = false
        view?.refreshChrome()
    }

    @discardableResult
    func bindPendingInput(name: String) -> Bool {
        guard let pending = pendingInput else { return false }
        guard !choosingJoystick else { return true }
        pending.setKey(name: name)
        finishInputCapture()
        view.refreshSelection()
        return true
    }

    @discardableResult
    func bindPendingInput(code: Int) -> Bool {
        guard let pending = pendingInput else { return false }
        guard !choosingJoystick else { return true }
        guard code == GCKeyCode.keyW.rawValue else {
            pending.setKey(code: code)
            finishInputCapture()
            view.refreshSelection()
            return true
        }
        choosingJoystick = true
        let dialog = UIAlertController(title: "Use W for…", message: nil, preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: "WASD joystick", style: .default) { [weak self, weak pending] _ in
            guard let self = self, let pending = pending, self.pendingInput === pending else { return }
            let point = pending.button.center
            self.focusedControl = pending
            self.removeControl()
            self.addJoystick(point)
            self.view.refreshSelection()
        })
        dialog.addAction(UIAlertAction(title: "Simple W button", style: .default) { [weak self, weak pending] _ in
            guard let self = self, let pending = pending, self.pendingInput === pending else { return }
            pending.setKey(code: code)
            self.finishInputCapture()
            self.view.refreshSelection()
        })
        dialog.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            self?.choosingJoystick = false
        })
        view.parentViewController?.present(dialog, animated: true)
        return true
    }

    func captureMouseMotion(deltaX: CGFloat, deltaY: CGFloat) {
        guard editorMode, !testMode, !choosingJoystick, let pending = pendingInput else { return }
        let now = Date.timeIntervalSinceReferenceDate
        if motionStartedAt == 0 || now - motionStartedAt > 0.3 {
            motionStartedAt = now
            motionDistance = 0
        }
        motionDistance += hypot(deltaX, deltaY)
        guard motionDistance >= 90 else { return }
        let point = pending.button.center
        focusedControl = pending
        removeControl()
        addMouseArea(point)
        view.refreshSelection()
    }
}
