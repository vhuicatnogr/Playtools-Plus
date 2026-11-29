//
//  Toucher.swift
//  PlayCoverInject
//

import Foundation
import UIKit

class Toucher {
    static weak var keyWindow: UIWindow?
    static weak var keyView: UIView?
    // For debug only
    static var logEnabled = false
    static var logFilePath =
    NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0] + "/toucher.log"
    static private var logCount = 0
    static var logFile: FileHandle?
    /**
     on invocations with phase "began", an int id is allocated, which can be used later to refer to this touch point.
     on invocations with phase "ended", id is set to nil representing the touch point is no longer valid.
     */
    private struct ActiveTouch {
        let window: UIWindow?
        let view: UIView?
        var point: CGPoint
        let simulated: Bool
    }
    private static var activeTouches: [Int: ActiveTouch] = [:]
    private static let touchLock = NSRecursiveLock()
    private static var nextPreviewID = 100000
    static var simulationOnly = false

    static func touchcam(point: CGPoint, phase: UITouch.Phase, tid: inout Int?,
                         actionName: String, keyName: String) {
        touchLock.lock()
        defer { touchLock.unlock() }
        guard point.x.isFinite, point.y.isFinite else { return }
        var recordID: Int
        if phase == .began {
            guard InputRuntimeState.acceptsInput, tid == nil else { return }
            let simulated = simulationOnly
            let generation = InputRuntimeState.generation
            var window: UIWindow?
            var view: UIView?
            if !simulated {
                let captureTarget = {
                    window = screen.keyWindow
                    view = window?.hitTest(point, with: nil)
                }
                if Thread.isMainThread { captureTarget() }
                else { DispatchQueue.main.sync(execute: captureTarget) }
                guard window != nil, InputRuntimeState.acceptsInput,
                      generation == InputRuntimeState.generation else { return }
            }
            keyWindow = window
            keyView = view
            if simulated {
                nextPreviewID += 1
                recordID = nextPreviewID
            } else {
                recordID = PTFakeMetaTouch.fakeTouchId(-1, at: point, with: .began, in: window, on: view)
            }
            guard recordID >= 0 else { return }
            tid = recordID
            activeTouches[recordID] = ActiveTouch(window: window, view: view, point: point, simulated: simulated)
        } else {
            guard let existingID = tid, var active = activeTouches[existingID] else {
                tid = nil
                return
            }
            if phase == .moved && !InputRuntimeState.acceptsInput { return }
            recordID = existingID
            let result = active.simulated ? existingID : PTFakeMetaTouch.fakeTouchId(existingID, at: point,
                with: phase, in: active.window, on: active.view)
            active.point = point
            if result < 0 || phase == .ended || phase == .cancelled {
                activeTouches.removeValue(forKey: existingID)
                tid = nil
            } else { activeTouches[existingID] = active }
        }
        publish(point: point, phase: phase, id: recordID, key: keyName)
        if recordID < 100000 {
            DebugModel.instance.record(point: point, phase: phase, tid: recordID,
                                       description: actionName + "(" + keyName + ")")
        }
        writeLog(logMessage: "\(phase.rawValue) \(recordID) \(point)")
    }

    static func cancelAll() {
        touchLock.lock()
        defer { touchLock.unlock() }
        for (touchID, active) in activeTouches {
            if !active.simulated {
                _ = PTFakeMetaTouch.fakeTouchId(touchID, at: active.point, with: .cancelled,
                                              in: active.window, on: active.view)
            }
            publish(point: active.point, phase: .cancelled, id: touchID, key: "Cancelled")
        }
        activeTouches.removeAll()
    }

    private static func publish(point: CGPoint, phase: UITouch.Phase, id: Int, key: String) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .inputVisualized, object: nil,
                userInfo: ["point": point, "phase": phase.rawValue, "id": id, "key": key])
        }
    }
    static func setupLogfile() {
        if FileManager.default.createFile(atPath: logFilePath, contents: nil, attributes: nil) {
            logFile = FileHandle(forWritingAtPath: logFilePath)
            Toast.showOver(msg: logFilePath)
        } else {
            Toast.showHint(title: "logFile creation failed")
            return
        }
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name(rawValue: "NSApplicationWillTerminateNotification"),
            object: nil,
            queue: OperationQueue.main
        ) { _ in
            try? logFile?.close()
        }
    }

    static func writeLog(logMessage: String) {
        if !logEnabled {
            return
        }
        guard let file = logFile else {
            setupLogfile()
            return
        }
        let message = "\(DispatchTime.now().rawValue) \(logMessage)\n"
        guard let data = message.data(using: .utf8) else {
            Toast.showHint(title: "log message is utf8 uncodable")
            return
        }
        logCount += 1
        // roll over
        if logCount > 60000 {
            file.seek(toFileOffset: 0)
            logCount = 0
        }
        file.write(data)
    }
}

/// Invalidates queued work so focus/layer changes cannot resurrect stale touches.
enum InputRuntimeState {
    private static let lock = NSLock()
    private static var epoch: UInt64 = 0
    private static var focused = true
    static var generation: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return epoch
    }
    static var acceptsInput: Bool {
        lock.lock()
        defer { lock.unlock() }
        return focused
    }
    static func invalidatePendingInput() {
        lock.lock()
        epoch &+= 1
        lock.unlock()
    }
    static func setFocused(_ value: Bool) {
        lock.lock()
        focused = value
        epoch &+= 1
        lock.unlock()
    }
}