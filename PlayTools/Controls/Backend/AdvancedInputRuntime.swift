import Foundation
import UIKit
import QuartzCore

extension Notification.Name {
    static let inputVisualized = Notification.Name("PlayTools.inputVisualized")
    static let playtoolsHUDChanged = Notification.Name("PlayTools.hudChanged")
}

final class AdvancedInputRuntime {
    static let shared = AdvancedInputRuntime()
    private(set) var testing = false
    private(set) var hudMode = 0
    private var initialized = false
    private var pressedShortcuts = Set<String>()
    private var previews: [GestureAction] = []
    private var hud: GameplayInputHUD?
    private weak var gameWindow: UIWindow?
    private weak var nativeGameWindow: NSObject?
    private var resumeCameraOnFocus = false

    func initialize() {
        guard !initialized, settings.keymapping else { return }
        initialized = true
        let center = NotificationCenter.default
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification,
                     UIScene.willDeactivateNotification,
                     Notification.Name("NSApplicationDidResignActiveNotification"),
                     Notification.Name("NSWindowDidResignKeyNotification"),
                     Notification.Name("NSWindowDidMiniaturizeNotification")] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.changeFocus(false, notification: notification)
            }
        }
        for name in [UIApplication.didBecomeActiveNotification, UIScene.didActivateNotification,
                     Notification.Name("NSApplicationDidBecomeActiveNotification"),
                     Notification.Name("NSWindowDidBecomeKeyNotification")] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                self?.changeFocus(true, notification: notification)
            }
        }
        center.addObserver(forName: UIWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            self?.refreshHUD()
            self?.changeFocus(true, notification: note)
        }
        center.addObserver(forName: .playtoolsKeymapChanged, object: nil, queue: .main) { [weak self] _ in
            self?.refreshHUD()
        }
        center.addObserver(forName: .playtoolsGeometryChanged, object: nil, queue: .main) { [weak self] _ in
            self?.refreshHUD()
        }
        center.addObserver(forName: .inputVisualized, object: nil, queue: .main) { [weak self] notification in
            self?.hud?.record(notification)
        }
        refreshHUD()
    }
    private func changeFocus(_ focused: Bool, notification: Notification) {
        if notification.name.rawValue.hasPrefix("NSWindow") {
            guard let native = nativeGameWindow,
                  let changed = notification.object as? NSObject, native === changed else { return }
        }
        if focused {
            let ownsFocus: Bool
            if EditorController.shared.editorMode {
                ownsFocus = EditorController.shared.editorWindow?.isKeyWindow == true &&
                    UIApplication.shared.applicationState == .active
            } else if let native = nativeGameWindow {
                // NSWindow's public isKeyWindow getter is KVC-compliant.
                ownsFocus = (native.value(forKey: "keyWindow") as? Bool) == true
            } else {
                ownsFocus = gameWindow?.isKeyWindow == true && UIApplication.shared.applicationState == .active
            }
            guard ownsFocus else { return }
            InputRuntimeState.setFocused(true)
            if resumeCameraOnFocus, !EditorController.shared.editorMode,
               settings.keymapping, mode == .arbitraryClick { mode.set(.cameraRotate) }
            resumeCameraOnFocus = false
            refreshHUD()
        } else {
            InputRuntimeState.setFocused(false)
            pressedShortcuts.removeAll()
            keymap.resetHeldLayers()
            ActionDispatcher.invalidateActions()
            resumeCameraOnFocus = resumeCameraOnFocus || mode.cursorHidden()
            if mode.cursorHidden(), !EditorController.shared.editorMode { mode.set(.arbitraryClick) }
        }
    }
    func handleKey(keycode: UInt16, pressed: Bool, isRepeat: Bool) -> Bool {
        guard settings.keymapping, InputRuntimeState.acceptsInput, !(mode == .textInput) else { return false }
        if mode == .editor && EditorController.shared.view?.isEditingText == true { return false }
        let name = KeyCodeNames.virtualCodes[keycode] ?? "Btn"
        if !(mode == .editor) {
            if keymap.handleShortcut(key: name, pressed: pressed) { return true }
            let map = keymap.activeKeymap
            let cursorKey = map.cursorToggleKeyCode.flatMap { KeyCodeNames.keyCodes[$0] }
            let hudKey = map.hudToggleKeyCode.flatMap { KeyCodeNames.keyCodes[$0] }
            if name == cursorKey, !(mode == .off),
               ActionDispatcher.hasButtonBinding(for: name) {
                if !isRepeat { _ = ActionDispatcher.dispatch(key: name, pressed: pressed) }
                return true
            }
            if name == cursorKey || name == hudKey {
                if pressed {
                    if !isRepeat && pressedShortcuts.insert(name).inserted {
                        if name == cursorKey { mode.set(mode.cursorHidden() ? .arbitraryClick : .cameraRotate) }
                        else { cycleHUD() }
                    }
                } else { pressedShortcuts.remove(name) }
                return true
            }
        }
        if mode == .editor && testing {
            if isRepeat { return true }
            return ActionDispatcher.dispatch(key: name, pressed: pressed)
        }
        return false
    }
    func setTesting(_ enabled: Bool) {
        testing = enabled
        ActionDispatcher.invalidateActions()
        ActionDispatcher.build()
        PlayInput.touchQueue.async {
            self.previews.forEach { $0.invalidate() }
            self.previews.removeAll()
            Toucher.simulationOnly = enabled
        }
        refreshHUD()
    }
    func previewGesture(_ gesture: GestureMapping) {
        PlayInput.touchQueue.async {
            self.previews.forEach { $0.invalidate() }
            let action = GestureAction(data: gesture, register: false, preview: true)
            self.previews = [action]
            action.update(pressed: true)
        }
    }
    func cycleHUD() {
        hudMode = (hudMode + 1) % 3
        refreshHUD()
        NotificationCenter.default.post(name: .playtoolsHUDChanged, object: nil, userInfo: ["mode": hudMode])
    }
    func refreshHUD() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.refreshHUD() }
            return
        }
        guard let window = screen.keyWindow else { return }
        if !EditorController.shared.editorMode {
            gameWindow = window
            nativeGameWindow = window.nsWindow
        }
        if hud?.superview !== window {
            hud?.removeFromSuperview()
            let view = GameplayInputHUD(frame: window.bounds)
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
            window.addSubview(view)
            hud = view
        }
        hud?.configure(mode: hudMode, editorOpen: EditorController.shared.editorMode)
    }
}

final class GestureAction: Action {
    private let data: GestureMapping
    private let preview: Bool
    private var timer: DispatchSourceTimer?
    private var ids: [Int?] = [nil, nil]
    private var positions = [CGPoint.zero, CGPoint.zero]
    private var generation: UInt64 = 0
    private var runSerial: UInt64 = 0
    private var pressed = false
    private var steps: [MacroStep] = []
    private var stepIndex = 0
    private var completedCycles = 0
    private var stepStarted: CFTimeInterval?
    private var stepReadyAt: CFTimeInterval = 0

    private var triggerMode: TriggerMode { data.resolvedOptions.triggerMode }

    init(data: GestureMapping, register: Bool = true, preview: Bool = false) {
        self.data = data
        self.preview = preview
        if register {
            let key = data.keyCode == KeyCodeNames.defaultCode ? data.keyName :
                (KeyCodeNames.keyCodes[data.keyCode] ?? data.keyName)
            ActionDispatcher.register(key: key, handler: update)
        }
    }
    deinit {
        timer?.setEventHandler {}
        timer?.cancel()
    }
    func update(pressed: Bool) {
        guard self.pressed != pressed else { return }
        self.pressed = pressed
        if pressed {
            if timer != nil {
                if triggerMode == .toggle { invalidate() }
                return
            }
            start()
        } else if triggerMode == .hold {
            invalidate()
        }
    }
    private func start() {
        runSerial &+= 1
        let serial = runSerial
        generation = InputRuntimeState.generation
        completedCycles = 0
        stepIndex = 0
        stepStarted = nil
        if data.kind == .tapChain {
            steps = data.resolvedMacroSteps
        } else {
            let kind: MacroStepKind = data.kind == .pinch ? .pinch : .swipe
            steps = [MacroStep(kind: kind,
                point: NormalizedPoint(x: data.transform.xCoord, y: data.transform.yCoord),
                endPoint: data.endPoint, durationMS: data.durationMS, easing: data.easing,
                pinchStartRadius: data.pinchStartRadius, pinchEndRadius: data.pinchEndRadius)]
        }
        guard !steps.isEmpty, steps.count <= 128, steps.allSatisfy({ $0.isValid }) else { return }
        stepReadyAt = CACurrentMediaTime() + Double(steps[0].delayMS) / 1000
        let source = DispatchSource.makeTimerSource(queue: PlayInput.touchQueue)
        source.schedule(deadline: .now() + .milliseconds(8), repeating: .milliseconds(8),
                        leeway: .milliseconds(1))
        source.setEventHandler { [weak self] in
            guard let self = self, self.runSerial == serial else { return }
            self.tick()
        }
        timer = source
        source.resume()
    }
    private func tick() {
        guard timer != nil, generation == InputRuntimeState.generation, InputRuntimeState.acceptsInput,
              steps.indices.contains(stepIndex) else {
            invalidate()
            return
        }
        let now = CACurrentMediaTime()
        let step = steps[stepIndex]
        if stepStarted == nil {
            guard now >= stepReadyAt else { return }
            stepStarted = now
            begin(step)
        }
        guard let started = stepStarted else { return }
        let duration = Double(max(0, step.durationMS)) / 1000
        let raw = duration == 0 ? 1 : min(1, (now - started) / duration)
        let progress = eased(raw, curve: step.easing)
        let origin = step.point.cgPoint
        switch step.kind {
        case .tap, .wait:
            break
        case .swipe:
            let end = (step.endPoint ?? step.point).cgPoint
            if data.kind == .swipe, let control = data.controlPoint?.cgPoint {
                let remaining = 1 - progress
                positions[0] = CGPoint(x: remaining * remaining * origin.x +
                    2 * remaining * progress * control.x + progress * progress * end.x,
                    y: remaining * remaining * origin.y + 2 * remaining * progress * control.y +
                    progress * progress * end.y)
            } else {
                positions[0] = CGPoint(x: origin.x + (end.x - origin.x) * progress,
                                       y: origin.y + (end.y - origin.y) * progress)
            }
            if raw > 0 { emit(index: 0, phase: .moved) }
        case .pinch:
            let radius = (step.pinchStartRadius +
                (step.pinchEndRadius - step.pinchStartRadius) * progress).absoluteSize
            positions[0] = CGPoint(x: origin.x - radius, y: origin.y)
            positions[1] = CGPoint(x: origin.x + radius, y: origin.y)
            if raw > 0 {
                emit(index: 0, phase: .moved)
                emit(index: 1, phase: .moved)
            }
        }
        if raw >= 1 { advance(at: now) }
    }
    private func begin(_ step: MacroStep) {
        let origin = step.point.cgPoint
        positions[0] = origin
        switch step.kind {
        case .wait:
            return
        case .tap, .swipe:
            emit(index: 0, phase: .began)
        case .pinch:
            let radius = step.pinchStartRadius.absoluteSize
            positions[0] = CGPoint(x: origin.x - radius, y: origin.y)
            positions[1] = CGPoint(x: origin.x + radius, y: origin.y)
            emit(index: 0, phase: .began)
            emit(index: 1, phase: .began)
        }
    }
    private func advance(at now: CFTimeInterval) {
        endTouches(phase: .ended)
        stepStarted = nil
        stepIndex += 1
        if stepIndex == steps.count {
            completedCycles += 1
            guard MacroPlaybackPolicy.shouldRepeat(completedCycles: completedCycles,
                repeatCount: data.repeatCount, loops: data.loops, triggerMode: triggerMode,
                pressed: pressed, preview: preview) else { finish(); return }
            stepIndex = 0
        }
        stepReadyAt = now + Double(steps[stepIndex].delayMS) / 1000
    }
    private func eased(_ raw: Double, curve: GestureEasing) -> CGFloat {
        switch curve {
        case .linear: return CGFloat(raw)
        case .easeInOut: return CGFloat(raw * raw * (3 - 2 * raw))
        case .easeOut: return CGFloat(1 - pow(1 - raw, 3))
        }
    }
    private func emit(index: Int, phase: UITouch.Phase) {
        let rect = screen.contentRect.insetBy(dx: 1, dy: 1)
        let point = CGPoint(x: min(rect.maxX, max(rect.minX, positions[index].x)),
                            y: min(rect.maxY, max(rect.minY, positions[index].y)))
        let previous = Toucher.simulationOnly
        if preview { Toucher.simulationOnly = true }
        Toucher.touchcam(point: point, phase: phase, tid: &ids[index],
                         actionName: "Gesture", keyName: data.keyName)
        Toucher.simulationOnly = previous
    }
    private func endTouches(phase: UITouch.Phase) {
        for index in ids.indices where ids[index] != nil { emit(index: index, phase: phase) }
    }
    private func finish() {
        runSerial &+= 1
        endTouches(phase: .ended)
        timer?.setEventHandler {}
        timer?.cancel()
        timer = nil
        stepStarted = nil
    }
    func invalidate() {
        runSerial &+= 1
        endTouches(phase: .cancelled)
        timer?.setEventHandler {}
        timer?.cancel()
        timer = nil
        stepStarted = nil
        pressed = false
    }
}

private final class GameplayInputHUD: UIView {
    private var hintMode = 0
    private let touchMarkers = UIView()
    private var activeTouches: [Int: UIVisualEffectView] = [:]
    private var badges: [UIVisualEffectView] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        touchMarkers.frame = bounds
        touchMarkers.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(touchMarkers)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func record(_ notification: Notification) {
        guard !isHidden, hintMode == 0,
              let point = notification.userInfo?["point"] as? CGPoint,
              let id = notification.userInfo?["id"] as? Int,
              let code = notification.userInfo?["phase"] as? Int,
              let phase = UITouch.Phase(rawValue: code) else { return }
        switch phase {
        case .began:
            activeTouches.removeValue(forKey: id)?.removeFromSuperview()
            let marker = UIVisualEffectView(effect: nil)
            EditorGlassStyle.configurePanel(marker, radius: 5, tint: .systemCyan)
            marker.bounds = CGRect(x: 0, y: 0, width: 23, height: 17)
            marker.center = point
            touchMarkers.addSubview(marker)
            activeTouches[id] = marker
        case .moved, .stationary:
            activeTouches[id]?.center = point
        case .ended:
            guard let marker = activeTouches.removeValue(forKey: id) else { return }
            marker.center = point
            // Keep quick taps visible briefly without lowering the glass view's alpha.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak marker] in
                marker?.removeFromSuperview()
            }
        case .cancelled:
            activeTouches.removeValue(forKey: id)?.removeFromSuperview()
        default:
            break
        }
    }

    func configure(mode: Int, editorOpen: Bool) {
        hintMode = mode
        isHidden = mode == 2 || editorOpen
        if mode != 0 || isHidden {
            activeTouches.removeAll()
            touchMarkers.subviews.forEach { $0.removeFromSuperview() }
        }
        badges.forEach { $0.removeFromSuperview() }
        badges.removeAll()
        guard !isHidden else { return }

        let map = keymap.activeKeymap
        let minimal = mode == 1
        let font = UIFont.monospacedSystemFont(ofSize: minimal ? 10 : 12, weight: .medium)
        func badge(_ title: String, _ transform: KeyModelTransform) {
            let label = UILabel()
            label.font = font
            label.text = title
            label.textColor = UIColor.white.withAlphaComponent(minimal ? 0.72 : 0.95)
            label.textAlignment = .center
            let size = label.intrinsicContentSize
            let width = max(26, size.width + (minimal ? 10 : 14))
            let height: CGFloat = minimal ? 18 : 23
            let badge = UIVisualEffectView(effect: nil)
            EditorGlassStyle.configurePanel(badge, radius: minimal ? 5 : 6)
            badge.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            badge.center = CGPoint(x: transform.xCoord.absoluteX, y: transform.yCoord.absoluteY)
            label.frame = badge.bounds
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            badge.contentView.addSubview(label)
            insertSubview(badge, belowSubview: touchMarkers)
            badges.append(badge)
        }
        func bindingName(_ button: Button) -> String {
            button.keyCode == KeyCodeNames.defaultCode ? button.keyName :
                (KeyCodeNames.keyCodes[button.keyCode] ?? button.keyName)
        }
        for button in map.buttonModels { badge(bindingName(button), button.transform) }
        for button in map.draggableButtonModels { badge("Drag · " + bindingName(button), button.transform) }
        for joystick in map.joystickModel {
            let name = JoystickModel.isAnalog(joystick) ? joystick.keyName : joystick.keySummary
            badge(name, joystick.transform)
        }
        for mouse in map.mouseAreaModel where !minimal {
            let activation = mouse.activationKey.flatMap { $0.isEmpty ? nil : $0 }
            badge(activation.map { "Aim · " + $0 } ?? "Aim", mouse.transform)
        }
        for gesture in map.gestureModels { badge(gesture.keyName, gesture.transform) }
    }
}
