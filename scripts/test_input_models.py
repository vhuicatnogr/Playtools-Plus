#!/usr/bin/env python3
"""Compile real PlayTools Codable/geometry models with a macOS Swift harness.

--check-only assembles and checks source boundaries without writing or invoking
an Apple command, allowing safe structural verification from Windows.
"""
from pathlib import Path
import argparse
import platform
import subprocess
import sys
import tempfile

RUNTIME_SUPPORT = r'''
import Foundation
import CoreGraphics
import QuartzCore

// Only platform adapters are replaced. GestureAction itself is extracted unchanged.
protocol Action { func invalidate() }
enum UITouch { enum Phase: Int { case began, moved, ended, cancelled } }
enum PlayInput { static let touchQueue = DispatchQueue(label: "PlayTools.MacroTests") }
enum ActionDispatcher {
    static func register(key: String, isEnabled: @escaping () -> Bool, handler: @escaping (Bool) -> Void) {}
}
struct MacroTouchEvent {
    let point: CGPoint
    let phase: UITouch.Phase
    let identifier: Int
    let simulated: Bool
    let time: TimeInterval
}
enum InputRuntimeState {
    private static let lock = NSLock()
    private static var epoch: UInt64 = 0
    private static var focused = true
    static var generation: UInt64 { lock.lock(); defer { lock.unlock() }; return epoch }
    static var acceptsInput: Bool { lock.lock(); defer { lock.unlock() }; return focused }
    static func reset() { lock.lock(); focused = true; epoch &+= 1; lock.unlock() }
    static func setFocused(_ value: Bool) { lock.lock(); focused = value; epoch &+= 1; lock.unlock() }
}
enum Toucher {
    private static let lock = NSLock()
    private static var nextID = 0
    private static var events: [MacroTouchEvent] = []
    private static var active: Set<Int> = []
    private static var peak = 0
    static var simulationOnly = false
    static var activeCount: Int { lock.lock(); defer { lock.unlock() }; return active.count }
    static var peakTouchCount: Int { lock.lock(); defer { lock.unlock() }; return peak }
    static func snapshot() -> [MacroTouchEvent] { lock.lock(); defer { lock.unlock() }; return events }
    static func reset() {
        lock.lock()
        events.removeAll(); active.removeAll(); peak = 0; simulationOnly = false
        lock.unlock()
    }
    static func touchcam(point: CGPoint, phase: UITouch.Phase, tid: inout Int?, actionName: String, keyName: String) {
        lock.lock()
        defer { lock.unlock() }
        if phase == .began {
            guard tid == nil, InputRuntimeState.acceptsInput else { return }
            nextID += 1
            tid = nextID
            active.insert(nextID)
            peak = max(peak, active.count)
        }
        guard let identifier = tid, active.contains(identifier) else { tid = nil; return }
        events.append(MacroTouchEvent(point: point, phase: phase, identifier: identifier,
                                     simulated: simulationOnly, time: ProcessInfo.processInfo.systemUptime))
        if phase == .ended || phase == .cancelled { active.remove(identifier); tid = nil }
    }
}
extension CGFloat {
    var absoluteSize: CGFloat { self * Swift.max(screen.contentRect.width, screen.contentRect.height) }
}
'''

HARNESS = r'''
import Foundation
import CoreGraphics

// These adapters are used only by NormalizedPoint.cgPoint. Viewport assertions
// below exercise the actual shared geometry implementation directly.
extension CGFloat {
    var absoluteX: CGFloat { self * 1000 }
    var absoluteY: CGFloat { self * 800 }
}
struct InputTestScreen { let contentRect = CGRect(x: 30, y: 45, width: 960, height: 720) }
let screen = InputTestScreen()
var checks = 0
func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    checks += 1
    if !condition() { throw NSError(domain: "PlayToolsModelTests", code: checks,
        userInfo: [NSLocalizedDescriptionKey: message]) }
}
func close(_ lhs: CGFloat, _ rhs: CGFloat) -> Bool { abs(lhs - rhs) < 0.000001 }
func reject<T: Decodable>(_ type: T.Type, _ object: [String: Any], _ message: String) throws {
    let data = try JSONSerialization.data(withJSONObject: object)
    var threw = false
    do { _ = try JSONDecoder().decode(type, from: data) } catch { threw = true }
    try expect(threw, message)
}
func decode<T: Decodable>(_ type: T.Type, _ object: [String: Any]) throws -> T {
    try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: object))
}
func verifyProfile(_ map: KeymappingData) throws {
    try expect(map.layers.count == 1 && map.layers[0].name == "Combat", "layer survives roundtrip")
    try expect(map.layers[0].hotkey == 6 && map.layers[0].holdModifier, "layer shortcut survives")
    try expect(map.layers[0].cursorMode == .unlocked, "layer cursor policy survives")
    try expect(map.activeLayerID == map.layers[0].id, "active layer identifier survives")
    try expect(map.gestureModels.count == 3, "all gesture kinds survive")
    try expect(map.gestureModels[0].controlPoint == NormalizedPoint(x: 0.4, y: 0.2), "arc control point survives")
    try expect(map.gestureModels[1].kind == .pinch, "pinch kind survives")
    try expect(map.gestureModels[2].tapSteps.count == 2 && map.gestureModels[2].tapSteps[1].delayMS == 175, "legacy tap timing survives")
    let macro = map.gestureModels[2]
    try expect(macro.macroSteps.map { $0.kind } == [.tap, .wait, .swipe, .pinch], "macro step order survives")
    try expect(macro.repeatCount == 3 && macro.loops, "macro repetition settings survive")
    try expect(macro.macroSteps[0].durationMS == 70 && macro.macroSteps[1].durationMS == 250, "tap hold and wait times survive")
    try expect(macro.macroSteps[2].endPoint == NormalizedPoint(x: 0.7, y: 0.8) && macro.macroSteps[2].easing == .easeOut,
               "swipe endpoint and easing survive")
    try expect(close(macro.macroSteps[3].pinchStartRadius, 0.03) && close(macro.macroSteps[3].pinchEndRadius, 0.2),
               "macro pinch radii survive")
    try expect(map.mouseAreaModel[0].activationKey == "Z", "mouse activation key survives")
    try expect(map.buttonModels[0].options?.triggerMode == .toggle, "trigger mode survives")
    try expect(close(map.buttonModels[0].options?.sensitivityX ?? 0, 1.8), "sensitivity survives")
    try expect(map.joystickModel[0].options?.responseCurve == .exponential, "joystick curve survives")
    try expect(map.fitAspectRatio && close(map.referenceAspectRatio ?? 0, 16.0 / 9.0), "aspect policy survives")
    try expect(map.coordinateVersion == 3, "coordinate version survives")
    try expect(map.buttonModels[0].options?.layerSwitcher == true, "layer switch control flag survives")
    try expect(map.buttonModels[0].options?.layerTargetID == map.layers[0].id, "layer switch target survives")
}

func waitForMacro(_ message: String, condition: () -> Bool) throws {
    let deadline = ProcessInfo.processInfo.systemUptime + 3
    while ProcessInfo.processInfo.systemUptime < deadline {
        if condition() { return }
        Thread.sleep(forTimeInterval: 0.005)
    }
    throw NSError(domain: "PlayToolsMacroTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}
func withMacroAction(_ data: GestureMapping, preview: Bool = false, jitter: JitterLevel? = nil,
                     activeLayer: String? = nil, command: ((MacroStep, UInt64) -> Void)? = nil,
                     verify: (GestureAction) throws -> Void) throws {
    PlayInput.touchQueue.sync { InputRuntimeState.reset(); Toucher.reset() }
    let action = GestureAction(data: data, register: false, preview: preview, buttonJitter: jitter,
                               activeLayer: { activeLayer }, applyCommand: command)
    defer { PlayInput.touchQueue.sync { action.invalidate() } }
    PlayInput.touchQueue.sync { action.update(pressed: true) }
    try verify(action)
}
func verifyMacroScheduler() throws {
    let transform = KeyModelTransform(size: 0.1, xCoord: 0.5, yCoord: 0.5)
    var macro = GestureMapping(kind: .tapChain, transform: transform)
    macro.repeatCount = 2
    macro.macroSteps = [
        MacroStep(kind: .tap, point: NormalizedPoint(x: 0.2, y: 0.3), durationMS: 32),
        MacroStep(kind: .wait, point: NormalizedPoint(x: 0.5, y: 0.5), durationMS: 35),
        MacroStep(kind: .swipe, point: NormalizedPoint(x: 0.2, y: 0.2),
                  endPoint: NormalizedPoint(x: 0.8, y: 0.7), delayMS: 15, durationMS: 32),
        MacroStep(kind: .pinch, point: NormalizedPoint(x: 0.5, y: 0.5), durationMS: 32)
    ]
    try withMacroAction(macro) { _ in
        try waitForMacro("finite macro did not complete") {
            Toucher.snapshot().filter { $0.phase == .ended }.count >= 8
        }
        Thread.sleep(forTimeInterval: 0.05)
        let events = Toucher.snapshot()
        let beginnings = events.filter { $0.phase == .began }
        let endings = events.filter { $0.phase == .ended }
        try expect(beginnings.count == 8 && endings.count == 8, "two complete sequences emit exact touch counts")
        try expect(close(beginnings[0].point.x, 200) && close(beginnings[0].point.y, 240), "macro starts with first tap")
        try expect(close(beginnings[1].point.x, 200) && close(beginnings[1].point.y, 160), "macro runs swipe after wait")
        try expect(beginnings[1].time - endings[0].time >= 0.045, "wait plus next-step delay are sequential")
        try expect(Toucher.peakTouchCount == 2 && Toucher.activeCount == 0, "pinch is two-finger and every step releases")
    }
    var burst = GestureMapping(kind: .tapChain, transform: transform)
    burst.repeatCount = 2
    burst.repeatGapMS = 95
    burst.macroSteps = [MacroStep(kind: .tapBurst, point: NormalizedPoint(x: 0.5, y: 0.5),
                                  durationMS: 24, burstCount: 3, burstGapMS: 35)]
    let restoredBurst = try JSONDecoder().decode(GestureMapping.self, from: JSONEncoder().encode(burst))
    try withMacroAction(restoredBurst) { _ in
        try waitForMacro("tap bursts did not finish") {
            Toucher.snapshot().filter { $0.phase == .ended }.count == 6
        }
        let touches = Toucher.snapshot()
        try expect(touches.count == 12 && Toucher.peakTouchCount == 1, "two bursts release all six taps")
        try expect(touches[2].time - touches[1].time >= 0.035, "burst leaves the requested gap between taps")
        try expect(touches[6].time - touches[5].time >= 0.095, "repeat pause is applied only between bursts")
    }
    let center = NormalizedPoint(x: 0.5, y: 0.5)
    let nextPoint = NormalizedPoint(x: 0.75, y: 0.75)
    var automatic = GestureMapping(kind: .tapChain, transform: transform)
    automatic.macroSteps = [
        MacroStep(kind: .autoClick, point: center, durationMS: 300, autoClickIntervalMS: 70),
        MacroStep(kind: .tap, point: nextPoint, durationMS: 24)
    ]
    let restoredAutoClick = try JSONDecoder().decode(GestureMapping.self, from: JSONEncoder().encode(automatic))
    try expect(restoredAutoClick.macroSteps.first?.resolvedAutoClickIntervalMS == 70, "auto-click interval persists")
    try expect(["LMB", "RMB", "MMB", "MBtn3", "MBtn12"].allSatisfy(KeyCodeNames.isMouseButton),
               "standard and extra mouse buttons are recognized")
    try expect(!["K", "cA", "Mouse", "FakeMouse", "MBtn", "MBtn2"].contains(where: KeyCodeNames.isMouseButton),
               "keyboard, controller and internal input names are not mouse buttons")
    try expect(restoredAutoClick.requiresHold, "auto-click overrides the saved run-once trigger")
    try withMacroAction(restoredAutoClick) { action in
        try waitForMacro("held auto-click stopped at the old duration") {
            Toucher.snapshot().filter { $0.phase == .ended }.count >= 6
        }
        PlayInput.touchQueue.sync { action.update(pressed: false) }
        let clicks = Toucher.snapshot().filter { $0.phase == .began }
        try expect(clicks.allSatisfy { $0.point == center.cgPoint }, "held auto-click does not run later steps")
        for pair in zip(clicks, clicks.dropFirst()) {
            try expect(pair.1.time - pair.0.time >= 0.069, "auto-click spaces click starts by the configured interval")
        }
        try expect(Toucher.peakTouchCount == 1 && Toucher.activeCount == 0, "release lifts the active touch")
    }
    var jittered = restoredAutoClick
    jittered.macroSteps = [
        MacroStep(kind: .tapBurst, point: center, durationMS: 24, burstCount: 6, burstGapMS: 24),
        MacroStep(kind: .tap, point: nextPoint, durationMS: 24)
    ]
    try withMacroAction(jittered, preview: true, jitter: .low) { _ in
        let target = nextPoint.cgPoint
        try waitForMacro("jittered preview did not advance to the final tap") {
            Toucher.snapshot().last.map { $0.phase == .ended && abs($0.point.x - target.x) < 20 } ?? false
        }
        let events = Toucher.snapshot()
        let starts = events.filter { $0.phase == .began }
        let repeated = starts.dropLast()
        try expect(repeated.count == 6 && Set(repeated.map { $0.point.x }).count > 1, "macro clicks resample jitter")
        let radius = transform.size.absoluteSize / 2 * JitterLevel.low.buttonRadiusFraction
        try expect(repeated.allSatisfy { hypot($0.point.x - center.cgPoint.x, $0.point.y - center.cgPoint.y) <= radius + 0.001 },
                   "macro jitter uses the shared radius")
        try expect(starts.last.map { hypot($0.point.x - target.x, $0.point.y - target.y) <= radius + 0.001 } ?? false,
                   "single macro tap uses the same radius")
        try expect(events.allSatisfy { $0.simulated } &&
                   zip(starts, events.filter { $0.phase == .ended }).allSatisfy { $0.point == $1.point },
                   "preview click begins and ends at the same sampled point")
    }
    var held = GestureMapping(kind: .tapChain, transform: transform)
    var heldOptions = InputOptions()
    heldOptions.triggerMode = .hold
    held.options = heldOptions
    held.macroSteps = [MacroStep(kind: .autoClick, point: center, durationMS: 1000, autoClickIntervalMS: 150)]
    try withMacroAction(held) { action in
        try waitForMacro("hold auto-click never began") { Toucher.snapshot().contains { $0.phase == .began } }
        PlayInput.touchQueue.sync { action.update(pressed: false) }
        let stoppedCount = Toucher.snapshot().count
        Thread.sleep(forTimeInterval: 0.18)
        try expect(Toucher.activeCount == 0 && Toucher.snapshot().count == stoppedCount,
                   "release cancels both the active touch and future automatic clicks")
    }
    let open = NormalizedPoint(x: 0.2, y: 0.3)
    let closeButton = NormalizedPoint(x: 0.9, y: 0.1)
    let shop = "shop"
    let inDefault = MacroLayerCondition(layerID: nil)
    let inShop = MacroLayerCondition(layerID: shop)
    var buy = GestureMapping(kind: .tapChain, transform: transform)
    buy.availableInAllLayers = true
    buy.repeatCount = 4
    buy.macroSteps = [
        MacroStep(kind: .tap, point: open, durationMS: 32, condition: inDefault),
        MacroStep(kind: .layer, point: open, durationMS: 0, condition: inDefault, targetLayerID: shop),
        MacroStep(kind: .tap, point: closeButton, durationMS: 32, condition: inShop),
        MacroStep(kind: .layer, point: closeButton, durationMS: 0, condition: inShop)
    ]
    let restored = try JSONDecoder().decode(GestureMapping.self, from: JSONEncoder().encode(buy))
    try expect(restored.availableInAllLayers == true && restored.macroSteps(for: nil).last?.targetLayerID == shop,
               "global macro and layer conditions survive encoding")
    try expect(restored.macroSteps(for: "another layer").isEmpty, "unmatched branches emit no steps")
    try expect(MacroLayerCondition(layerID: shop, inverted: true).matches(nil), "Unless matches a different layer")

    for layer in [nil, Optional(shop)] {
        let semaphore = DispatchSemaphore(value: 0)
        var target: String?
        var pendingTouchCount: Int?
        try withMacroAction(restored, activeLayer: layer, command: { step, _ in
            target = step.targetLayerID
            pendingTouchCount = Toucher.activeCount
            semaphore.signal()
        }) { _ in
            try expect(semaphore.wait(timeout: .now() + 2) == .success, "branch executes its layer command")
            try expect(target == (layer == nil ? shop : nil) && pendingTouchCount == 0,
                       "each branch releases its tap before switching layers")
            let starts = Toucher.snapshot().filter { $0.phase == .began }
            try expect(starts.map(\.point) == [(layer == nil ? open : closeButton).cgPoint],
                       "each press taps exactly its branch's point")
        }
    }
    try withMacroAction(restored, preview: true, activeLayer: shop, command: { _, _ in
        fatalError("Preview dispatched a live command")
    }) { _ in
        try waitForMacro("conditional preview did not run") { Toucher.snapshot().last?.phase == .ended }
        try expect(Toucher.snapshot().allSatisfy { $0.simulated }, "conditional preview emits simulated touches")
    }
    macro.repeatCount = 1
    macro.loops = true
    var options = InputOptions()
    options.triggerMode = .toggle
    macro.options = options
    macro.macroSteps = [MacroStep(kind: .tap, point: NormalizedPoint(x: 0.5, y: 0.5), durationMS: 24)]
    try withMacroAction(macro, preview: true) { _ in
        try waitForMacro("preview did not complete") { Toucher.snapshot().contains { $0.phase == .ended } }
        Thread.sleep(forTimeInterval: 0.05)
        let events = Toucher.snapshot()
        try expect(events.filter { $0.phase == .began }.count == 1, "preview ignores endless loop setting")
        try expect(events.allSatisfy { $0.simulated }, "preview touches are all simulated")
    }
    options.triggerMode = .hold
    macro.options = options
    macro.macroSteps[0].durationMS = 60000
    try withMacroAction(macro) { action in
        try waitForMacro("hold macro did not begin") { Toucher.activeCount == 1 }
        PlayInput.touchQueue.sync { action.update(pressed: false) }
        let count = Toucher.snapshot().count
        Thread.sleep(forTimeInterval: 0.05)
        try expect(Toucher.activeCount == 0 && Toucher.snapshot().last?.phase == .cancelled,
                   "releasing a hold immediately cancels the active touch")
        try expect(Toucher.snapshot().count == count, "hold cancellation cannot schedule new touches")
    }
    options.triggerMode = .macro
    macro.options = options
    macro.loops = false
    try withMacroAction(macro) { _ in
        try waitForMacro("focus test macro did not begin") { Toucher.activeCount == 1 }
        PlayInput.touchQueue.sync { InputRuntimeState.setFocused(false) }
        try waitForMacro("focus loss did not cancel macro") { Toucher.activeCount == 0 }
        let count = Toucher.snapshot().count
        Thread.sleep(forTimeInterval: 0.05)
        try expect(Toucher.snapshot().last?.phase == .cancelled, "focus generation invalidation cancels fingers")
        try expect(Toucher.snapshot().count == count, "focus loss prevents delayed macro resurrection")
    }
}

do {
    let legacy = try decode(KeyModelTransform.self, ["size": 20, "xCoord": 0.25, "yCoord": 0.75])
    try expect(close(legacy.size, 0.2), "legacy percentage diameter migrates once")
    try expect(close(legacy.xCoord, 0.25) && close(legacy.yCoord, 0.75), "legacy ratios remain unchanged")
    let migratedData = try JSONEncoder().encode(legacy)
    let migratedObject = try JSONSerialization.jsonObject(with: migratedData) as! [String: Any]
    try expect(migratedObject["normalized"] as? Bool == true, "migration emits normalized marker")
    try expect(close(CGFloat(migratedObject["size"] as! Double), 0.2), "encoded diameter is ratio")
    let twice = try JSONDecoder().decode(KeyModelTransform.self, from: migratedData)
    try expect(close(twice.size, 0.2), "roundtrip never divides size twice")
    let legacyProfile = try decode(KeymappingData.self, ["version": "2.0.0", "bundleIdentifier": "org.example.legacy",
        "buttonModels": [["keyCode": 4, "keyName": "A", "transform": ["size": 20, "xCoord": 0.25, "yCoord": 0.75]]]])
    try expect(close(legacyProfile.buttonModels[0].transform.size, 0.2), "legacy full profile migrates child transform")
    let legacyReencoded = try JSONDecoder().decode(KeymappingData.self, from: JSONEncoder().encode(legacyProfile))
    try expect(close(legacyReencoded.buttonModels[0].transform.size, 0.2), "migrated profile roundtrip remains normalized")
    let normalized = try decode(KeyModelTransform.self, ["size": 0.2, "xCoord": 0.25, "yCoord": 0.75, "normalized": true])
    try expect(close(normalized.size, 0.2), "v3 normalized size remains 0.2")

    var options = InputOptions()
    options.triggerMode = .toggle
    options.sensitivityX = 1.8
    options.deadzone = 0.15
    options.responseCurve = .exponential
    options.layerSwitcher = true
    options.layerTargetID = "combat-target"
    var map = KeymappingData(bundleIdentifier: "org.example.game")
    map.buttonModels = [Button(keyCode: 4, keyName: "A", transform: normalized, options: options)]
    map.draggableButtonModels = map.buttonModels
    map.joystickModel = [Joystick(upKeyCode: 26, rightKeyCode: 7, downKeyCode: 22, leftKeyCode: 4,
                                 transform: normalized, options: options)]
    var gatedMouse = MouseArea(transform: normalized)
    gatedMouse.activationKey = "Z"
    map.mouseAreaModel = [gatedMouse]
    var remappedJoystick = map.joystickModel[0]
    remappedJoystick.upKeyCode = 4
    try expect(remappedJoystick.keySummary == "A A S D", "joystick labels use actual remapped direction keys")
    var swipe = GestureMapping(kind: .swipe, transform: normalized)
    swipe.controlPoint = NormalizedPoint(x: 0.4, y: 0.2)
    swipe.endPoint = NormalizedPoint(x: 0.9, y: 0.8)
    swipe.durationMS = 450
    swipe.options = options
    var pinch = GestureMapping(kind: .pinch, transform: normalized)
    pinch.pinchStartRadius = 0.08
    pinch.pinchEndRadius = 0.2
    var chain = GestureMapping(kind: .tapChain, transform: normalized)
    chain.tapSteps = [TapStep(point: NormalizedPoint(x: 0.2, y: 0.3), delayMS: 50),
                      TapStep(point: NormalizedPoint(x: 0.8, y: 0.7), delayMS: 175)]
    let legacyResolved = chain.resolvedMacroSteps
    try expect(legacyResolved.count == 2 && legacyResolved[0].kind == .tap, "legacy tap chain resolves as tap macros")
    try expect(legacyResolved[0].durationMS == 40 && legacyResolved[1].delayMS == 175, "legacy tap timing resolves without rewriting")
    chain.macroSteps = [
        MacroStep(kind: .tap, point: NormalizedPoint(x: 0.2, y: 0.3), delayMS: 10, durationMS: 70),
        MacroStep(kind: .wait, point: NormalizedPoint(x: 0.5, y: 0.5), durationMS: 250),
        MacroStep(kind: .swipe, point: NormalizedPoint(x: 0.2, y: 0.2),
                  endPoint: NormalizedPoint(x: 0.7, y: 0.8), delayMS: 100, durationMS: 500, easing: .easeOut),
        MacroStep(kind: .pinch, point: NormalizedPoint(x: 0.5, y: 0.5), durationMS: 400,
                  pinchStartRadius: 0.03, pinchEndRadius: 0.2)
    ]
    chain.repeatCount = 3
    chain.loops = true
    try expect(chain.resolvedMacroSteps.count == 4, "explicit macro sequence takes precedence over legacy taps")
    map.gestureModels = [swipe, pinch, chain]
    var layer = InputLayer(name: "Combat")
    layer.id = "combat-target"
    layer.hotkey = 6
    layer.holdModifier = true
    layer.cursorMode = .unlocked
    layer.buttonModels = map.buttonModels
    layer.gestureModels = map.gestureModels
    map.layers = [layer]
    map.activeLayerID = layer.id
    map.referenceAspectRatio = 16.0 / 9.0
    map.fitAspectRatio = true
    try verifyProfile(JSONDecoder().decode(KeymappingData.self, from: JSONEncoder().encode(map)))
    for format in [PropertyListSerialization.PropertyListFormat.xml, .binary] {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = format
        try verifyProfile(PropertyListDecoder().decode(KeymappingData.self, from: encoder.encode(map)))
    }
    map.cursorToggleKeyCode = nil
    map.hudToggleKeyCode = nil
    let disabledJSON = try JSONDecoder().decode(KeymappingData.self, from: JSONEncoder().encode(map))
    try expect(disabledJSON.cursorToggleKeyCode == nil && disabledJSON.hudToggleKeyCode == nil, "disabled shortcuts survive JSON")
    let disabledPlist = try PropertyListDecoder().decode(KeymappingData.self, from: PropertyListEncoder().encode(map))
    try expect(disabledPlist.cursorToggleKeyCode == nil && disabledPlist.hudToggleKeyCode == nil, "disabled shortcuts survive plist")

    let empty = try decode(KeymappingData.self, [:])
    try expect(empty.buttonModels.isEmpty && empty.gestureModels.isEmpty && empty.layers.isEmpty, "omitted arrays default empty")
    try expect(empty.version == "2.0.0" && empty.coordinateVersion == 2, "legacy missing versions get legacy defaults")
    try expect(empty.cursorToggleKeyCode == 226 && empty.hudToggleKeyCode == 67, "Option is the default cursor shortcut")
    let legacyCursor = try decode(KeymappingData.self, ["cursorToggleKeyCode": 53])
    try expect(legacyCursor.cursorToggleKeyCode == 226, "old backtick default moves to Option")
    let customCursor = try decode(KeymappingData.self, ["cursorToggleKeyCode": 53, "cursorShortcutCustomized": true])
    let roundTrippedCursor = try JSONDecoder().decode(KeymappingData.self, from: JSONEncoder().encode(customCursor))
    try expect(roundTrippedCursor.cursorToggleKeyCode == 53, "explicit backtick shortcut survives a roundtrip")
    var deletionProfile = KeymappingData(bundleIdentifier: "test.deletion")
    let deleted = InputLayer(name: "Cursor")
    var survivor = InputLayer(name: "Keep")
    let transformForDeletion = KeyModelTransform(size: 0.1, xCoord: 0.5, yCoord: 0.5)
    var dependent = GestureMapping(kind: .tapChain, transform: transformForDeletion)
    dependent.macroSteps = [
        MacroStep(kind: .layer, point: NormalizedPoint(x: 0.5, y: 0.5), targetLayerID: deleted.id)
    ]
    survivor.gestureModels = [dependent]
    deletionProfile.gestureModels = [dependent, GestureMapping(kind: .swipe, transform: transformForDeletion)]
    deletionProfile.layers = [deleted, survivor]
    deletionProfile.activeLayerID = deleted.id
    let didDelete = deletionProfile.deleteLayer(id: deleted.id)
    try expect(didDelete && deletionProfile.activeLayerID == nil, "deleting active layer returns to Default")
    try expect(deletionProfile.layers.map { $0.id } == [survivor.id] &&
               deletionProfile.layers[0].gestureModels.isEmpty, "deletion removes cross-layer macro references")
    try expect(deletionProfile.gestureModels.count == 1 && deletionProfile.gestureModels[0].kind == .swipe,
               "deletion preserves unrelated mappings")
    let sparseLayer = try decode(InputLayer.self, ["name": "Menu"])
    try expect(sparseLayer.buttonModels.isEmpty && sparseLayer.gestureModels.isEmpty && !sparseLayer.holdModifier, "sparse layer decodes")
    try expect(sparseLayer.cursorMode == nil, "old layers inherit existing cursor behavior")
    let sparseOptions = try decode(InputOptions.self, [:])
    let halfTilt = try decode(InputOptions.self, ["walkRadius": 1.0, "joystickModifierPercent": 50])
    let doubleTilt = try decode(InputOptions.self, ["walkRadius": 0.8, "joystickModifierPercent": 200])
    let savedTilt = try JSONDecoder().decode(InputOptions.self, from: JSONEncoder().encode(doubleTilt))
    try expect(sparseOptions.keyboardModifiedRadius == 1, "old keyboard profiles still use full tilt with modifier")
    try expect(close(halfTilt.keyboardModifiedRadius, 0.5), "50 percent halves the normal tilt")
    try expect(close(savedTilt.keyboardModifiedRadius, 1.6), "200 percent doubles tilt and survives saving")
    do {
        _ = try decode(InputOptions.self, ["joystickModifierPercent": 201])
        throw NSError(domain: "PlayToolsTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "out-of-range modifier decoded"])
    } catch is DecodingError {
        try expect(true, "out-of-range joystick modifier is rejected")
    }
    try expect(!sparseOptions.tapJitter, "old button options keep centered taps")
    let jitterOptions = try decode(InputOptions.self, ["tapJitter": true])
    let savedJitter = try JSONDecoder().decode(InputOptions.self, from: JSONEncoder().encode(jitterOptions))
    try expect(savedJitter.tapJitter, "enabled tap jitter survives a roundtrip")
    try expect(close(sparseOptions.sensitivityX, 1) && close(sparseOptions.deadzone, 0.12), "sparse options default")

    let jitterProfile = try decode(KeymappingData.self, ["buttonJitter": "none", "joystickJitter": "high"])
    let savedProfile = try JSONDecoder().decode(KeymappingData.self, from: JSONEncoder().encode(jitterProfile))
    try expect(savedProfile.buttonJitter == JitterLevel.none && savedProfile.joystickJitter == .high,
               "explicitly disabled button jitter and stick jitter survive a profile roundtrip")
    try expect(empty.buttonJitter == nil && empty.joystickJitter == .none,
               "legacy profiles keep individual button behavior and instant joystick response")

    let sparseMacro = try decode(MacroStep.self, ["kind": "wait"])
    try expect(sparseMacro.kind == .wait && sparseMacro.delayMS == 0 && sparseMacro.durationMS == 120,
               "sparse macro steps receive timing defaults")
    try expect(sparseMacro.point == NormalizedPoint(x: 0.5, y: 0.5), "wait steps may omit coordinates")
    let noOpWait = try decode(MacroStep.self, ["kind": "wait", "durationMS": 0])
    try expect(noOpWait.isValid, "zero-length wait is a bounded no-op")
    let defaultChain = try decode(GestureMapping.self, ["kind": "tapChain", "transform":
        ["size": 0.1, "xCoord": 0.3, "yCoord": 0.4, "normalized": true]])
    try expect(defaultChain.resolvedOptions.triggerMode == .macro, "legacy macro controls run one complete sequence by default")
    try expect(swipe.resolvedOptions.triggerMode == .toggle, "explicit gesture trigger mode is preserved")
    var defaultSwipe = swipe
    defaultSwipe.options = nil
    try expect(defaultSwipe.resolvedOptions.triggerMode == .tap, "swipe controls complete once by default")
    try expect(defaultChain.repeatCount == 1 && !defaultChain.loops && defaultChain.macroSteps.isEmpty,
               "legacy gestures receive finite repeat defaults")
    try expect(defaultChain.resolvedMacroSteps.count == 1 &&
        defaultChain.resolvedMacroSteps[0].point == NormalizedPoint(x: 0.3, y: 0.4),
        "empty legacy chains resolve to one tap at their control")
    let oldMouse = try decode(MouseArea.self, ["keyName": "Mouse", "transform":
        ["size": 0.1, "xCoord": 0.3, "yCoord": 0.4, "normalized": true]])
    try expect(oldMouse.activationKey == nil, "legacy mouse areas remain ungated")
    for completed in 1...3 {
        try expect(MacroPlaybackPolicy.shouldRepeat(completedCycles: completed, repeatCount: 3, loops: false,
            triggerMode: .macro, pressed: false, preview: false) == (completed < 3),
            "finite macro repeat count is exact")
    }
    try expect(MacroPlaybackPolicy.shouldRepeat(completedCycles: 1, repeatCount: 1, loops: true,
        triggerMode: .hold, pressed: true, preview: false), "hold loop continues while pressed")
    try expect(!MacroPlaybackPolicy.shouldRepeat(completedCycles: 1, repeatCount: 1, loops: true,
        triggerMode: .hold, pressed: false, preview: false), "hold loop cannot continue after release")
    try expect(MacroPlaybackPolicy.shouldRepeat(completedCycles: 9, repeatCount: 1, loops: true,
        triggerMode: .toggle, pressed: false, preview: false), "toggle loop continues between key presses")
    try expect(!MacroPlaybackPolicy.shouldRepeat(completedCycles: 1, repeatCount: 1, loops: true,
        triggerMode: .toggle, pressed: true, preview: true), "preview never loops indefinitely")
    try expect(!MacroPlaybackPolicy.shouldRepeat(completedCycles: 1, repeatCount: 1, loops: true,
        triggerMode: .tap, pressed: true, preview: false), "tap trigger remains a finite sequence")
    try expect(!MacroPlaybackPolicy.shouldRepeat(completedCycles: 64, repeatCount: 999, loops: false,
        triggerMode: .macro, pressed: true, preview: false), "runtime repeat policy clamps unvalidated counts")

    try reject(NormalizedPoint.self, ["x": -0.1, "y": 0.5], "negative x rejected")
    try reject(NormalizedPoint.self, ["x": 0.5, "y": 1.01], "y above one rejected")
    try reject(KeyModelTransform.self, ["size": 1.1, "xCoord": 0.5, "yCoord": 0.5, "normalized": true], "oversize normalized control rejected")
    try reject(KeyModelTransform.self, ["size": 20, "xCoord": 2, "yCoord": 0.5], "invalid legacy coordinates rejected")
    for invalid: [String: Any] in [["sensitivityX": 0], ["sensitivityY": 21], ["deadzone": 1],
                                  ["acceleration": -1], ["responseExponent": 0.5], ["recenterMargin": 0.5]] {
        try reject(InputOptions.self, invalid, "invalid option rejected: \(invalid)")
    }
    let transformJSON: [String: Any] = ["size": 0.2, "xCoord": 0.5, "yCoord": 0.5, "normalized": true]
    var invalidGesture: [String: Any] = ["kind": "swipe", "transform": transformJSON, "durationMS": 0]
    try reject(GestureMapping.self, invalidGesture, "zero gesture duration rejected")
    invalidGesture["durationMS"] = 60001
    try reject(GestureMapping.self, invalidGesture, "excessive gesture duration rejected")
    invalidGesture["durationMS"] = 300
    invalidGesture["pinchEndRadius"] = 0.8
    try reject(GestureMapping.self, invalidGesture, "excessive pinch radius rejected")
    invalidGesture.removeValue(forKey: "pinchEndRadius")
    invalidGesture["tapSteps"] = [["point": ["x": 0.5, "y": 0.5], "delayMS": -1]]
    try reject(GestureMapping.self, invalidGesture, "negative tap delay rejected")
    for invalidStep: [String: Any] in [["kind": "tap", "durationMS": 0],
                                      ["kind": "wait", "durationMS": -1],
                                      ["kind": "swipe", "delayMS": -1],
                                      ["kind": "pinch", "pinchStartRadius": -0.1],
                                      ["kind": "pinch", "pinchEndRadius": 0.6],
                                      ["kind": "swipe", "endPoint": ["x": 1.1, "y": 0.5]]] {
        try reject(MacroStep.self, invalidStep, "invalid macro step rejected")
    }
    try reject(GestureMapping.self, ["kind": "tapChain", "transform": transformJSON, "repeatCount": 0],
               "zero macro repeat count rejected")
    try reject(GestureMapping.self, ["kind": "tapChain", "transform": transformJSON, "repeatCount": 65],
               "excessive macro repeat count rejected")
    let excessiveSteps = Array(repeating: ["kind": "wait", "durationMS": 1] as [String: Any], count: 129)
    try reject(GestureMapping.self, ["kind": "tapChain", "transform": transformJSON, "macroSteps": excessiveSteps],
               "excessive macro step count rejected")
    try reject(KeymappingData.self, ["referenceAspectRatio": 0], "invalid aspect ratio rejected")

    let safe = CGRect(x: 30, y: 45, width: 960, height: 720)
    let viewport = KeymapViewport(safeRect: safe)
    let point = viewport.point(x: 0.25, y: 0.75)
    try expect(close(point.x, 270) && close(point.y, 585), "safe-area origins included")
    let unit = viewport.normalized(point)
    try expect(close(unit.x, 0.25) && close(unit.y, 0.75), "point to unit roundtrip")
    let fitted = KeymapViewport(safeRect: safe, referenceAspectRatio: 16.0 / 9.0, fitAspectRatio: true)
    try expect(close(fitted.rect.width, 960) && close(fitted.rect.height, 540), "16:9 fits 4:3")
    try expect(close(fitted.rect.minX, 30) && close(fitted.rect.minY, 135), "letterbox centered within safe rect")
    let wide = KeymapViewport(safeRect: CGRect(x: 20, y: 10, width: 1800, height: 600), referenceAspectRatio: 16.0 / 9.0, fitAspectRatio: true)
    try expect(close(wide.rect.width, 600 * 16.0 / 9.0) && close(wide.rect.midX, 920), "pillarbox centered")
    for scale: CGFloat in [0.5, 1, 2] {
        let scaled = KeymapViewport(safeRect: CGRect(x: safe.minX * scale, y: safe.minY * scale,
            width: safe.width * scale, height: safe.height * scale), referenceAspectRatio: 16.0 / 9.0, fitAspectRatio: true)
        let originalPoint = fitted.point(x: 0.2, y: 0.8)
        let scaledPoint = scaled.point(x: 0.2, y: 0.8)
        try expect(close(scaledPoint.x, originalPoint.x * scale) && close(scaledPoint.y, originalPoint.y * scale), "ratios scale across window sizes")
        let ratio = scaled.normalized(scaledPoint)
        try expect(close(ratio.x, 0.2) && close(ratio.y, 0.8), "scaled roundtrip")
    }
    let clamped = fitted.point(x: -1, y: 2)
    try expect(close(clamped.x, fitted.rect.minX) && close(clamped.y, fitted.rect.maxY), "forward ratios clamp")
    let clampInverse = fitted.normalized(CGPoint(x: -100, y: 9999))
    try expect(clampInverse == NormalizedPoint(x: 0, y: 1), "inverse ratios clamp")
    try expect(close(fitted.length(0.2), 192), "normalized diameter uses longest viewport axis")
    var radial = InputOptions()
    radial.deadzone = 0.2
    let insideDeadzone = InputResponse.vector(x: 0.1, y: 0.1, options: radial)
    try expect(close(insideDeadzone.dx, 0) && close(insideDeadzone.dy, 0), "radial deadzone removes small diagonals")
    let diagonal = InputResponse.vector(x: 1, y: 1, options: radial)
    try expect(hypot(diagonal.dx, diagonal.dy) <= 1.000001, "diagonal magnitude never exceeds one")
    try expect(close(diagonal.dx, diagonal.dy) && close(hypot(diagonal.dx, diagonal.dy), 1), "diagonal direction preserved at unit radius")
    radial.deadzone = 0
    radial.responseCurve = .exponential
    radial.responseExponent = 2
    let curvedStick = InputResponse.vector(x: 0.5, y: 0, options: radial)
    try expect(close(curvedStick.dx, 0.25) && close(curvedStick.dy, 0), "exponential joystick response squares half input")

    var mouse = InputOptions()
    mouse.deadzone = 0
    mouse.sensitivityX = 2
    mouse.sensitivityY = 3
    let sensitiveMouse = InputResponse.mouseVector(x: 3, y: 4, options: mouse)
    try expect(close(sensitiveMouse.dx, 6) && close(sensitiveMouse.dy, 12), "mouse independently applies X and Y sensitivity")
    mouse.sensitivityX = 1
    mouse.sensitivityY = 1
    mouse.acceleration = 1
    let acceleratedMouse = InputResponse.mouseVector(x: 10, y: 0, options: mouse)
    try expect(close(acceleratedMouse.dx, 15), "mouse acceleration scales raw delta by speed")
    mouse.acceleration = 0
    mouse.responseCurve = .exponential
    mouse.responseExponent = 2
    let curvedMouse = InputResponse.mouseVector(x: 10, y: 0, options: mouse)
    try expect(close(curvedMouse.dx, 5), "mouse response curve shapes half-range delta")
    mouse.deadzone = 0.5
    let quietMouse = InputResponse.mouseVector(x: 5, y: 0, options: mouse)
    try expect(close(quietMouse.dx, 0) && close(quietMouse.dy, 0), "mouse deadzone suppresses small deltas")
    let stickTarget = CGPoint(x: 10, y: 0)
    try expect(DragButtonGeometry.triggerDiameter(in: 90) == 30, "drag button uses inner trigger diameter")
    struct StickTestRandom: RandomNumberGenerator {
        var seed: UInt64 = 27

        mutating func next() -> UInt64 {
            seed = seed &* 6364136223846793005 &+ 1
            return seed
        }
    }
    var random = StickTestRandom()
    let samples = (0..<64).map { _ in
        InputResponse.stickWaypoint(around: stickTarget, center: .zero, radius: 10, jitter: .high, using: &random)
    }
    let depths = samples.map { hypot($0.x, $0.y) }
    try expect(Set(depths.map { Int($0 * 100) }).count > 10, "full tilt varies across many depths")
    try expect(samples.contains { $0.y > 0 } && samples.contains { $0.y < 0 }, "waypoints vary on both sides")
    try expect(depths.allSatisfy { (9.35...10.000001).contains($0) }, "waypoints stay inside stick radius")
    let idle = InputResponse.stickWaypoint(around: .zero, center: .zero, radius: 10, jitter: .high, using: &random)
    let disabled = InputResponse.stickWaypoint(around: stickTarget, center: .zero, radius: 10, jitter: .none, using: &random)
    try expect(idle == .zero && disabled == stickTarget, "neutral and disabled stick positions remain exact")
    let stickMidway = InputResponse.stickTransition(from: .zero, to: stickTarget, progress: 0.5,
                                                  bend: 0.08, center: .zero, radius: 10)
    try expect(stickMidway.x > 0 && stickMidway.x < 10 && stickMidway.y > 0,
               "stick approaches the target through a bent path")
    let stickSettled = InputResponse.stickTransition(from: .zero, to: stickTarget, progress: 1.2,
                                                   bend: 0.08, center: .zero, radius: 10)
    try expect(stickSettled == stickTarget, "stick finishes on its exact target")
    let stickEdge = InputResponse.stickTransition(from: CGPoint(x: 10, y: 0), to: CGPoint(x: 10, y: 10),
                                                progress: 0.5, bend: -0.08, center: .zero, radius: 10)
    try expect(hypot(stickEdge.x, stickEdge.y) <= 10.000001, "stick path stays within its radius")
    let boundedLower = InputResponse.bounded(CGPoint(x: -100, y: 9999))
    let boundedUpper = InputResponse.bounded(CGPoint(x: 9999, y: -100))
    try expect(close(boundedLower.x, 31) && close(boundedLower.y, 764), "touch bounds clamp to safe rect with one-point inset")
    try expect(close(boundedUpper.x, 989) && close(boundedUpper.y, 46), "opposite touch boundaries clamp")
    try verifyMacroScheduler()
    print("PlayTools native model/viewport/input-response/macro tests: \(checks) checks passed")
} catch {
    fputs("PlayTools model test failed: \(error)\n", stderr)
    exit(1)
}
'''


def model_sources(root):
    element = (root / "PlayTools/Editor/Models/Elements/Element.swift").read_text(encoding="utf-8-sig")
    models = (root / "PlayTools/Keymap/InputModels.swift").read_text(encoding="utf-8-sig")
    key_names = (root / "PlayTools/Keymap/KeyCodeNames.swift").read_text(encoding="utf-8-sig")
    keymapping = (root / "PlayTools/Keymap/Keymapping.swift").read_text(encoding="utf-8-sig")
    marker = "struct KeymappingData: Codable {"
    if keymapping.count(marker) != 1:
        raise RuntimeError("Cannot uniquely find KeymappingData boundary")
    tail = "import Foundation\nimport CoreGraphics\n" + marker + keymapping.split(marker, 1)[1]
    for name in ("struct KeymappingData", "extension KeymappingData", "struct KeymapConfig"):
        if name not in tail:
            raise RuntimeError(f"Missing expected model declaration: {name}")
    if "class Keymapping" in tail or "import UIKit" in tail:
        raise RuntimeError("Harness unexpectedly includes application/runtime code")
    actions = (root / "PlayTools/Controls/Backend/Action/PlayAction.swift").read_text(encoding="utf-8-sig")
    start, end = "enum InputResponse {", "class ButtonAction: Action {"
    if actions.count(start) != 1 or actions.count(end) != 1:
        raise RuntimeError("Cannot uniquely locate pure InputResponse boundaries")
    response = "import Foundation\nimport CoreGraphics\n" + start + actions.split(start, 1)[1].split(end, 1)[0]
    if "UITouch" in response or "import UIKit" in response:
        raise RuntimeError("InputResponse extraction unexpectedly includes UIKit runtime code")
    runtime = (root / "PlayTools/Controls/Backend/AdvancedInputRuntime.swift").read_text(encoding="utf-8-sig")
    gesture_start, gesture_end = "final class GestureAction: Action {", "private final class GameplayInputHUD: UIView {"
    if runtime.count(gesture_start) != 1 or runtime.count(gesture_end) != 1:
        raise RuntimeError("Cannot uniquely locate GestureAction scheduler boundaries")
    gesture = "import Foundation\nimport CoreGraphics\nimport QuartzCore\n" + gesture_start + runtime.split(gesture_start, 1)[1].split(gesture_end, 1)[0]
    return {"Element.swift": element, "InputModels.swift": models, "KeyCodeNames.swift": key_names, "KeymappingData.swift": tail,
            "InputResponse.swift": response, "GestureAction.swift": gesture,
            "MacroRuntimeTestSupport.swift": RUNTIME_SUPPORT, "main.swift": HARNESS}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-only", action="store_true")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    sources = model_sources(root)
    if args.check_only:
        print(f"Assembled {len(sources)} native Swift model/harness sources ({sum(map(len, sources.values()))} characters); no compiler invoked.")
        return 0
    if platform.system() != "Darwin":
        print("Native tests require macOS; use --check-only on Windows. No Apple command was invoked.", file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory(prefix="playtools-model-tests-") as directory:
        folder = Path(directory)
        files = []
        for name, source in sources.items():
            path = folder / name
            path.write_text(source, encoding="utf-8")
            files.append(str(path))
        binary = folder / "model-tests"
        subprocess.run(["xcrun", "swiftc", "-swift-version", "5", *files, "-o", str(binary)], check=True)
        subprocess.run([str(binary)], check=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
