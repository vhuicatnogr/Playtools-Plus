//
//  TouchscreenMouseEventAdapter.swift
//  PlayTools
//
//  Created by 许沂聪 on 2023/9/16.
//

import Foundation

// Mouse events handler when cursor is free and keyboard mapping is on

public class TouchscreenMouseEventAdapter: MouseEventAdapter {
    private var mappedLeftButtonDown = false
    private var pointerLeftButtonDown = false

    static public func cursorPos() -> CGPoint? {
        // IMPROVE: this is expensive (maybe?)
        var point = AKInterface.shared!.mousePoint
        let rect = AKInterface.shared!.windowFrame
        if rect.width < 1 || rect.height < 1 {
            return nil
        }
        if screen.resizable && !screen.fullscreen {
            // Allow user to resize window by dragging edges
            let margin = CGFloat(10)
            if point.x < margin || point.x > rect.width - margin ||
                point.y < margin || point.y > rect.height - margin {
                return nil
            }
        }
        let viewRect: CGRect = screen.screenRect
        let widthRate = viewRect.width / rect.width
        var rate = viewRect.height / rect.height
        if widthRate > rate {
            // Keep aspect ratio
            rate = widthRate
        }
        if screen.fullscreen {
            // Vertically in center
            point.y -= (rect.height - viewRect.height / rate)/2
        }
        point.y *= rate
        point.y = viewRect.height - point.y
        // For traffic light buttons when not fullscreen
        if point.y < 0 {
            return nil
        }
        // Horizontally in center
        point.x -= (rect.width - viewRect.width / rate)/2
        point.x *= rate
        return point
    }

    public func handleScrollWheel(deltaX: CGFloat, deltaY: CGFloat) -> Bool {
        _ = ActionDispatcher.dispatch(key: KeyCodeNames.scrollWheelDrag, valueX: deltaX, valueY: deltaY)
        // I dont know why but this is the logic before the refactor.
        // Might be a mistake but keeping it for now
        return false
    }

    public func handleMove(deltaX: CGFloat, deltaY: CGFloat) -> Bool {
        if ActionDispatcher.dispatchDirection(key: KeyCodeNames.mouseMove, valueX: deltaX, valueY: -deltaY,
                                              overridesOnly: true) {
            return true
        } else if ActionDispatcher.getDispatchPriority(key: KeyCodeNames.fakeMouse) == .DRAGGABLE {
            // condition meets when mouse pressed and draggable button not pressed
            // fake mouse handler priority:
            // default direction pad: press handler
            // draggable direction pad: move handler
            // default button: lift handler
            // kinda hacky but.. IT WORKS!
            guard let pos = TouchscreenMouseEventAdapter.cursorPos() else { return false }
            return ActionDispatcher.dispatch(key: KeyCodeNames.fakeMouse, valueX: pos.x, valueY: pos.y)

        }
        return false
    }

    public func handleLeftButton(pressed: Bool) -> Bool {
        if !pressed {
            if mappedLeftButtonDown {
                mappedLeftButtonDown = false
                _ = ActionDispatcher.dispatch(key: KeyCodeNames.leftMouseButton, pressed: false)
                return true
            }
            guard pointerLeftButtonDown else { return false }
            pointerLeftButtonDown = false
            return ActionDispatcher.dispatch(key: KeyCodeNames.fakeMouse, pressed: false)
        }
        // Preserve native window controls and resize edges when the pointer is visible.
        guard let pos = TouchscreenMouseEventAdapter.cursorPos() else { return false }
        mappedLeftButtonDown = ActionDispatcher.dispatch(key: KeyCodeNames.leftMouseButton, pressed: true)
        if mappedLeftButtonDown { return true }
        pointerLeftButtonDown = ActionDispatcher.dispatch(key: KeyCodeNames.fakeMouse, valueX: pos.x, valueY: pos.y)
        return pointerLeftButtonDown
    }

    public func handleOtherButton(id: Int, pressed: Bool) -> Bool {
        ActionDispatcher.dispatch(key: EditorMouseEventAdapter.getMouseButtonName(id),
                                  pressed: pressed)
    }

    public func cursorHidden() -> Bool {
        false
    }

}
