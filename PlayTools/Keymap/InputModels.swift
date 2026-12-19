import Foundation
import CoreGraphics

// Version 3 stores every position, diameter and gesture radius as a unit ratio.
enum TriggerMode: String, Codable, CaseIterable { case tap, hold, toggle, macro }
enum ResponseCurve: String, Codable, CaseIterable { case linear, exponential }
enum GestureKind: String, Codable, CaseIterable { case swipe, pinch, tapChain }
enum GestureEasing: String, Codable, CaseIterable { case linear, easeInOut, easeOut }

enum JitterLevel: String, Codable, CaseIterable {
    case none, low, medium, high

    var buttonRadiusFraction: CGFloat {
        switch self {
        case .none: return 0
        case .low: return 0.25
        case .medium: return 0.55
        case .high: return 1
        }
    }

    var joystickJitterAngle: CGFloat {
        switch self {
        case .none: return 0
        case .low: return .pi / 100
        case .medium: return .pi / 50
        case .high: return .pi / 25
        }
    }

    var joystickDepthFraction: CGFloat {
        switch self {
        case .none: return 0
        case .low: return 0.015
        case .medium: return 0.035
        case .high: return 0.065
        }
    }

    var joystickTransitionDuration: TimeInterval {
        switch self {
        case .none: return 0
        case .low: return 0.045
        case .medium: return 0.085
        case .high: return 0.14
        }
    }
}

enum DragButtonGeometry {
    static func triggerDiameter(in dragDiameter: CGFloat) -> CGFloat { dragDiameter / 3 }
}

struct InputOptions: Codable {
    var triggerMode: TriggerMode = .hold
    var tapJitter = false
    var sensitivityX: CGFloat = 1
    var sensitivityY: CGFloat = 1
    var acceleration: CGFloat = 0
    var deadzone: CGFloat = 0.12
    var responseCurve: ResponseCurve = .linear
    var responseExponent: CGFloat = 2
    var walkRadius: CGFloat = 0.65
    var sprintThreshold: CGFloat = 0.9
    var sprintKey: String = "Lshft"
    var joystickModifierPercent: CGFloat?
    var recenterMargin: CGFloat = 0.06
    var layerSwitcher = false
    var layerTargetID: String?

    var keyboardModifiedRadius: CGFloat {
        joystickModifierPercent.map { walkRadius * $0 / 100 } ?? 1
    }

    enum CodingKeys: String, CodingKey {
        case joystickModifierPercent
        case triggerMode, sensitivityX, sensitivityY, acceleration, deadzone
        case responseCurve, responseExponent, walkRadius, sprintThreshold, sprintKey, recenterMargin
        case layerSwitcher, layerTargetID, tapJitter
    }
}

extension InputOptions {
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        triggerMode = try values.decodeIfPresent(TriggerMode.self, forKey: .triggerMode) ?? .hold
        tapJitter = try values.decodeIfPresent(Bool.self, forKey: .tapJitter) ?? false
        sensitivityX = try values.decodeIfPresent(CGFloat.self, forKey: .sensitivityX) ?? 1
        sensitivityY = try values.decodeIfPresent(CGFloat.self, forKey: .sensitivityY) ?? 1
        acceleration = try values.decodeIfPresent(CGFloat.self, forKey: .acceleration) ?? 0
        deadzone = try values.decodeIfPresent(CGFloat.self, forKey: .deadzone) ?? 0.12
        responseCurve = try values.decodeIfPresent(ResponseCurve.self, forKey: .responseCurve) ?? .linear
        responseExponent = try values.decodeIfPresent(CGFloat.self, forKey: .responseExponent) ?? 2
        walkRadius = try values.decodeIfPresent(CGFloat.self, forKey: .walkRadius) ?? 0.65
        sprintThreshold = try values.decodeIfPresent(CGFloat.self, forKey: .sprintThreshold) ?? 0.9
        sprintKey = try values.decodeIfPresent(String.self, forKey: .sprintKey) ?? "Lshft"
        joystickModifierPercent = try values.decodeIfPresent(CGFloat.self, forKey: .joystickModifierPercent)
        recenterMargin = try values.decodeIfPresent(CGFloat.self, forKey: .recenterMargin) ?? 0.06
        layerSwitcher = try values.decodeIfPresent(Bool.self, forKey: .layerSwitcher) ?? false
        layerTargetID = try values.decodeIfPresent(String.self, forKey: .layerTargetID)
        guard [sensitivityX, sensitivityY, acceleration, deadzone, responseExponent,
               walkRadius, sprintThreshold, recenterMargin].allSatisfy({ $0.isFinite }),
              (0.01...20).contains(sensitivityX), (0.01...20).contains(sensitivityY),
              (0...4).contains(acceleration), (0...0.95).contains(deadzone),
              (1...6).contains(responseExponent), (0...1).contains(walkRadius),
              (joystickModifierPercent.map { (50...200).contains($0) } ?? true),
              (0.01...1).contains(sprintThreshold), (0.01...0.25).contains(recenterMargin) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                debugDescription: "Input options are outside supported limits"))
        }
    }
}

struct NormalizedPoint: Codable, Equatable {
    var x: CGFloat
    var y: CGFloat
    var cgPoint: CGPoint { CGPoint(x: x.absoluteX, y: y.absoluteY) }

    init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        x = try values.decode(CGFloat.self, forKey: .x)
        y = try values.decode(CGFloat.self, forKey: .y)
        guard x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                debugDescription: "Coordinates must be finite ratios between zero and one"))
        }
    }
}

struct TapStep: Codable {
    var point: NormalizedPoint
    var delayMS: Int = 100
}

enum MacroStepKind: String, Codable, CaseIterable {
    case tap, wait, swipe, pinch, layer, cursor, stop, tapBurst, autoClick

    var isClick: Bool { self == .tap || self == .tapBurst || self == .autoClick }
    var usesTouch: Bool { isClick || self == .swipe || self == .pinch }
    var endsSequence: Bool { self == .layer || self == .cursor || self == .stop }
}

struct MacroLayerCondition: Codable {
    // A missing identifier represents the Default layer.
    var layerID: String?
    var inverted = false

    func matches(_ activeLayerID: String?) -> Bool {
        (layerID == activeLayerID) != inverted
    }
}

struct MacroStep: Codable {
    var kind: MacroStepKind = .tap
    var point: NormalizedPoint
    var endPoint: NormalizedPoint?
    var delayMS: Int = 0
    var durationMS: Int = 120
    var easing: GestureEasing = .easeInOut
    var pinchStartRadius: CGFloat = 0.04
    var pinchEndRadius: CGFloat = 0.12
    var condition: MacroLayerCondition?
    var targetLayerID: String?
    var cursorMode: LayerCursorMode?
    var toggleCursor: Bool?
    var burstCount: Int?
    var burstGapMS: Int?
    var autoClickIntervalMS: Int?

    var resolvedBurstCount: Int { burstCount ?? 3 }
    var resolvedBurstGapMS: Int { burstGapMS ?? 100 }
    var resolvedAutoClickIntervalMS: Int { autoClickIntervalMS ?? 80 }
    var autoClickHoldMS: Int { min(40, resolvedAutoClickIntervalMS / 2) }

    enum CodingKeys: String, CodingKey {
        case kind, point, endPoint, delayMS, durationMS, easing, pinchStartRadius, pinchEndRadius
        case condition, targetLayerID, cursorMode, toggleCursor, burstCount, burstGapMS, autoClickIntervalMS
    }

    var isValid: Bool {
        let points = [point] + (endPoint.map { [$0] } ?? [])
        let coordinatesValid = points.allSatisfy {
            $0.x.isFinite && $0.y.isFinite && (0...1).contains($0.x) && (0...1).contains($0.y)
        }
        let minimumDuration = kind.usesTouch ? 16 : 0
        return (2...64).contains(resolvedBurstCount) && (20...60000).contains(resolvedBurstGapMS) &&
            (32...1000).contains(resolvedAutoClickIntervalMS) && coordinatesValid && (0...60000).contains(delayMS) &&
            (minimumDuration...60000).contains(durationMS) &&
            pinchStartRadius.isFinite && pinchEndRadius.isFinite &&
            (0...0.5).contains(pinchStartRadius) && (0...0.5).contains(pinchEndRadius)
    }
}

extension MacroStep {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(point: try values.decodeIfPresent(NormalizedPoint.self, forKey: .point) ??
            NormalizedPoint(x: 0.5, y: 0.5))
        kind = try values.decodeIfPresent(MacroStepKind.self, forKey: .kind) ?? .tap
        endPoint = try values.decodeIfPresent(NormalizedPoint.self, forKey: .endPoint)
        delayMS = try values.decodeIfPresent(Int.self, forKey: .delayMS) ?? 0
        durationMS = try values.decodeIfPresent(Int.self, forKey: .durationMS) ?? 120
        easing = try values.decodeIfPresent(GestureEasing.self, forKey: .easing) ?? .easeInOut
        pinchStartRadius = try values.decodeIfPresent(CGFloat.self, forKey: .pinchStartRadius) ?? 0.04
        pinchEndRadius = try values.decodeIfPresent(CGFloat.self, forKey: .pinchEndRadius) ?? 0.12
        condition = try values.decodeIfPresent(MacroLayerCondition.self, forKey: .condition)
        targetLayerID = try values.decodeIfPresent(String.self, forKey: .targetLayerID)
        cursorMode = try values.decodeIfPresent(LayerCursorMode.self, forKey: .cursorMode)
        toggleCursor = try values.decodeIfPresent(Bool.self, forKey: .toggleCursor)
        burstCount = try values.decodeIfPresent(Int.self, forKey: .burstCount)
        burstGapMS = try values.decodeIfPresent(Int.self, forKey: .burstGapMS)
        autoClickIntervalMS = try values.decodeIfPresent(Int.self, forKey: .autoClickIntervalMS)
        guard isValid else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                debugDescription: "Macro coordinates, duration, delay or pinch radii are invalid"))
        }
    }
}

// Shared by the live scheduler and native model tests.
enum MacroPlaybackPolicy {
    static func shouldRepeat(completedCycles: Int, repeatCount: Int, loops: Bool,
                             triggerMode: TriggerMode, pressed: Bool, preview: Bool) -> Bool {
        let repeats = min(64, max(1, repeatCount))
        let continuous = !preview && loops &&
            (triggerMode == .toggle || (triggerMode == .hold && pressed))
        return completedCycles < repeats || continuous
    }
}

struct GestureMapping: BaseElement, Identifiable {
    var id: String = UUID().uuidString
    var keyCode: Int = 10
    var keyName: String = "G"
    var transform: KeyModelTransform
    var kind: GestureKind
    var endPoint = NormalizedPoint(x: 0.7, y: 0.5)
    var controlPoint: NormalizedPoint?
    var durationMS: Int = 300
    var easing: GestureEasing = .easeInOut
    var pinchStartRadius: CGFloat = 0.04
    var pinchEndRadius: CGFloat = 0.14
    var tapSteps: [TapStep] = []
    var macroSteps: [MacroStep] = []
    var repeatCount: Int = 1
    var loops = false
    var repeatGapMS: Int?
    var availableInAllLayers: Bool?
    var options: InputOptions?

    init(kind: GestureKind, transform: KeyModelTransform) {
        self.kind = kind
        self.transform = transform
    }
    var resolvedOptions: InputOptions {
        if let options = options { return options }
        var defaults = InputOptions()
        defaults.triggerMode = kind == .tapChain ? .macro : .tap
        return defaults
    }
    // Older profiles used tapSteps. Resolve them lazily so loading does not rewrite user files.
    func macroSteps(for activeLayerID: String?) -> [MacroStep] {
        let eligible = resolvedMacroSteps.filter { $0.condition?.matches(activeLayerID) ?? true }
        return eligible.firstIndex(where: { $0.kind.endsSequence }).map { Array(eligible[...$0]) } ?? eligible
    }

    var requiresHold: Bool {
        kind == .tapChain && resolvedMacroSteps.contains { $0.kind == .autoClick }
    }

    var resolvedMacroSteps: [MacroStep] {
        if !macroSteps.isEmpty { return macroSteps }
        if !tapSteps.isEmpty {
            return tapSteps.map { step in
                MacroStep(kind: .tap, point: step.point, delayMS: step.delayMS,
                          durationMS: 40, easing: .linear)
            }
        }
        return [MacroStep(kind: .tap,
                          point: NormalizedPoint(x: transform.xCoord, y: transform.yCoord),
                          durationMS: 40, easing: .linear)]
    }
    enum CodingKeys: String, CodingKey {
        case id, keyCode, keyName, transform, kind, endPoint, controlPoint
        case durationMS, easing, pinchStartRadius, pinchEndRadius, tapSteps, options
        case macroSteps, repeatCount, loops, repeatGapMS, availableInAllLayers
    }
}

extension GestureMapping {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try values.decode(GestureKind.self, forKey: .kind),
                  transform: try values.decode(KeyModelTransform.self, forKey: .transform))
        id = try values.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        keyCode = try values.decodeIfPresent(Int.self, forKey: .keyCode) ?? 10
        keyName = try values.decodeIfPresent(String.self, forKey: .keyName) ?? "G"
        endPoint = try values.decodeIfPresent(NormalizedPoint.self, forKey: .endPoint) ?? endPoint
        controlPoint = try values.decodeIfPresent(NormalizedPoint.self, forKey: .controlPoint)
        durationMS = try values.decodeIfPresent(Int.self, forKey: .durationMS) ?? 300
        easing = try values.decodeIfPresent(GestureEasing.self, forKey: .easing) ?? .easeInOut
        pinchStartRadius = try values.decodeIfPresent(CGFloat.self, forKey: .pinchStartRadius) ?? 0.04
        pinchEndRadius = try values.decodeIfPresent(CGFloat.self, forKey: .pinchEndRadius) ?? 0.14
        tapSteps = try values.decodeIfPresent([TapStep].self, forKey: .tapSteps) ?? []
        macroSteps = try values.decodeIfPresent([MacroStep].self, forKey: .macroSteps) ?? []
        repeatCount = try values.decodeIfPresent(Int.self, forKey: .repeatCount) ?? 1
        loops = try values.decodeIfPresent(Bool.self, forKey: .loops) ?? false
        repeatGapMS = try values.decodeIfPresent(Int.self, forKey: .repeatGapMS)
        availableInAllLayers = try values.decodeIfPresent(Bool.self, forKey: .availableInAllLayers)
        options = try values.decodeIfPresent(InputOptions.self, forKey: .options)
        guard (16...60000).contains(durationMS), tapSteps.count <= 128, macroSteps.count <= 128,
              (1...64).contains(repeatCount), (0...60000).contains(repeatGapMS ?? 0),
              tapSteps.allSatisfy({ (0...60000).contains($0.delayMS) }),
              macroSteps.allSatisfy({ $0.isValid }),
              pinchStartRadius.isFinite, pinchEndRadius.isFinite,
              (0...0.5).contains(pinchStartRadius), (0...0.5).contains(pinchEndRadius) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                debugDescription: "Gesture duration, radii or tap count is invalid"))
        }
    }
}

enum LayerCursorMode: String, Codable, CaseIterable {
    case inherit, locked, unlocked
}

struct InputLayer: Codable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var hotkey: Int?
    var holdModifier = false
    var cursorMode: LayerCursorMode?
    var buttonModels: [Button] = []
    var draggableButtonModels: [Button] = []
    var joystickModel: [Joystick] = []
    var mouseAreaModel: [MouseArea] = []
    var gestureModels: [GestureMapping] = []
    init(name: String) { self.name = name }
    enum CodingKeys: String, CodingKey {
        case id, name, hotkey, holdModifier, cursorMode, buttonModels, draggableButtonModels
        case joystickModel, mouseAreaModel, gestureModels
    }
}

extension InputLayer {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try values.decode(String.self, forKey: .name))
        id = try values.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        hotkey = try values.decodeIfPresent(Int.self, forKey: .hotkey)
        holdModifier = try values.decodeIfPresent(Bool.self, forKey: .holdModifier) ?? false
        cursorMode = try values.decodeIfPresent(LayerCursorMode.self, forKey: .cursorMode)
        buttonModels = try values.decodeIfPresent([Button].self, forKey: .buttonModels) ?? []
        draggableButtonModels = try values.decodeIfPresent([Button].self, forKey: .draggableButtonModels) ?? []
        joystickModel = try values.decodeIfPresent([Joystick].self, forKey: .joystickModel) ?? []
        mouseAreaModel = try values.decodeIfPresent([MouseArea].self, forKey: .mouseAreaModel) ?? []
        gestureModels = try values.decodeIfPresent([GestureMapping].self, forKey: .gestureModels) ?? []
    }
}

extension Notification.Name {
    static let playtoolsKeymapChanged = Notification.Name("PlayTools.keymapChanged")
}

// A pure geometry value shared by runtime, editor and the macOS model tests.
struct KeymapViewport {
    let rect: CGRect
    init(safeRect: CGRect, referenceAspectRatio: CGFloat? = nil, fitAspectRatio: Bool = false) {
        guard fitAspectRatio, let aspect = referenceAspectRatio, aspect.isFinite, aspect > 0,
              safeRect.width > 0, safeRect.height > 0 else {
            rect = safeRect
            return
        }
        if safeRect.width / safeRect.height > aspect {
            let width = safeRect.height * aspect
            rect = CGRect(x: safeRect.midX - width / 2, y: safeRect.minY,
                          width: width, height: safeRect.height)
        } else {
            let height = safeRect.width / aspect
            rect = CGRect(x: safeRect.minX, y: safeRect.midY - height / 2,
                          width: safeRect.width, height: height)
        }
    }
    func point(x: CGFloat, y: CGFloat) -> CGPoint {
        CGPoint(x: rect.minX + min(1, max(0, x)) * rect.width,
                y: rect.minY + min(1, max(0, y)) * rect.height)
    }
    func normalized(_ point: CGPoint) -> NormalizedPoint {
        NormalizedPoint(x: min(1, max(0, (point.x - rect.minX) / max(1, rect.width))),
                        y: min(1, max(0, (point.y - rect.minY) / max(1, rect.height))))
    }
    func length(_ ratio: CGFloat) -> CGFloat { ratio * max(rect.width, rect.height) }
}
