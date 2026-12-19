// swiftlint:disable file_length
import Foundation
import UIKit
import CoreGraphics
import QuartzCore

protocol Action { func invalidate() }

/// Pure radial response keeps diagonals and thumbstick magnitudes inside the unit circle.
enum InputResponse {
    static func vector(x: CGFloat, y: CGFloat, options: InputOptions) -> CGVector {
        let length = hypot(x, y)
        let deadzone = min(0.95, max(0, options.deadzone))
        guard length > deadzone, length.isFinite else { return .zero }
        let magnitude = min(1, (min(1, length) - deadzone) / (1 - deadzone))
        let response = options.responseCurve == .exponential ?
            CGFloat(pow(Double(magnitude), Double(max(1, options.responseExponent)))) : magnitude
        return CGVector(dx: x / length * response, dy: y / length * response)
    }
    static func mouseVector(x: CGFloat, y: CGFloat, options: InputOptions) -> CGVector {
        let speed = hypot(x, y)
        guard speed > 0, speed.isFinite else { return .zero }
        let deadzone = min(0.95, max(0, options.deadzone))
        let magnitude = max(0, (speed / 20 - deadzone) / (1 - deadzone))
        let base = min(1, magnitude)
        let curved = options.responseCurve == .exponential ?
            CGFloat(pow(Double(base), Double(max(1, options.responseExponent)))) : base
        let gain = 1 + options.acceleration * min(8, speed / 20)
        let response = (curved + max(0, magnitude - 1)) * 20 * gain
        return CGVector(dx: x / speed * response * options.sensitivityX,
                        dy: y / speed * response * options.sensitivityY)
    }
    static func stickTransition(from start: CGPoint, to target: CGPoint, progress: CGFloat,
                                bend: CGFloat, center: CGPoint, radius: CGFloat) -> CGPoint {
        let fraction = min(1, max(0, progress))
        let blend = fraction * (2 - fraction)
        let flick = bend * 4 * blend * (1 - blend)
        let dx = target.x - start.x
        let dy = target.y - start.y
        let point = CGPoint(x: start.x + dx * blend - dy * flick,
                            y: start.y + dy * blend + dx * flick)
        let x = point.x - center.x
        let y = point.y - center.y
        let distance = hypot(x, y)
        guard distance > radius, distance > 0 else { return point }
        return CGPoint(x: center.x + x * radius / distance, y: center.y + y * radius / distance)
    }

    static func stickWaypoint<R: RandomNumberGenerator>(around target: CGPoint, center: CGPoint,
        radius: CGFloat, jitter: JitterLevel, using generator: inout R) -> CGPoint {
        let dx = target.x - center.x
        let dy = target.y - center.y
        let distance = min(radius, hypot(dx, dy))
        guard jitter != .none, distance > 0 else { return target }
        let angle = atan2(dy, dx) + CGFloat.random(
            in: -jitter.joystickJitterAngle...jitter.joystickJitterAngle, using: &generator)
        let spread = distance * jitter.joystickDepthFraction
        // Sample only valid distances so a full tilt can still vary in depth.
        let depth = CGFloat.random(in: (distance - spread)...min(radius, distance + spread), using: &generator)
        return CGPoint(x: center.x + cos(angle) * depth, y: center.y + sin(angle) * depth)
    }

    static func jitteredClick(at center: CGPoint, diameter: CGFloat, level: JitterLevel) -> CGPoint {
        guard level != .none else { return center }
        let radius = diameter / 2 * level.buttonRadiusFraction
        let playable = screen.contentRect
        // Reject points outside the playable area so edge clicks stay within the game.
        for _ in 0..<32 {
            let x = CGFloat.random(in: -1...1)
            let y = CGFloat.random(in: -1...1)
            guard x * x + y * y <= 1 else { continue }
            let candidate = CGPoint(x: center.x + x * radius, y: center.y + y * radius)
            if playable.contains(candidate) { return candidate }
        }
        return center
    }

    static func bounded(_ point: CGPoint) -> CGPoint {
        let rect = screen.contentRect.insetBy(dx: 1, dy: 1)
        return CGPoint(x: min(rect.maxX, max(rect.minX, point.x)),
                       y: min(rect.maxY, max(rect.minY, point.y)))
    }
}

class ButtonAction: Action {
    let transform: KeyModelTransform
    let options: InputOptions
    let keyName: String
    let jitter: JitterLevel
    var id: Int?
    var pressed = false
    private var tapSerial: UInt64 = 0
    private var activePoint: CGPoint?
    var point: CGPoint { CGPoint(x: transform.xCoord.absoluteX, y: transform.yCoord.absoluteY) }
    var jitterDiameter: CGFloat { max(12, transform.size.absoluteSize) }

    init(data: Button, jitter: JitterLevel?) {
        transform = data.transform
        options = data.options ?? InputOptions()
        keyName = data.keyName
        self.jitter = jitter ?? (options.tapJitter ? .high : .none)
        let key = data.keyCode == KeyCodeNames.defaultCode ? data.keyName :
            (KeyCodeNames.keyCodes[data.keyCode] ?? data.keyName)
        if !options.layerSwitcher { ActionDispatcher.register(key: key, handler: update) }
    }
    func update(pressed: Bool) {
        guard self.pressed != pressed else { return }
        self.pressed = pressed
        switch options.triggerMode {
        case .hold:
            emit(pressed ? .began : .ended)
        case .toggle:
            if pressed { emit(id == nil ? .began : .ended) }
        case .tap, .macro:
            guard pressed, id == nil else { return }
            emit(.began)
            tapSerial &+= 1
            let serial = tapSerial
            PlayInput.touchQueue.asyncAfter(deadline: .now() + .milliseconds(40)) { [weak self] in
                guard let self = self, serial == self.tapSerial else { return }
                self.emit(.ended)
            }
        }
    }
    func emit(_ phase: UITouch.Phase) {
        if phase == .began {
            activePoint = startingPoint()
        }
        Toucher.touchcam(point: activePoint ?? point, phase: phase, tid: &id,
                         actionName: "Button", keyName: keyName)
        if phase == .ended || phase == .cancelled { activePoint = nil }
    }

    func startingPoint() -> CGPoint {
        InputResponse.jitteredClick(at: point, diameter: jitterDiameter, level: jitter)
    }
    func invalidate() {
        tapSerial &+= 1
        emit(.cancelled)
        pressed = false
    }
}

final class DraggableButtonAction: ButtonAction {
    override var jitterDiameter: CGFloat { DragButtonGeometry.triggerDiameter(in: super.jitterDiameter) }

    private static weak var activeDrag: DraggableButtonAction?
    private var releasePoint = CGPoint.zero
    private var temporarilyHidden = false
    override func update(pressed: Bool) {
        guard self.pressed != pressed else { return }
        self.pressed = pressed
        if options.triggerMode == .toggle {
            guard pressed else { return }
            if id != nil {
                finishDrag(phase: .ended)
                return
            }
        } else if !pressed {
            finishDrag(phase: .ended)
            return
        }
        startDrag()
    }

    private func startDrag() {
        Self.activeDrag?.invalidate()
        ActionDispatcher.endPointerAndMouseLookTouches()
        releasePoint = startingPoint()
        Toucher.touchcam(point: releasePoint, phase: .began, tid: &id,
                         actionName: "DraggableButton", keyName: keyName)
        guard id != nil else { return }
        Self.activeDrag = self
        ActionDispatcher.register(key: KeyCodeNames.mouseMove, handler: onMouseMoved, priority: .DRAGGABLE)
        if !mode.cursorHidden() {
            temporarilyHidden = true
            DispatchQueue.main.async { AKInterface.shared?.hideCursor() }
        }
    }
    private func onMouseMoved(_ deltaX: CGFloat, _ deltaY: CGFloat) {
        guard id != nil else { return }
        releasePoint = InputResponse.bounded(CGPoint(x: releasePoint.x + deltaX, y: releasePoint.y - deltaY))
        Toucher.touchcam(point: releasePoint, phase: .moved, tid: &id,
                         actionName: "DraggableButton", keyName: keyName)
    }
    override func invalidate() {
        pressed = false
        finishDrag(phase: .cancelled)
    }

    private func finishDrag(phase: UITouch.Phase) {
        if Self.activeDrag === self {
            Self.activeDrag = nil
            ActionDispatcher.unregister(key: KeyCodeNames.mouseMove)
        }
        Toucher.touchcam(point: releasePoint, phase: phase, tid: &id,
                         actionName: "DraggableButton", keyName: keyName)
        if temporarilyHidden {
            temporarilyHidden = false
            DispatchQueue.main.async { if !mode.cursorHidden() { AKInterface.shared?.unhideCursor() } }
        }
    }
}

class ContinuousJoystickAction: Action {
    let data: Joystick
    let options: InputOptions
    var id: Int?
    private var position = CGPoint.zero
    private var floatingGeneration: UInt64 = 0
    private var targetPosition = CGPoint.zero
    private var renderedPosition = CGPoint.zero
    private var transitionTick: DispatchWorkItem?
    private var transitionGeneration: UInt64 = 0
    private var transitionStarted: CFTimeInterval = 0
    private var transitionOrigin = CGPoint.zero
    private var transitionBend: CGFloat = 0
    private var transitionDuration: TimeInterval = 0
    private var waypoint = CGPoint.zero
    private var random = SystemRandomNumberGenerator()
    private let jitter: JitterLevel
    var center: CGPoint { CGPoint(x: data.transform.xCoord.absoluteX, y: data.transform.yCoord.absoluteY) }
    var radius: CGFloat { data.transform.size.absoluteSize / 2 }
    var jitterRadius: CGFloat { radius }
    init(data: Joystick, jitter: JitterLevel) {
        self.data = data
        self.jitter = jitter
        options = data.options ?? InputOptions()
        position = center
        if data.keyName == KeyCodeNames.mouseMove {
            ActionDispatcher.register(key: data.keyName, handler: mouseUpdate)
        } else { ActionDispatcher.register(key: data.keyName, handler: thumbstickUpdate) }
    }
    func thumbstickUpdate(_ deltaX: CGFloat, _ deltaY: CGFloat) {
        let value = InputResponse.vector(x: deltaX, y: deltaY, options: options)
        let magnitude = hypot(value.dx, value.dy)
        let scale: CGFloat = magnitude >= options.sprintThreshold ? 1 : options.walkRadius
        update(CGPoint(x: center.x + value.dx * radius * scale, y: center.y - value.dy * radius * scale))
    }
    func mouseUpdate(_ deltaX: CGFloat, _ deltaY: CGFloat) {
        position.x += deltaX
        position.y -= deltaY
        let distance = hypot(position.x - center.x, position.y - center.y)
        if distance > radius && distance > 0 {
            position = CGPoint(x: center.x + (position.x - center.x) * radius / distance,
                               y: center.y + (position.y - center.y) * radius / distance)
        }
        let divisor = max(1, radius)
        thumbstickUpdate((position.x - center.x) / divisor, (center.y - position.y) / divisor)
    }
    func update(_ point: CGPoint) {
        if hypot(point.x - center.x, point.y - center.y) < 0.5 { stopTouch(); return }
        let point = InputResponse.bounded(point)
        if jitter != .none {
            updateSmoothedTouch(toward: point)
            return
        }
        targetPosition = point
        if id == nil {
            let floating = (data.mode ?? Joystick.defaultMode) == .FLOATING
            Toucher.touchcam(point: floating ? center : point, phase: .began, tid: &id,
                             actionName: "Joystick", keyName: data.keyName)
            if floating {
                floatingGeneration &+= 1
                let serial = floatingGeneration
                let generation = InputRuntimeState.generation
                PlayInput.touchQueue.asyncAfter(deadline: .now() + .milliseconds(24)) { [weak self] in
                    guard let self = self, serial == self.floatingGeneration,
                          generation == InputRuntimeState.generation, self.id != nil else { return }
                    self.move(self.targetPosition)
                }
            }
        } else { move(point) }
    }
    private func updateSmoothedTouch(toward point: CGPoint) {
        if id == nil {
            renderedPosition = InputResponse.bounded(center)
            Toucher.touchcam(point: renderedPosition, phase: .began, tid: &id,
                             actionName: "Joystick", keyName: data.keyName)
        } else if targetPosition == point {
            return
        }
        guard id != nil else { return }
        targetPosition = point
        transitionOrigin = renderedPosition
        waypoint = InputResponse.stickWaypoint(around: point, center: center, radius: jitterRadius,
                                               jitter: jitter, using: &random)
        transitionBend = CGFloat.random(in: -0.1...0.1, using: &random)
        transitionStarted = CACurrentMediaTime()
        transitionDuration = jitter.joystickTransitionDuration
        transitionGeneration = InputRuntimeState.generation
        transitionTick?.cancel()
        scheduleTransitionTick()
    }

    private func scheduleTransitionTick() {
        let tick = DispatchWorkItem { [weak self] in self?.advanceTransition() }
        transitionTick = tick
        PlayInput.touchQueue.asyncAfter(deadline: .now() + .milliseconds(12), execute: tick)
    }

    private func advanceTransition() {
        transitionTick = nil
        guard transitionGeneration == InputRuntimeState.generation, id != nil else { return }
        let now = CACurrentMediaTime()
        let progress = CGFloat((now - transitionStarted) / transitionDuration)
        let point = InputResponse.stickTransition(from: transitionOrigin, to: waypoint,
            progress: progress, bend: transitionBend, center: center, radius: jitterRadius)
        let bounded = InputResponse.bounded(point)
        if bounded != renderedPosition {
            renderedPosition = bounded
            move(bounded)
        }
        guard id != nil else { return }
        if progress >= 1 {
            transitionOrigin = renderedPosition
            waypoint = InputResponse.stickWaypoint(around: targetPosition, center: center, radius: jitterRadius,
                                                   jitter: jitter, using: &random)
            transitionBend = 0
            transitionStarted = now
            // Mix short flicks with slower movement between samples.
            transitionDuration = Bool.random(using: &random) ?
                Double.random(in: 0.025...0.065, using: &random) : Double.random(in: 0.085...0.22, using: &random)
        }
        scheduleTransitionTick()
    }

    private func move(_ point: CGPoint) {
        Toucher.touchcam(point: point, phase: .moved, tid: &id, actionName: "Joystick", keyName: data.keyName)
    }
    private func stopTouch() {
        floatingGeneration &+= 1
        transitionTick?.cancel()
        transitionTick = nil
        Toucher.touchcam(point: jitter == .none ? center : renderedPosition, phase: .ended, tid: &id,
                         actionName: "Joystick", keyName: data.keyName)
    }
    func invalidate() {
        stopTouch()
        position = center
    }
}
final class JoystickAction: ContinuousJoystickAction {
    private var keyPressed = [Bool](repeating: false, count: 4)
    private var modifierHeld = false
    override var jitterRadius: CGFloat { radius * max(1, options.keyboardModifiedRadius) }
    override init(data: Joystick, jitter: JitterLevel) {
        super.init(data: data, jitter: jitter)
        let codes = [data.upKeyCode, data.downKeyCode, data.leftKeyCode, data.rightKeyCode]
        let directionNames = codes.map { KeyCodeNames.keyCodes[$0] }
        var bindings = Set(directionNames.compactMap { $0 })
        if !options.sprintKey.isEmpty { bindings.insert(options.sprintKey) }
        for name in bindings {
            ActionDispatcher.register(key: name) { [weak self] pressed in
                guard let self = self else { return }
                // Apply every matching direction before emitting a single touch update.
                // A repeated binding such as A A S D must begin at its combined vector.
                for index in directionNames.indices where directionNames[index] == name {
                    self.keyPressed[index] = pressed
                }
                if name == self.options.sprintKey { self.modifierHeld = pressed }
                self.refresh()
            }
        }
    }
    private func refresh() {
        let x: CGFloat = (keyPressed[3] ? 1 : 0) - (keyPressed[2] ? 1 : 0)
        let y: CGFloat = (keyPressed[1] ? 1 : 0) - (keyPressed[0] ? 1 : 0)
        let value = InputResponse.vector(x: x, y: y, options: options)
        let scale = modifierHeld ? options.keyboardModifiedRadius : options.walkRadius
        super.update(CGPoint(x: center.x + value.dx * radius * scale,
                             y: center.y + value.dy * radius * scale))
    }
    override func invalidate() {
        keyPressed = [Bool](repeating: false, count: 4)
        modifierHeld = false
        super.invalidate()
    }
}

final class CameraAction: Action {
    private let data: MouseArea
    private let options: InputOptions
    private let swipeMove: SwipeAction
    private let swipeScale1 = SwipeAction(actionName: "Zoom1", keyName: "ScrollWheel")
    private let swipeScale2 = SwipeAction(actionName: "Zoom2", keyName: "ScrollWheel")
    private var center: CGPoint { CGPoint(x: data.transform.xCoord.absoluteX, y: data.transform.yCoord.absoluteY) }
    private static weak var mouseOverride: CameraAction?
    private var activationPressed: Bool
    private var activationKeyDown = false
    init(data: MouseArea) {
        self.data = data
        options = data.resolvedOptions
        activationPressed = data.activationKey == nil
        swipeMove = SwipeAction(actionName: "Camera", keyName: data.keyName)
        swipeMove.recenterMargin = options.recenterMargin
        if let activationKey = data.activationKey {
            ActionDispatcher.register(key: activationKey, handler: activationUpdated)
        } else {
            ActionDispatcher.register(key: data.keyName, handler: moveUpdated, priority: .CAMERA)
        }
        ActionDispatcher.register(key: KeyCodeNames.scrollWheelScale, handler: scaleUpdated)

    }
    private func moveUpdated(_ deltaX: CGFloat, _ deltaY: CGFloat) {
        guard activationPressed else { return }
        let movement = InputResponse.mouseVector(x: deltaX, y: deltaY, options: options)
        swipeMove.move(from: { self.center }, deltaX: movement.dx, deltaY: movement.dy)
    }
    private func activationUpdated(_ pressed: Bool) {
        guard activationKeyDown != pressed else { return }
        activationKeyDown = pressed
        if options.triggerMode == .toggle {
            guard pressed else { return }
            activationPressed.toggle()
        } else {
            activationPressed = pressed
        }
        if activationPressed {
            if let previous = Self.mouseOverride, previous !== self { previous.deactivate() }
            ActionDispatcher.endPointerAndMouseLookTouches()
            Self.mouseOverride = self
            ActionDispatcher.register(key: data.keyName, handler: moveUpdated, priority: .ACTIVATED_CAMERA)
        } else {
            deactivate()
        }
    }

    private func deactivate() {
        activationPressed = false
        if Self.mouseOverride === self {
            Self.mouseOverride = nil
            ActionDispatcher.unregister(key: data.keyName, priority: .ACTIVATED_CAMERA)
        }
        endTouches()
    }

    func endTouches() {
        swipeMove.doLiftOff()
        swipeScale1.doLiftOff()
        swipeScale2.doLiftOff()
    }

    private func scaleUpdated(_ deltaX: CGFloat, _ deltaY: CGFloat) {
        guard activationPressed,
              ActionDispatcher.getDispatchPriority(key: KeyCodeNames.mouseMove) != .DRAGGABLE,
              Self.mouseOverride == nil || Self.mouseOverride === self else { return }
        let rect = screen.contentRect
        swipeScale1.move(from: { CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.3) },
                         deltaX: 0, deltaY: deltaY)
        swipeScale2.move(from: { CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.7) },
                         deltaX: 0, deltaY: -deltaY)
        if swipeScale2.location.y - swipeScale1.location.y < rect.height * 0.05 {
            swipeScale1.doLiftOff()
            swipeScale2.doLiftOff()
        }
    }
    func invalidate() {
        activationKeyDown = false
        if Self.mouseOverride === self {
            Self.mouseOverride = nil
            ActionDispatcher.unregister(key: data.keyName, priority: .ACTIVATED_CAMERA)
        }
        activationPressed = data.activationKey == nil
        swipeMove.invalidate()
        swipeScale1.invalidate()
        swipeScale2.invalidate()
    }
}

final class SwipeAction: Action {
    private(set) var location = CGPoint.zero
    private var id: Int?
    private let actionName: String
    private let keyName: String
    private var idleWork: DispatchWorkItem?
    private var serial: UInt64 = 0
    var recenterMargin: CGFloat = 0.06
    init(actionName: String, keyName: String) {
        self.actionName = actionName
        self.keyName = keyName
    }
    deinit { idleWork?.cancel() }
    func move(from origin: () -> CGPoint?, deltaX: CGFloat, deltaY: CGFloat) {
        guard deltaX.isFinite, deltaY.isFinite, deltaX != 0 || deltaY != 0,
              InputRuntimeState.acceptsInput else { return }
        let bounds = screen.contentRect
        let margin = min(bounds.width, bounds.height) * min(0.25, max(0.01, recenterMargin))
        let movementRect = bounds.insetBy(dx: margin, dy: margin)
        let predicted = CGPoint(x: location.x + deltaX, y: location.y - deltaY)
        if id != nil && !movementRect.contains(predicted) { doLiftOff() }
        if id == nil {
            guard let origin = origin() else { return }
            location = CGPoint(x: min(movementRect.maxX, max(movementRect.minX, origin.x)),
                               y: min(movementRect.maxY, max(movementRect.minY, origin.y)))
            Toucher.touchcam(point: location, phase: .began, tid: &id,
                             actionName: actionName, keyName: keyName)
        }
        location = InputResponse.bounded(CGPoint(x: location.x + deltaX, y: location.y - deltaY))
        Toucher.touchcam(point: location, phase: .moved, tid: &id, actionName: actionName, keyName: keyName)
        serial &+= 1
        let token = serial
        let generation = InputRuntimeState.generation
        idleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, token == self.serial,
                  generation == InputRuntimeState.generation else { return }
            self.doLiftOff()
        }
        idleWork = work
        PlayInput.touchQueue.asyncAfter(deadline: .now() + .milliseconds(90), execute: work)
    }
    func doLiftOff() {
        serial &+= 1
        idleWork?.cancel()
        idleWork = nil
        Toucher.touchcam(point: location, phase: .ended, tid: &id, actionName: actionName, keyName: keyName)
    }
    func invalidate() {
        serial &+= 1
        idleWork?.cancel()
        idleWork = nil
        Toucher.touchcam(point: location, phase: .cancelled, tid: &id, actionName: actionName, keyName: keyName)
    }
}

final class FakeMouseAction: Action {
    private var id: Int?
    private var position = CGPoint.zero
    private let scroll = SwipeAction(actionName: "PointerScroll", keyName: "ScrollWheel")
    init() {
        ActionDispatcher.register(key: KeyCodeNames.fakeMouse, handler: buttonPressHandler)
        ActionDispatcher.register(key: KeyCodeNames.fakeMouse, handler: buttonLiftHandler)
        ActionDispatcher.register(key: KeyCodeNames.scrollWheelDrag, handler: scrollHandler)
    }
    private func scrollHandler(_ deltaX: CGFloat, _ deltaY: CGFloat) {
        var origin: CGPoint?
        DispatchQueue.main.sync { origin = TouchscreenMouseEventAdapter.cursorPos() }
        scroll.move(from: { origin }, deltaX: deltaX * 4, deltaY: -deltaY * 4)
    }
    private func buttonPressHandler(_ x: CGFloat, _ y: CGFloat) {
        position = CGPoint(x: x, y: y)
        Toucher.touchcam(point: position, phase: .began, tid: &id,
                         actionName: "Pointer", keyName: "LMB")
        ActionDispatcher.register(key: KeyCodeNames.fakeMouse, handler: movementHandler, priority: .DRAGGABLE)
    }
    private func buttonLiftHandler(_ pressed: Bool) {
        guard !pressed else { return }
        Toucher.touchcam(point: position, phase: .ended, tid: &id, actionName: "Pointer", keyName: "LMB")
        ActionDispatcher.unregister(key: KeyCodeNames.fakeMouse)
    }
    private func movementHandler(_ x: CGFloat, _ y: CGFloat) {
        position = InputResponse.bounded(CGPoint(x: x, y: y))
        Toucher.touchcam(point: position, phase: .moved, tid: &id, actionName: "Pointer", keyName: "LMB")
    }
    func invalidate() {
        scroll.invalidate()
        ActionDispatcher.unregister(key: KeyCodeNames.fakeMouse)
        Toucher.touchcam(point: position, phase: .cancelled, tid: &id, actionName: "Pointer", keyName: "LMB")
    }
}
