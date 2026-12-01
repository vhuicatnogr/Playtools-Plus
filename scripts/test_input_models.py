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
    try expect(map.activeLayerID == map.layers[0].id, "active layer identifier survives")
    try expect(map.gestureModels.count == 3, "all gesture kinds survive")
    try expect(map.gestureModels[0].controlPoint == NormalizedPoint(x: 0.4, y: 0.2), "arc control point survives")
    try expect(map.gestureModels[1].kind == .pinch, "pinch kind survives")
    try expect(map.gestureModels[2].tapSteps.count == 2 && map.gestureModels[2].tapSteps[1].delayMS == 175, "tap timing survives")
    try expect(map.buttonModels[0].options?.triggerMode == .toggle, "trigger mode survives")
    try expect(close(map.buttonModels[0].options?.sensitivityX ?? 0, 1.8), "sensitivity survives")
    try expect(map.joystickModel[0].options?.responseCurve == .exponential, "joystick curve survives")
    try expect(map.fitAspectRatio && close(map.referenceAspectRatio ?? 0, 16.0 / 9.0), "aspect policy survives")
    try expect(map.coordinateVersion == 3, "coordinate version survives")
    try expect(map.buttonModels[0].options?.layerSwitcher == true, "layer switch control flag survives")
    try expect(map.buttonModels[0].options?.layerTargetID == map.layers[0].id, "layer switch target survives")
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
    map.mouseAreaModel = [MouseArea(transform: normalized)]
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
    map.gestureModels = [swipe, pinch, chain]
    var layer = InputLayer(name: "Combat")
    layer.id = "combat-target"
    layer.hotkey = 6
    layer.holdModifier = true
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
    let sparseLayer = try decode(InputLayer.self, ["name": "Menu"])
    try expect(sparseLayer.buttonModels.isEmpty && sparseLayer.gestureModels.isEmpty && !sparseLayer.holdModifier, "sparse layer decodes")
    let sparseOptions = try decode(InputOptions.self, [:])
    try expect(!sparseOptions.tapJitter, "old button options keep centered taps")
    let jitterOptions = try decode(InputOptions.self, ["tapJitter": true])
    let savedJitter = try JSONDecoder().decode(InputOptions.self, from: JSONEncoder().encode(jitterOptions))
    try expect(savedJitter.tapJitter, "enabled tap jitter survives a roundtrip")
    try expect(close(sparseOptions.sensitivityX, 1) && close(sparseOptions.deadzone, 0.12), "sparse options default")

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
    let boundedLower = InputResponse.bounded(CGPoint(x: -100, y: 9999))
    let boundedUpper = InputResponse.bounded(CGPoint(x: 9999, y: -100))
    try expect(close(boundedLower.x, 31) && close(boundedLower.y, 764), "touch bounds clamp to safe rect with one-point inset")
    try expect(close(boundedUpper.x, 989) && close(boundedUpper.y, 46), "opposite touch boundaries clamp")
    print("PlayTools native model/viewport/input-response tests: \(checks) checks passed")
} catch {
    fputs("PlayTools model test failed: \(error)\n", stderr)
    exit(1)
}
'''


def model_sources(root):
    element = (root / "PlayTools/Editor/Models/Elements/Element.swift").read_text(encoding="utf-8-sig")
    models = (root / "PlayTools/Keymap/InputModels.swift").read_text(encoding="utf-8-sig")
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
    return {"Element.swift": element, "InputModels.swift": models, "KeymappingData.swift": tail,
            "InputResponse.swift": response, "main.swift": HARNESS}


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
