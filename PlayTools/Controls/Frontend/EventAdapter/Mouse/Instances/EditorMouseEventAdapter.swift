//
//  EditorMouseEventAdapter.swift
//  PlayTools
//
//  Created by 许沂聪 on 2023/9/16.
//

import Foundation

// Mouse events handler when in editor mode

public class EditorMouseEventAdapter: MouseEventAdapter {
    private var capturingLeftClick = false
    private static let buttonName: [String] = [
//        "InvalidMouseButton",
        KeyCodeNames.leftMouseButton,
        KeyCodeNames.rightMouseButton,
        KeyCodeNames.middleMouseButton
    ]

    public static func getMouseButtonName(_ id: Int) -> String {
        return id < EditorMouseEventAdapter.buttonName.count ?
        EditorMouseEventAdapter.buttonName[id] :
        "MBtn\(id)"
    }

    public func handleOtherButton(id: Int, pressed: Bool) -> Bool {
        if pressed {
            let name = EditorMouseEventAdapter.getMouseButtonName(id)
            // asynced to return quickly. Editor contains UI operation so main queue.
            // main queue is fine. should not be slower than keyboard
            DispatchQueue.main.async(qos: .userInteractive, execute: {
                EditorController.shared.setKey(name)
                Toucher.writeLog(logMessage: "mouse button editor set")
            })
        }
        return true
    }

    public func handleScrollWheel(deltaX: CGFloat, deltaY: CGFloat) -> Bool {
        false
    }

    public func handleMove(deltaX: CGFloat, deltaY: CGFloat) -> Bool {
        DispatchQueue.main.async {
            editor.captureMouseMotion(deltaX: deltaX, deltaY: deltaY)
        }
        return false
    }

    public func handleLeftButton(pressed: Bool) -> Bool {
        // Consume the binding click so it cannot also create a second control.
        if pressed, editor.pendingInput != nil, !editor.choosingJoystick,
           let view = editor.view, let point = TouchscreenMouseEventAdapter.cursorPos() {
            let onTools = view.chrome.frame.contains(point)
            let onInspector = !view.inspector.isHidden && view.inspector.frame.contains(point)
            capturingLeftClick = !onTools && !onInspector
        }
        if capturingLeftClick {
            if pressed {
                DispatchQueue.main.async { _ = editor.bindPendingInput(name: KeyCodeNames.leftMouseButton) }
            } else {
                capturingLeftClick = false
            }
            return true
        }
        return false
    }

    public func cursorHidden() -> Bool {
        false
    }

}
