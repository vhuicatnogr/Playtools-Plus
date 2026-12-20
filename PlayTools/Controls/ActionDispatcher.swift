import Foundation
import UIKit

public enum ActionDispatchPriority: Int, CaseIterable {
    case DRAGGABLE = 0
    case ACTIVATED_CAMERA = 3
    case DEFAULT = 1
    case CAMERA = 2
}

/// Mapping registration is locked; all actions execute exclusively on touchQueue.
public class ActionDispatcher {
    private static var actions: [Action] = []
    private struct ButtonHandler {
        let isEnabled: () -> Bool
        let update: (Bool) -> Void
    }

    private static var buttonHandlers: [String: [ButtonHandler]] = [:]
    private static var directionHandlers: [Int: [String: (CGFloat, CGFloat) -> Void]] = [:]
    private static let handlerLock = NSRecursiveLock()
    static public var cursorHideNecessary = true

    private static func clear() {
        InputRuntimeState.invalidatePendingInput()
        actions.forEach { $0.invalidate() }
        Toucher.cancelAll()
        actions.removeAll()
        handlerLock.lock()
        buttonHandlers.removeAll()
        directionHandlers.removeAll()
        handlerLock.unlock()
    }

    static public func build() {
        InputRuntimeState.invalidatePendingInput()
        PlayInput.touchQueue.async { buildOnTouchQueue() }
    }
    private static func buildOnTouchQueue() {
        clear()
        guard settings.keymapping else { return }
        let map = keymap.activeKeymap
        guard map.version.hasPrefix("2.") || map.version.hasPrefix("3.") else { return }
        actions.append(FakeMouseAction())
        for button in map.buttonModels { actions.append(ButtonAction(data: button, jitter: map.buttonJitter)) }
        for button in map.draggableButtonModels { actions.append(DraggableButtonAction(data: button, jitter: map.buttonJitter)) }
        for mouse in map.mouseAreaModel { actions.append(CameraAction(data: mouse)) }
        for joystick in map.joystickModel {
            if JoystickModel.isAnalog(joystick) { actions.append(ContinuousJoystickAction(data: joystick, jitter: map.joystickJitter)) }
            else { actions.append(JoystickAction(data: joystick, jitter: map.joystickJitter)) }
        }
        let globalMacros = map.activeLayerID == nil ? [] : keymap.currentKeymap.gestureModels.filter {
            $0.kind == .tapChain && $0.availableInAllLayers == true
        }
        for gesture in map.gestureModels + globalMacros {
            actions.append(GestureAction(data: gesture, buttonJitter: map.buttonJitter, activeLayer: { map.activeLayerID },
                applyCommand: { step, generation in
                    AdvancedInputRuntime.shared.applyMacroCommand(step, generation: generation)
                },
                canStart: { key in
                    !gesture.requiresHold || !KeyCodeNames.isMouseButton(key) || mode.cursorHidden()
                }))
        }
        cursorHideNecessary =
            (getDispatchPriority(key: KeyCodeNames.leftMouseButton) ?? .DRAGGABLE) != .DRAGGABLE ||
            (getDispatchPriority(key: KeyCodeNames.mouseMove) ?? .DRAGGABLE) != .DRAGGABLE
    }

    static public func register(key: String, handler: @escaping (Bool) -> Void) {
        register(key: key, isEnabled: { true }, handler: handler)
    }

    static func register(key: String, isEnabled: @escaping () -> Bool, handler: @escaping (Bool) -> Void) {
        handlerLock.lock()
        defer { handlerLock.unlock() }
        buttonHandlers[key, default: []].append(ButtonHandler(isEnabled: isEnabled, update: handler))
    }
    static public func register(key: String, handler: @escaping (CGFloat, CGFloat) -> Void,
                                priority: ActionDispatchPriority = .DEFAULT) {
        handlerLock.lock()
        defer { handlerLock.unlock() }
        directionHandlers[priority.rawValue, default: [:]][key] = handler
    }
    static public func unregister(key: String) {
        unregister(key: key, priority: .DRAGGABLE)
    }

    static func unregister(key: String, priority: ActionDispatchPriority) {
        handlerLock.lock()
        defer { handlerLock.unlock() }
        directionHandlers[priority.rawValue]?.removeValue(forKey: key)
    }

    static public func invalidateActions() {
        InputRuntimeState.invalidatePendingInput()
        PlayInput.touchQueue.async {
            actions.forEach { $0.invalidate() }
            Toucher.cancelAll()
        }
    }
    static public func invalidateNonButtonActions() { invalidateActions() }
    static public func getDispatchPriority(key: String) -> ActionDispatchPriority? {
        handlerLock.lock()
        defer { handlerLock.unlock() }
        for priority in ActionDispatchPriority.allCases where directionHandlers[priority.rawValue]?[key] != nil {
            return priority
        }
        return buttonHandlers[key] == nil ? nil : .DEFAULT
    }
    static func hasButtonBinding(for key: String) -> Bool {
        handlerLock.lock()
        defer { handlerLock.unlock() }
        return buttonHandlers[key]?.isEmpty == false
    }
    static public func dispatch(key: String, pressed: Bool) -> Bool {
        handlerLock.lock()
        let registered = buttonHandlers[key] ?? []
        handlerLock.unlock()
        let handlers = registered.filter { $0.isEnabled() }
        guard !handlers.isEmpty, InputRuntimeState.acceptsInput else { return false }
        let generation = InputRuntimeState.generation
        PlayInput.touchQueue.async {
            guard generation == InputRuntimeState.generation, InputRuntimeState.acceptsInput else { return }
            handlers.forEach { handler in
                if handler.isEnabled() { handler.update(pressed) }
            }
        }
        return true
    }
    static func endPointerAndMouseLookTouches() {
        for action in actions {
            if let camera = action as? CameraAction { camera.endTouches() }
            if let pointer = action as? FakeMouseAction { pointer.invalidate() }
        }
    }

    static public func dispatch(key: String, valueX: CGFloat, valueY: CGFloat) -> Bool {
        dispatchDirection(key: key, valueX: valueX, valueY: valueY, overridesOnly: false)
    }

    static func dispatchDirection(key: String, valueX: CGFloat, valueY: CGFloat, overridesOnly: Bool) -> Bool {
        guard directionHandler(for: key, overridesOnly: overridesOnly) != nil,
              InputRuntimeState.acceptsInput else { return false }
        let generation = InputRuntimeState.generation
        PlayInput.touchQueue.async {
            guard generation == InputRuntimeState.generation, InputRuntimeState.acceptsInput else { return }
            directionHandler(for: key, overridesOnly: overridesOnly)?(valueX, valueY)
        }
        return true
    }

    private static func directionHandler(for key: String, overridesOnly: Bool) -> ((CGFloat, CGFloat) -> Void)? {
        handlerLock.lock()
        defer { handlerLock.unlock() }
        for priority in ActionDispatchPriority.allCases {
            if overridesOnly && priority != .DRAGGABLE && priority != .ACTIVATED_CAMERA { break }
            if let handler = directionHandlers[priority.rawValue]?[key] { return handler }
        }
        return nil
    }
}
