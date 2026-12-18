import Foundation
import UIKit

public enum ActionDispatchPriority: Int {
    case DRAGGABLE, DEFAULT, CAMERA
}

/// Mapping registration is locked; all actions execute exclusively on touchQueue.
public class ActionDispatcher {
    private static var actions: [Action] = []
    private static var buttonHandlers: [String: [(Bool) -> Void]] = [:]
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
            actions.append(GestureAction(data: gesture, activeLayer: { map.activeLayerID },
                applyCommand: { step, generation in
                    AdvancedInputRuntime.shared.applyMacroCommand(step, generation: generation)
                }))
        }
        cursorHideNecessary =
            (getDispatchPriority(key: KeyCodeNames.leftMouseButton) ?? .DRAGGABLE) != .DRAGGABLE ||
            (getDispatchPriority(key: KeyCodeNames.mouseMove) ?? .DRAGGABLE) != .DRAGGABLE
    }

    static public func register(key: String, handler: @escaping (Bool) -> Void) {
        handlerLock.lock()
        defer { handlerLock.unlock() }
        buttonHandlers[key, default: []].append(handler)
    }
    static public func register(key: String, handler: @escaping (CGFloat, CGFloat) -> Void,
                                priority: ActionDispatchPriority = .DEFAULT) {
        handlerLock.lock()
        defer { handlerLock.unlock() }
        directionHandlers[priority.rawValue, default: [:]][key] = handler
    }
    static public func unregister(key: String) {
        handlerLock.lock()
        defer { handlerLock.unlock() }
        directionHandlers[ActionDispatchPriority.DRAGGABLE.rawValue]?.removeValue(forKey: key)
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
        for priority in 0..<3 where directionHandlers[priority]?[key] != nil {
            return ActionDispatchPriority(rawValue: priority)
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
        let handlers = buttonHandlers[key] ?? []
        handlerLock.unlock()
        guard !handlers.isEmpty, InputRuntimeState.acceptsInput else { return false }
        let generation = InputRuntimeState.generation
        PlayInput.touchQueue.async {
            guard generation == InputRuntimeState.generation, InputRuntimeState.acceptsInput else { return }
            handlers.forEach { $0(pressed) }
        }
        return true
    }
    static public func dispatch(key: String, valueX: CGFloat, valueY: CGFloat) -> Bool {
        handlerLock.lock()
        let handler = (0..<3).compactMap { directionHandlers[$0]?[key] }.first
        handlerLock.unlock()
        guard let handler = handler, InputRuntimeState.acceptsInput else { return false }
        let generation = InputRuntimeState.generation
        PlayInput.touchQueue.async {
            guard generation == InputRuntimeState.generation, InputRuntimeState.acceptsInput else { return }
            handler(valueX, valueY)
        }
        return true
    }
}