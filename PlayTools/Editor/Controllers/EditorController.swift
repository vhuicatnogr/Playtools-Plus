import GameController
import UIKit

let editor = EditorController.shared

class EditorController {

    static let shared = EditorController()

    let lock = NSLock()

    var focusedControl: ControlElement?
    var testMode = false
    var testRefreshWork: DispatchWorkItem?
    var captureShortcut: String?
    weak var pendingInput: ControlElement?
    var motionStartedAt: TimeInterval = 0
    var motionDistance: CGFloat = 0
    var choosingJoystick = false

    var editorWindow: UIWindow?
    weak var previousWindow: UIWindow?
    var controls: [ControlElement] = []
    var view: EditorView! {editorWindow?.rootViewController?.view as? EditorView}

    private func initWindow() -> UIWindow {
        let window = UIWindow(windowScene: screen.windowScene!)
        window.backgroundColor = .clear
        window.rootViewController = EditorViewController(nibName: nil, bundle: nil)
        return window
    }

    private func captureGlassBackdrop(from window: UIWindow?) -> UIImage? {
        guard #available(iOS 26.0, macCatalyst 26.0, *),
              !UIAccessibility.isReduceTransparencyEnabled,
              let window = window, !window.bounds.isEmpty else { return nil }

        let size = window.bounds.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(window.screen.scale, 1)
        var captured = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            captured = window.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)
        }
        return captured ? image : nil
    }

    func addControlToView(control: ControlElement) {
        view.inspector.close()
        controls.append(control)
        view.addSubview(control.button)
        updateFocus(button: control.button)
        scheduleTestRefresh()
    }

    public func updateFocus(button: Element) {
        view.endEditing(true)
        if focusedControl?.button !== button { view.inspector.close() }
        view.setNeedsFocusUpdate()
        view.updateFocusIfNeeded()
        for cntrl in controls {
            cntrl.focus(false)
        }

        if let mod = button.model {
            mod.focus(true)
            focusedControl = mod
        }
        view.refreshSelection()
    }

    public func switchMode() {
        lock.lock()
        if editorMode {
            EditorCircleMenu.shared.hide()
            saveButtons()
            AdvancedInputRuntime.shared.setTesting(false)
            testMode = false
            testRefreshWork?.cancel()
            captureShortcut = nil
            pendingInput = nil
            choosingJoystick = false
            view?.stopObserving()
            controls.removeAll()
            editorWindow?.isHidden = true
            editorWindow?.windowScene = nil
            editorWindow?.rootViewController = nil
            // menu still holds this object until next responder hit test
            editorWindow = nil
            previousWindow?.makeKeyAndVisible()
            focusedControl = nil
        } else {
            keymap.resetHeldLayers()
            previousWindow = screen.keyWindow
            // Put the backdrop behind the glass in the same window as the editor.
            let backdrop = captureGlassBackdrop(from: previousWindow)
            editorWindow = initWindow()
            view.setGlassBackdrop(backdrop)
            editorWindow?.makeKeyAndVisible()
            showButtons()
            view.refreshChrome()
        }
        lock.unlock()
    }

    var editorMode: Bool { !(editorWindow?.isHidden ?? true)}

    public func setKey(_ code: Int) {
        if editorMode {
            handleEditorKey(code)
        }
    }

    public func setKey(_ name: String) {
        if editorMode {
            if testMode { return }
            if bindPendingInput(name: name) { return }
            if name != "Mouse" || focusedControl is MouseAreaModel
                || focusedControl is JoystickModel
                || focusedControl is DraggableButtonModel {
                focusedControl?.setKey(name: name)
                view.refreshSelection()
            }
        }
    }

    public func removeControl() {
        guard let control = selectedEditingControl else { return }
        controls.removeAll { $0 === control }
        control.remove()
        if pendingInput === control { finishInputCapture() }
        focusedControl = nil
        view.refreshSelection()
        scheduleTestRefresh()
    }

    func showButtons() {
        for button in keymap.activeKeymap.draggableButtonModels {
            let ctrl = DraggableButtonModel(data: button)
            addControlToView(control: ctrl)
        }
        for joystick in keymap.activeKeymap.joystickModel {
            let ctrl = JoystickModel(data: joystick)
            addControlToView(control: ctrl)
        }
        for mouse in keymap.activeKeymap.mouseAreaModel {
            let ctrl =
                MouseAreaModel(data: mouse)
            addControlToView(control: ctrl)
        }
        for button in keymap.activeKeymap.buttonModels {
            let ctrl = ButtonModel(data: button)
            addControlToView(control: ctrl)
        }
        keymap.activeKeymap.gestureModels.forEach { addControlToView(control: GestureElementModel(data: $0)) }
    }

    func saveButtons() {
        var keymapData = keymap.activeKeymap
        keymapData.buttonModels = []
        keymapData.draggableButtonModels = []
        keymapData.joystickModel = []
        keymapData.mouseAreaModel = []
        keymapData.gestureModels = []
        controls.forEach {
            // Provisional controls are saved only after an input has been assigned.
            if $0 === pendingInput { return }
            switch $0 {
            case let model as JoystickModel:
                keymapData.joystickModel.append(model.save())
            // subclasses must be checked first
            case let model as DraggableButtonModel:
                keymapData.draggableButtonModels.append(model.save())
            case let model as MouseAreaModel:
                keymapData.mouseAreaModel.append(model.save())
            case let model as ButtonModel:
                keymapData.buttonModels.append(model.save())
            case let model as GestureElementModel:
                keymapData.gestureModels.append(model.data)
            default:
                break
            }
        }
        if keymapData.referenceAspectRatio == nil {
            let rect = screen.unfittedContentRect
            keymapData.referenceAspectRatio = rect.width / max(1, rect.height)
        }
        keymap.activeKeymap = keymapData
    }

    public func addJoystick(_ center: CGPoint) {
        if editorMode {
            addControlToView(control: JoystickModel(data: Joystick(
                upKeyCode: GCKeyCode.keyW.rawValue,
                rightKeyCode: GCKeyCode.keyD.rawValue,
                downKeyCode: GCKeyCode.keyS.rawValue,
                leftKeyCode: GCKeyCode.keyA.rawValue,
                keyName: "Keyboard",
                transform: KeyModelTransform(
                    size: 0.20, xCoord: center.x.relativeX, yCoord: center.y.relativeY
                ),
                mode: .FIXED
            )))
        }
    }

    private func addButton(keyCode: Int, point: CGPoint) {
        if editorMode {
            addControlToView(control: ButtonModel(data: Button(
                keyCode: keyCode,
                keyName: KeyCodeNames.keyCodes[keyCode] ?? "Btn",
                transform: KeyModelTransform(
                    size: 0.05, xCoord: point.x.relativeX, yCoord: point.y.relativeY
                )
            )))
        }
    }

    public func addButton(_ toPoint: CGPoint) {
        self.addLMB(toPoint)
    }

    public func addLMB(_ toPoint: CGPoint) {
        self.addButton(keyCode: -1, point: toPoint)
    }

    public func addMouseJoystick(_ center: CGPoint) {
        if editorMode {
            addControlToView(
                control: JoystickModel(
                    data: Joystick(
                        upKeyCode: GCKeyCode.keyW.rawValue,
                        rightKeyCode: GCKeyCode.keyD.rawValue,
                        downKeyCode: GCKeyCode.keyS.rawValue,
                        leftKeyCode: GCKeyCode.keyA.rawValue,
                        keyName: "Mouse",
                        transform: KeyModelTransform(
                            size: 0.20, xCoord: center.x.relativeX, yCoord: center.y.relativeY
                        ),
                        mode: .FIXED
                    )
                )
            )
        }
    }

    public func addMouseArea(_ center: CGPoint) {
        if editorMode {
            addControlToView(control: MouseAreaModel(data: MouseArea(
                keyName: "Mouse",
                transform: KeyModelTransform(
                    size: 0.25, xCoord: center.x.relativeX, yCoord: center.y.relativeY
                )
            )))
        }
    }

    public func addDraggableButton(_ center: CGPoint, _ keyCode: Int) {
        if editorMode {
            addControlToView(control: DraggableButtonModel(data: Button(
                keyCode: keyCode,
                keyName: "Mouse",
                transform: KeyModelTransform(
                    size: 0.15, xCoord: center.x.relativeX, yCoord: center.y.relativeY
                )
            )))
        }
    }

    func updateEditorText(_ str: String) {
        view.label?.text = str
    }
}




