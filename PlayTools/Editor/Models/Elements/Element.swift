import Foundation
import GameController
import CoreGraphics

struct KeyModelTransform: Codable, Equatable {
    var size: CGFloat
    var xCoord: CGFloat
    var yCoord: CGFloat
    init(size: CGFloat, xCoord: CGFloat, yCoord: CGFloat) {
        self.size = size
        self.xCoord = xCoord
        self.yCoord = yCoord
    }
    enum CodingKeys: String, CodingKey { case size, xCoord, yCoord, normalized }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let normalized = try values.decodeIfPresent(Bool.self, forKey: .normalized) ?? false
        size = try values.decode(CGFloat.self, forKey: .size) / (normalized ? 1 : 100)
        xCoord = try values.decode(CGFloat.self, forKey: .xCoord)
        yCoord = try values.decode(CGFloat.self, forKey: .yCoord)
        guard [size, xCoord, yCoord].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                debugDescription: "Control coordinates and size must be normalized ratios"))
        }
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(size, forKey: .size)
        try values.encode(xCoord, forKey: .xCoord)
        try values.encode(yCoord, forKey: .yCoord)
        try values.encode(true, forKey: .normalized)
    }
}

protocol BaseElement: Codable {
    var keyName: String { get set }
    var transform: KeyModelTransform { get set }
}

struct Button: BaseElement {
    var keyCode: Int
    var keyName: String
    var transform: KeyModelTransform
    var options: InputOptions?
}

enum JoystickMode: Int, Codable { case FIXED, FLOATING }

struct Joystick: BaseElement {
    static let defaultMode = JoystickMode.FIXED
    var upKeyCode: Int
    var rightKeyCode: Int
    var downKeyCode: Int
    var leftKeyCode: Int
    var keyName: String = "Keyboard"
    var transform: KeyModelTransform
    var mode: JoystickMode?
    var options: InputOptions?

    var keySummary: String {
        [upKeyCode, leftKeyCode, downKeyCode, rightKeyCode]
            .compactMap { KeyCodeNames.keyCodes[$0] }
            .joined(separator: " ")
    }
}

struct MouseArea: BaseElement {
    var keyName: String
    var transform: KeyModelTransform
    var options: InputOptions?
    var activationKey: String?
    var resolvedOptions: InputOptions {
        if let options = options { return options }
        var defaults = InputOptions()
        defaults.deadzone = 0
        return defaults
    }
    init(transform: KeyModelTransform) {
        self.transform = transform
        self.keyName = "Mouse"
        self.activationKey = nil
    }
    init(keyName: String, transform: KeyModelTransform) {
        self.transform = transform
        self.keyName = keyName
        self.activationKey = nil
    }
}

struct Swipe: BaseElement {
    var keyName: String
    var transform: KeyModelTransform
    var angle: CGFloat
}
