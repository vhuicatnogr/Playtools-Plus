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
    private let centerRed = CenterRedIndicator()
    private var centerRedKeyDown = false
    private weak var gameWindow: UIWindow?
    private weak var nativeGameWindow: NSObject?
    private var resumeCameraOnFocus = false
    private var cursorBeforeLayer: ControlModeLiteral?
    private var appliedLayer: String?
    private var appliedProfile: URL?
    private var appliedCursorMode: LayerCursorMode?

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
            self?.applyLayerCursor()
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
            applyLayerCursor(force: true)
            refreshHUD()
        } else {
            InputRuntimeState.setFocused(false)
            centerRed.pause()
            centerRedKeyDown = false
            pressedShortcuts.removeAll()
            keymap.resetHeldLayers()
            ActionDispatcher.invalidateActions()
            resumeCameraOnFocus = resumeCameraOnFocus || mode.cursorHidden()
            if mode.cursorHidden(), !EditorController.shared.editorMode { mode.set(.arbitraryClick) }
        }
    }
    func handleKey(keycode: UInt16, pressed: Bool, isRepeat: Bool, ctrlModified: Bool) -> Bool {
        if keycode == 29 && !pressed && centerRedKeyDown {
            centerRedKeyDown = false
            return true
        }
        guard settings.keymapping, InputRuntimeState.acceptsInput, !(mode == .textInput) else { return false }
        if keycode == 29 && !(mode == .editor) && !EditorController.shared.editorMode && !ctrlModified {
            if !isRepeat && !centerRedKeyDown {
                centerRedKeyDown = true
                centerRed.enabled.toggle()
                refreshHUD()
            }
            return true
        }
        if mode == .editor && EditorController.shared.view?.isEditingText == true { return false }
        let name = KeyCodeNames.virtualCodes[keycode] ?? "Btn"
        if !(mode == .editor) {
            if keymap.handleShortcut(key: name, pressed: pressed, isRepeat: isRepeat) {
                applyLayerCursor()
                return true
            }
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
    func applyLayerCursor(force: Bool = false) {
        guard initialized, InputRuntimeState.acceptsInput, !EditorController.shared.editorMode,
              !(mode == .editor), !(mode == .textInput) else { return }
        let map = keymap.activeKeymap
        let profile = keymap.currentKeymapURL
        let policy = map.layers.first { $0.id == map.activeLayerID }?.cursorMode ?? .inherit
        guard force || appliedLayer != map.activeLayerID || appliedProfile != profile ||
              appliedCursorMode != policy else { return }
        appliedLayer = map.activeLayerID
        appliedProfile = profile
        appliedCursorMode = policy

        if policy == .inherit {
            if let previous = cursorBeforeLayer {
                cursorBeforeLayer = nil
                if !(mode == previous) { mode.set(previous) }
            }
            return
        }
        if cursorBeforeLayer == nil {
            cursorBeforeLayer = mode == .off ? .off : mode.cursorHidden() ? .cameraRotate : .arbitraryClick
        }
        let next: ControlModeLiteral = policy == .locked ? .cameraRotate : .arbitraryClick
        if !(mode == next) { mode.set(next) }
    }

    func applyMacroCommand(_ step: MacroStep, generation: UInt64) {
        DispatchQueue.main.async {
            guard generation == InputRuntimeState.generation, InputRuntimeState.acceptsInput,
                  settings.keymapping, !EditorController.shared.editorMode,
                  !(mode == .editor), !(mode == .textInput) else { return }
            if step.kind == .layer {
                keymap.selectLayer(id: step.targetLayerID)
                self.applyLayerCursor(force: true)
            } else if step.kind == .cursor {
                let lock = step.toggleCursor == true ? !mode.cursorHidden() : step.cursorMode == .locked
                let next: ControlModeLiteral = lock ? .cameraRotate : .arbitraryClick
                if !(mode == next) { mode.set(next) }
            }
        }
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
            let action = GestureAction(data: gesture, register: false, preview: true,
                                       activeLayer: { keymap.activeLayerID })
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
        guard let window = screen.keyWindow else { centerRed.pause(); return }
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
        if !EditorController.shared.editorMode && !(mode == .textInput) && InputRuntimeState.acceptsInput {
            centerRed.show(in: window)
        } else {
            centerRed.pause()
        }
        hud?.hintMode = hudMode
        hud?.isHidden = hudMode == 2 || EditorController.shared.editorMode
        hud?.setNeedsDisplay()
    }
}

private final class CenterRedIndicator {
    var enabled = false
    private var timer: Timer?
    private var inFlight = false
    private var generation = 0
    private weak var window: UIWindow?
    private let badge = UILabel()

    init() {
        badge.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
        badge.textAlignment = .center
        badge.textColor = .white
        badge.layer.cornerRadius = 6
        badge.clipsToBounds = true
        badge.isUserInteractionEnabled = false
        badge.autoresizingMask = [.flexibleLeftMargin, .flexibleBottomMargin]
    }

    func show(in window: UIWindow) {
        guard enabled else { pause(); return }
        if self.window !== window {
            pause()
            self.window = window
            window.addSubview(badge)
        }
        let safe = window.bounds.inset(by: window.safeAreaInsets)
        let width = max(0, min(224, safe.width - 24))
        badge.frame = CGRect(x: safe.maxX - width - 12, y: safe.minY + 12, width: width, height: 29)
        window.bringSubviewToFront(badge)
        guard timer == nil else { return }
        updateStatus(nil, waiting: true)
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.sample()
        }
        sample()
    }

    func pause() {
        generation += 1
        timer?.invalidate()
        timer = nil
        badge.removeFromSuperview()
        window = nil
    }

    private func sample() {
        guard !inFlight else { return }
        guard let nativeWindow = window?.nsWindow,
              let capture = AKInterface.shared?.sampleCenterRed else {
            updateStatus(nil)
            return
        }
        inFlight = true
        let expected = generation
        capture(nativeWindow) { [weak self] result in
            guard let self = self else { return }
            self.inFlight = false
            guard self.generation == expected else { return }
            self.updateStatus(result?.boolValue)
        }
    }

    private func updateStatus(_ match: Bool?, waiting: Bool = false) {
        if let match = match {
            badge.text = editorText(match ? "#FF0000 · Press Y" : "0 · Checking center color")
        } else {
            badge.text = editorText(waiting ? "0 · Starting color check" : "0 · Capture unavailable")
        }
        badge.backgroundColor = match == true ? .red : UIColor(white: 0.12, alpha: 0.92)
    }
}

final class GestureAction: Action {
    private let data: GestureMapping
    private let preview: Bool
    private let activeLayer: () -> String?
    private let applyCommand: ((MacroStep, UInt64) -> Void)?
    private var timer: DispatchSourceTimer?
    private var ids: [Int?] = [nil, nil]
    private var positions = [CGPoint.zero, CGPoint.zero]
    private var generation: UInt64 = 0
    private var runSerial: UInt64 = 0
    private var pressed = false
    private var steps: [MacroStep] = []
    private var stepIndex = 0
    private var completedCycles = 0
    private var completedBurstTaps = 0
    private var stepStarted: CFTimeInterval?
    private var stepReadyAt: CFTimeInterval = 0

    private var triggerMode: TriggerMode { data.resolvedOptions.triggerMode }

    init(data: GestureMapping, register: Bool = true, preview: Bool = false,
         activeLayer: @escaping () -> String? = { nil },
         applyCommand: ((MacroStep, UInt64) -> Void)? = nil) {
        self.data = data
        self.preview = preview
        self.activeLayer = activeLayer
        self.applyCommand = applyCommand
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
        completedBurstTaps = 0
        stepIndex = 0
        stepStarted = nil
        if data.kind == .tapChain {
            steps = data.macroSteps(for: activeLayer())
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
            if step.kind.endsSequence {
                finish()
                if !preview && !Toucher.simulationOnly && step.kind != .stop {
                    applyCommand?(step, generation)
                }
                return
            }
            stepStarted = now
            begin(step)
        }
        guard let started = stepStarted else { return }
        let duration = Double(max(0, step.durationMS)) / 1000
        let raw = duration == 0 ? 1 : min(1, (now - started) / duration)
        let progress = eased(raw, curve: step.easing)
        let origin = step.point.cgPoint
        switch step.kind {
        case .tap, .tapBurst, .wait, .layer, .cursor, .stop:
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
        case .wait, .layer, .cursor, .stop:
            return
        case .tap, .tapBurst, .swipe:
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
        let step = steps[stepIndex]
        if step.kind == .tapBurst {
            completedBurstTaps += 1
            if completedBurstTaps < step.resolvedBurstCount {
                stepReadyAt = now + Double(step.resolvedBurstGapMS) / 1000
                return
            }
            completedBurstTaps = 0
        }
        var delay = 0
        stepIndex += 1
        if stepIndex == steps.count {
            completedCycles += 1
            guard MacroPlaybackPolicy.shouldRepeat(completedCycles: completedCycles,
                repeatCount: data.repeatCount, loops: data.loops, triggerMode: triggerMode,
                pressed: pressed, preview: preview) else { finish(); return }
            stepIndex = 0
            delay = data.repeatGapMS ?? 0
        }
        stepReadyAt = now + Double(delay + steps[stepIndex].delayMS) / 1000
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
    var hintMode = 0
    private var active: [Int: CGPoint] = [:]
    private var trail: [(CGPoint, CFTimeInterval)] = []
    func record(_ notification: Notification) {
        guard let point = notification.userInfo?["point"] as? CGPoint,
              let id = notification.userInfo?["id"] as? Int,
              let phase = notification.userInfo?["phase"] as? Int else { return }
        if phase == UITouch.Phase.ended.rawValue || phase == UITouch.Phase.cancelled.rawValue {
            active.removeValue(forKey: id)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.setNeedsDisplay() }
        } else { active[id] = point }
        trail.append((point, CACurrentMediaTime()))
        if trail.count > 120 { trail.removeFirst(trail.count - 120) }
        setNeedsDisplay()
    }
    override func draw(_ rect: CGRect) {
        guard hintMode != 2, let context = UIGraphicsGetCurrentContext() else { return }
        let map = keymap.activeKeymap
        if let name = map.layers.first(where: { $0.id == map.activeLayerID })?.name {
            let label = String(format: editorText("Layer: %@"), name) as NSString
            let labelAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: UIColor.white
            ]
            let width = min(bounds.width - 24, ceil(label.size(withAttributes: labelAttributes).width) + 16)
            if width > 16 {
                let plate = CGRect(x: bounds.midX - width / 2, y: safeAreaInsets.top + 8, width: width, height: 22)
                UIColor.black.withAlphaComponent(0.65).setFill()
                UIBezierPath(roundedRect: plate, cornerRadius: 5).fill()
                label.draw(in: plate.insetBy(dx: 8, dy: 4), withAttributes: labelAttributes)
            }
        }
        let alpha: CGFloat = hintMode == 1 ? 0.2 : 0.65
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: hintMode == 1 ? 10 : 12, weight: .medium),
            .foregroundColor: UIColor.white.withAlphaComponent(alpha)
        ]
        func badge(_ label: String, _ transform: KeyModelTransform) {
            let point = CGPoint(x: transform.xCoord.absoluteX, y: transform.yCoord.absoluteY)
            let size = (label as NSString).size(withAttributes: attributes)
            let badgeRect = CGRect(x: point.x - size.width / 2 - 5, y: point.y - 10,
                                   width: size.width + 10, height: 20)
            context.setFillColor(UIColor.black.withAlphaComponent(alpha * 0.45).cgColor)
            context.fillEllipse(in: badgeRect)
            (label as NSString).draw(at: CGPoint(x: badgeRect.minX + 5, y: badgeRect.minY + 2),
                                    withAttributes: attributes)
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
        for mouse in map.mouseAreaModel where hintMode == 0 {
            let activation = mouse.activationKey.flatMap { $0.isEmpty ? nil : $0 }
            badge(activation.map { "Aim · " + $0 } ?? "Aim", mouse.transform)
        }
        for gesture in map.gestureModels { badge(gesture.keyName, gesture.transform) }
        guard hintMode == 0 else { return }
        context.setStrokeColor(UIColor.systemTeal.withAlphaComponent(0.8).cgColor)
        context.setLineWidth(2)
        for point in active.values {
            context.strokeEllipse(in: CGRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16))
        }
        let now = CACurrentMediaTime()
        for (point, time) in trail where now - time < 0.5 {
            context.setFillColor(UIColor.systemTeal.withAlphaComponent(CGFloat(0.5 - (now - time))).cgColor)
            context.fillEllipse(in: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4))
        }
    }
}
