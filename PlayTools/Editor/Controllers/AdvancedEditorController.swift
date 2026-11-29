import GameController
import UIKit

extension EditorController {
    var selectedEditingControl: ControlElement? {
        if let child = focusedControl as? ChildButtonModel { return child.parent.button.model }
        return focusedControl
    }
    func handleEditorKey(_ code: Int) {
        if let target = captureShortcut {
            saveButtons()
            if target == "layer" {
                keymap.updateLayerShortcut(id: keymap.currentKeymap.activeLayerID, hotkey: code,
                                           hold: view.chrome.layerHoldSwitch.isOn)
            } else {
                var map = keymap.currentKeymap
                if target == "cursor" { map.cursorToggleKeyCode = code } else { map.hudToggleKeyCode = code }
                keymap.currentKeymap = map
            }
            captureShortcut = nil
            view.refreshChrome()
            return
        }
        if testMode { view.previewKey(code); return }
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
        button.setTitle("\(data.keyName)\n\(data.kind.rawValue)", for: .normal)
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
