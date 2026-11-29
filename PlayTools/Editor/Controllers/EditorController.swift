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

    func addControlToView(control: ControlElement) {
        controls.append(control)
        view.addSubview(control.button)
        updateFocus(button: control.button)
        scheduleTestRefresh()
    }

    public func updateFocus(button: Element) {
        view.endEditing(true)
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
            view?.stopObserving()
            controls.removeAll()
            editorWindow?.isHidden = true
            editorWindow?.windowScene = nil
            editorWindow?.rootViewController = nil
            // menu still holds this object until next responder hit test
            editorWindow = nil
            previousWindow?.makeKeyAndVisible()
            focusedControl = nil
            Toast.showHint(title: NSLocalizedString("hint.keymapSaved",
                                                    tableName: "Playtools", value: "Keymap Saved", comment: ""))
        } else {
            keymap.resetHeldLayers()
            previousWindow = screen.keyWindow
            editorWindow = initWindow()
            editorWindow?.makeKeyAndVisible()
            showButtons()
            view.refreshChrome()
            Toast.showHint(title: NSLocalizedString("hint.keymappingEditor.title",
                                                    tableName: "Playtools", value: "Keymapping Editor", comment: ""),
                           text: [NSLocalizedString("hint.keymappingEditor.content",
                                                    tableName: "Playtools",
                                value: "Click a button to edit its position or key bind\n"
                                        + "Click an empty area to open input menu", comment: "")],
                           notification: NSNotification.Name.playtoolsCursorWillHide)
        }
//        Toast.showOver(msg: "\(UIApplication.shared.windows.count)")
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




