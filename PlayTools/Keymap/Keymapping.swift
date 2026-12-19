// swiftlint:disable file_length type_body_length line_length
import Foundation
import CoreGraphics

let keymap = Keymapping.shared

final class Keymapping {
    static let shared = Keymapping()
    let bundleIdentifier: String
    private let stateLock = NSRecursiveLock()
    private let baseKeymapURL: URL
    private let configURL: URL
    private var configuration: KeymapConfig
    private var keymapIdx = 0
    private var cachedMap: KeymappingData
    private var heldLayers: [(key: String, id: String)] = []
    private var pressedShortcuts = Set<String>()

    private func locked<T>(_ work: () throws -> T) rethrows -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return try work()
    }

    init() {
        let identifier = Bundle.main.bundleIdentifier ?? "unknown.application"
        let directory = URL(fileURLWithPath: "/Users/\(NSUserName())/Library/Containers/io.playcover.PlayCover")
            .appendingPathComponent("Keymapping").appendingPathComponent(identifier)
        bundleIdentifier = identifier
        baseKeymapURL = directory
        configURL = directory.appendingPathComponent(".config.plist")
        let defaultURL = directory.appendingPathComponent("default.plist")
        configuration = KeymapConfig(defaultKm: defaultURL, keymapOrder: [defaultURL])
        cachedMap = KeymappingData(bundleIdentifier: identifier)
        do {
            try FileManager.default.createDirectory(at: baseKeymapURL, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: configURL.path) {
                let loaded = try PropertyListDecoder().decode(KeymapConfig.self, from: Data(contentsOf: configURL))
                let urls = loaded.keymapOrder.filter { $0.deletingLastPathComponent().standardizedFileURL == baseKeymapURL.standardizedFileURL }
                if !urls.isEmpty {
                    configuration = KeymapConfig(defaultKm: loaded.defaultKm,
                        keymapOrder: urls.reduce(into: []) { result, url in
                            if !result.contains(url) { result.append(url) }
                        })
                }
            }
            keymapIdx = configuration.keymapOrder.firstIndex(of: configuration.defaultKm) ?? 0
            let selected = configuration.keymapOrder[keymapIdx]
            if FileManager.default.fileExists(atPath: selected.path) {
                cachedMap = try Self.decodeProfile(Data(contentsOf: selected))
            } else {
                try persist(cachedMap, at: selected)
            }
            try persistConfig()
        } catch {
            // Preserve unreadable profiles on disk for recovery.
            print("[PlayTools] Could not load keymap: \(error)")
        }
    }

    var keymapConfig: KeymapConfig {
        get { locked { configuration } }
        set {
            locked {
                guard !newValue.keymapOrder.isEmpty,
                      newValue.keymapOrder.allSatisfy({ $0.deletingLastPathComponent().standardizedFileURL == baseKeymapURL.standardizedFileURL }) else { return }
                configuration = newValue
                keymapIdx = min(keymapIdx, configuration.keymapOrder.count - 1)
                do { try persistConfig() } catch { print("[PlayTools] Config save failed: \(error)") }
            }
        }
    }
    var currentKeymapURL: URL { locked { configuration.keymapOrder[keymapIdx] } }
    var currentKeymapName: String { currentKeymapURL.deletingPathExtension().lastPathComponent }
    var profiles: [String] { locked { configuration.keymapOrder.map { $0.deletingPathExtension().lastPathComponent } } }
    var currentKeymap: KeymappingData {
        get { locked { cachedMap } }
        set {
            locked {
                do {
                    var map = newValue
                    map.version = "3.0.0"
                    map.coordinateVersion = 3
                    if map.referenceAspectRatio == nil {
                        let rect = screen.unfittedContentRect
                        map.referenceAspectRatio = rect.width / max(1, rect.height)
                    }
                    try persist(map, at: configuration.keymapOrder[keymapIdx])
                    cachedMap = map
                } catch { print("[PlayTools] Keymap save failed: \(error)") }
            }
        }
    }

    var activeLayerID: String? { locked { heldLayers.last?.id ?? cachedMap.activeLayerID } }
    var activeKeymap: KeymappingData {
        get {
            locked {
                var map = cachedMap
                let activeID = heldLayers.last?.id ?? map.activeLayerID
                if let layer = map.layers.first(where: { $0.id == activeID }) {
                    map.buttonModels = layer.buttonModels
                    map.draggableButtonModels = layer.draggableButtonModels
                    map.joystickModel = layer.joystickModel
                    map.mouseAreaModel = layer.mouseAreaModel
                    map.gestureModels = layer.gestureModels
                }
                map.activeLayerID = activeID
                return map
            }
        }
        set {
            locked {
                var profile = cachedMap
                let selected = heldLayers.last?.id ?? profile.activeLayerID
                if let index = profile.layers.firstIndex(where: { $0.id == selected }) {
                    profile.layers[index].buttonModels = newValue.buttonModels
                    profile.layers[index].draggableButtonModels = newValue.draggableButtonModels
                    profile.layers[index].joystickModel = newValue.joystickModel
                    profile.layers[index].mouseAreaModel = newValue.mouseAreaModel
                    profile.layers[index].gestureModels = newValue.gestureModels
                } else {
                    profile.buttonModels = newValue.buttonModels
                    profile.draggableButtonModels = newValue.draggableButtonModels
                    profile.joystickModel = newValue.joystickModel
                    profile.mouseAreaModel = newValue.mouseAreaModel
                    profile.gestureModels = newValue.gestureModels
                }
                // Profile settings are shared across all layers.
                profile.cursorToggleKeyCode = newValue.cursorToggleKeyCode
                profile.cursorShortcutCustomized = newValue.cursorShortcutCustomized
                profile.hudToggleKeyCode = newValue.hudToggleKeyCode
                profile.referenceAspectRatio = newValue.referenceAspectRatio
                profile.fitAspectRatio = newValue.fitAspectRatio
                currentKeymap = profile
            }
        }
    }

    func selectProfile(at index: Int) {
        locked {
            guard configuration.keymapOrder.indices.contains(index) else { return }
            do {
                let map = try Self.decodeProfile(Data(contentsOf: configuration.keymapOrder[index]))
                heldLayers.removeAll()
                pressedShortcuts.removeAll()
                keymapIdx = index
                cachedMap = map
                configuration.defaultKm = configuration.keymapOrder[index]
                try persistConfig()
                changed()
            } catch { print("[PlayTools] Profile selection failed: \(error)") }
        }
    }
    func nextKeymap() { selectProfile(at: locked { (keymapIdx + 1) % configuration.keymapOrder.count }) }
    func previousKeymap() { selectProfile(at: locked { (keymapIdx - 1 + configuration.keymapOrder.count) % configuration.keymapOrder.count }) }

    func duplicateProfile(name: String) {
        do { try importProfile(exportCurrentProfile(), name: name) }
        catch { print("[PlayTools] Profile duplication failed: \(error)") }
    }
    func exportCurrentProfile() throws -> Data {
        try locked {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            var exported = cachedMap
            exported.version = "3.0.0"
            exported.coordinateVersion = 3
            return try encoder.encode(exported)
        }
    }
    func importProfile(_ data: Data, name: String) throws {
        try locked {
            guard data.count <= 4 * 1024 * 1024 else { throw KeymapError.invalid("Profile exceeds 4 MB") }
            var map = try Self.decodeProfile(data)
            map.bundleIdentifier = bundleIdentifier
            let safeName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !safeName.isEmpty, safeName.count <= 80,
                  !safeName.contains("/"), !safeName.contains("\\"), safeName != ".", safeName != ".." else {
                throw KeymapError.invalid("Choose a profile name without path separators")
            }
            var url = baseKeymapURL.appendingPathComponent(safeName).appendingPathExtension("plist")
            var suffix = 2
            while FileManager.default.fileExists(atPath: url.path) {
                url = baseKeymapURL.appendingPathComponent("\(safeName) \(suffix)").appendingPathExtension("plist")
                suffix += 1
            }
            map.version = "3.0.0"
            map.coordinateVersion = 3
            try persist(map, at: url)
            configuration.keymapOrder.append(url)
            configuration.defaultKm = url
            try persistConfig()
            keymapIdx = configuration.keymapOrder.count - 1
            cachedMap = map
            heldLayers.removeAll()
            pressedShortcuts.removeAll()
            changed()
        }
    }

    func selectLayer(id: String?) {
        locked {
            guard id == nil || cachedMap.layers.contains(where: { $0.id == id }) else { return }
            heldLayers.removeAll()
            var map = cachedMap
            map.activeLayerID = id
            currentKeymap = map
            changed()
        }
    }
    func addLayer(name: String) {
        locked {
            var map = cachedMap
            let layer = InputLayer(name: name)
            map.layers.append(layer)
            map.activeLayerID = layer.id
            currentKeymap = map
            changed()
        }
    }
    func duplicateLayer(name: String) {
        locked {
            let source = activeKeymap
            var layer = InputLayer(name: name)
            layer.cursorMode = source.layers.first { $0.id == source.activeLayerID }?.cursorMode
            layer.buttonModels = source.buttonModels
            layer.draggableButtonModels = source.draggableButtonModels
            layer.joystickModel = source.joystickModel
            layer.mouseAreaModel = source.mouseAreaModel
            layer.gestureModels = source.gestureModels.map { gesture in
                var copy = gesture
                copy.id = UUID().uuidString
                return copy
            }
            var map = cachedMap
            map.layers.append(layer)
            map.activeLayerID = layer.id
            heldLayers.removeAll()
            currentKeymap = map
            changed()
        }
    }
    func deleteLayer(id: String) throws {
        try locked {
            var map = cachedMap
            guard map.deleteLayer(id: id) else { return }
            try persist(map, at: configuration.keymapOrder[keymapIdx])
            cachedMap = map
            heldLayers.removeAll()
            pressedShortcuts.removeAll()
            changed()
        }
    }

    func updateLayerShortcut(id: String?, hotkey: Int?, hold: Bool) {
        locked {
            var map = cachedMap
            guard let index = map.layers.firstIndex(where: { $0.id == id }) else { return }
            map.layers[index].hotkey = hotkey
            map.layers[index].holdModifier = hold
            currentKeymap = map
        }
    }

    func updateLayerCursor(id: String, mode: LayerCursorMode) {
        locked {
            var map = cachedMap
            guard let index = map.layers.firstIndex(where: { $0.id == id }) else { return }
            map.layers[index].cursorMode = mode == .inherit ? nil : mode
            currentKeymap = map
        }
    }

    // Called before ordinary keyboard handlers so layer hotkeys cannot leave old touches held.
    @discardableResult
    func handleShortcut(key: String, pressed: Bool, isRepeat: Bool) -> Bool {
        locked {
            if !pressed && pressedShortcuts.contains(key) {
                pressedShortcuts.remove(key)
                if heldLayers.contains(where: { $0.key == key }) {
                    heldLayers.removeAll { $0.key == key }
                    changed()
                }
                return true
            }
            let allButtons = cachedMap.buttonModels + cachedMap.layers.flatMap { $0.buttonModels }
            if let control = allButtons.first(where: { button in
                button.options?.layerSwitcher == true &&
                    (button.keyCode == KeyCodeNames.defaultCode ? button.keyName :
                        KeyCodeNames.keyCodes[button.keyCode]) == key
            }), let target = control.options?.layerTargetID,
               cachedMap.layers.contains(where: { $0.id == target }) {
                guard pressed && !isRepeat else { return true }
                return performLayerShortcut(key: key, id: target,
                    hold: control.options?.triggerMode == .hold)
            }
            guard let layer = cachedMap.layers.first(where: {
                guard let code = $0.hotkey else { return false }
                return KeyCodeNames.keyCodes[code] == key
            }) else { return false }
            guard pressed && !isRepeat else { return true }
            return performLayerShortcut(key: key, id: layer.id, hold: layer.holdModifier)
        }
    }
    private func performLayerShortcut(key: String, id: String, hold: Bool) -> Bool {
        guard pressedShortcuts.insert(key).inserted else { return true }
        if hold {
            heldLayers.append((key: key, id: id))
        } else {
            var map = cachedMap
            map.activeLayerID = map.activeLayerID == id ? nil : id
            currentKeymap = map
        }
        changed()
        return true
    }
    func resetHeldLayers() {
        locked {
            let hadHeldLayers = !heldLayers.isEmpty
            heldLayers.removeAll()
            pressedShortcuts.removeAll()
            if hadHeldLayers { changed() }
        }
    }
    @discardableResult
    func resetKeymap(path: URL) -> KeymappingData {
        locked {
            let empty = KeymappingData(bundleIdentifier: bundleIdentifier)
            do {
                try persist(empty, at: path)
                if path == currentKeymapURL {
                    cachedMap = empty
                    changed()
                }
            } catch { print("[PlayTools] Keymap reset failed: \(error)") }
            return empty
        }
    }

    private func changed() {
        ActionDispatcher.build()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .playtoolsKeymapChanged, object: nil)
        }
    }
    private func persistConfig() throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        try encoder.encode(configuration).write(to: configURL, options: .atomic)
    }
    private func persist(_ map: KeymappingData, at url: URL) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        let encoded = try encoder.encode(map)
        _ = try Self.decodeProfile(encoded)
        // Keep the first version-2 profile before its first version-3 save.
        if let previous = try? Data(contentsOf: url),
           let plist = try? PropertyListSerialization.propertyList(from: previous, format: nil) as? [String: Any],
           (plist["version"] as? String ?? "2.0.0").hasPrefix("2.") {
            let backup = url.appendingPathExtension("v2-backup")
            if !FileManager.default.fileExists(atPath: backup.path) { try previous.write(to: backup, options: .atomic) }
        }
        try encoded.write(to: url, options: .atomic)
    }
    private static func decodeProfile(_ data: Data) throws -> KeymappingData {
        let map: KeymappingData
        if data.first(where: { ![9, 10, 13, 32].contains($0) }) == 123 {
            map = try JSONDecoder().decode(KeymappingData.self, from: data)
        } else { map = try PropertyListDecoder().decode(KeymappingData.self, from: data) }
        guard map.version.hasPrefix("2.0.") || map.version.hasPrefix("3.0.") else {
            throw KeymapError.invalid("Unsupported keymap version \(map.version)")
        }
        guard map.layers.count <= 64,
              Set(map.layers.map { $0.id }).count == map.layers.count,
              map.activeLayerID == nil || map.layers.contains(where: { $0.id == map.activeLayerID }) else {
            throw KeymapError.invalid("Invalid or duplicate layer identifiers")
        }
        return map
    }
}

enum KeymapError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        if case .invalid(let message) = self { return message }
        return nil
    }
}

struct KeymappingData: Codable {
    var buttonModels: [Button] = []
    var draggableButtonModels: [Button] = []
    var joystickModel: [Joystick] = []
    var mouseAreaModel: [MouseArea] = []
    var bundleIdentifier: String
    var version = "3.0.0"
    var coordinateVersion = 3
    var gestureModels: [GestureMapping] = []
    var layers: [InputLayer] = []
    var activeLayerID: String?
    var cursorToggleKeyCode: Int? = 226
    // Missing in older profiles, which may still have individual button settings.
    var buttonJitter: JitterLevel? = JitterLevel.none
    var joystickJitter: JitterLevel = .none
    var cursorShortcutCustomized = false
    var hudToggleKeyCode: Int? = 67
    var referenceAspectRatio: CGFloat?
    var fitAspectRatio = false
    enum CodingKeys: String, CodingKey {
        case buttonModels, draggableButtonModels, joystickModel, mouseAreaModel, bundleIdentifier, version
        case cursorShortcutCustomized, buttonJitter, joystickJitter
        case coordinateVersion, gestureModels, layers, activeLayerID, cursorToggleKeyCode, hudToggleKeyCode
        case referenceAspectRatio, fitAspectRatio, cursorToggleDisabled, hudToggleDisabled
    }
}

extension KeymappingData {
    mutating func deleteLayer(id: String) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return false }
        layers.remove(at: index)
        if activeLayerID == id { activeLayerID = nil }

        func targetsDeletedLayer(_ button: Button) -> Bool {
            button.options?.layerSwitcher == true && button.options?.layerTargetID == id
        }
        func referencesDeletedLayer(_ gesture: GestureMapping) -> Bool {
            gesture.kind == .tapChain && gesture.macroSteps.contains { step in
                step.condition?.layerID == id || (step.kind == .layer && step.targetLayerID == id)
            }
        }
        buttonModels.removeAll(where: targetsDeletedLayer)
        draggableButtonModels.removeAll(where: targetsDeletedLayer)
        gestureModels.removeAll(where: referencesDeletedLayer)
        for position in layers.indices {
            layers[position].buttonModels.removeAll(where: targetsDeletedLayer)
            layers[position].draggableButtonModels.removeAll(where: targetsDeletedLayer)
            layers[position].gestureModels.removeAll(where: referencesDeletedLayer)
        }
        return true
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(buttonModels, forKey: .buttonModels)
        try values.encode(draggableButtonModels, forKey: .draggableButtonModels)
        try values.encode(joystickModel, forKey: .joystickModel)
        try values.encode(mouseAreaModel, forKey: .mouseAreaModel)
        try values.encode(bundleIdentifier, forKey: .bundleIdentifier)
        try values.encode(version, forKey: .version)
        try values.encode(coordinateVersion, forKey: .coordinateVersion)
        try values.encode(gestureModels, forKey: .gestureModels)
        try values.encode(layers, forKey: .layers)
        try values.encode(fitAspectRatio, forKey: .fitAspectRatio)
        try values.encodeIfPresent(activeLayerID, forKey: .activeLayerID)
        try values.encodeIfPresent(referenceAspectRatio, forKey: .referenceAspectRatio)
        try values.encodeIfPresent(buttonJitter, forKey: .buttonJitter)
        try values.encode(joystickJitter, forKey: .joystickJitter)
        try values.encode(cursorShortcutCustomized, forKey: .cursorShortcutCustomized)
        try values.encodeIfPresent(cursorToggleKeyCode, forKey: .cursorToggleKeyCode)
        try values.encodeIfPresent(hudToggleKeyCode, forKey: .hudToggleKeyCode)
        try values.encode(cursorToggleKeyCode == nil, forKey: .cursorToggleDisabled)
        try values.encode(hudToggleKeyCode == nil, forKey: .hudToggleDisabled)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(bundleIdentifier: try values.decodeIfPresent(String.self, forKey: .bundleIdentifier) ?? "")
        version = try values.decodeIfPresent(String.self, forKey: .version) ?? "2.0.0"
        coordinateVersion = try values.decodeIfPresent(Int.self, forKey: .coordinateVersion) ?? 2
        buttonModels = try values.decodeIfPresent([Button].self, forKey: .buttonModels) ?? []
        draggableButtonModels = try values.decodeIfPresent([Button].self, forKey: .draggableButtonModels) ?? []
        joystickModel = try values.decodeIfPresent([Joystick].self, forKey: .joystickModel) ?? []
        mouseAreaModel = try values.decodeIfPresent([MouseArea].self, forKey: .mouseAreaModel) ?? []
        gestureModels = try values.decodeIfPresent([GestureMapping].self, forKey: .gestureModels) ?? []
        layers = try values.decodeIfPresent([InputLayer].self, forKey: .layers) ?? []
        activeLayerID = try values.decodeIfPresent(String.self, forKey: .activeLayerID)
        cursorToggleKeyCode = values.contains(.cursorToggleKeyCode) ? try values.decodeIfPresent(Int.self, forKey: .cursorToggleKeyCode) : 226
        buttonJitter = try values.decodeIfPresent(JitterLevel.self, forKey: .buttonJitter)
        joystickJitter = try values.decodeIfPresent(JitterLevel.self, forKey: .joystickJitter) ?? .none
        cursorShortcutCustomized = try values.decodeIfPresent(Bool.self, forKey: .cursorShortcutCustomized) ?? false
        // Backtick was the former default. Switch existing profiles to Option once.
        if cursorToggleKeyCode == 53 && !cursorShortcutCustomized { cursorToggleKeyCode = 226 }
        hudToggleKeyCode = values.contains(.hudToggleKeyCode) ? try values.decodeIfPresent(Int.self, forKey: .hudToggleKeyCode) : 67
        if try values.decodeIfPresent(Bool.self, forKey: .cursorToggleDisabled) == true { cursorToggleKeyCode = nil }
        if try values.decodeIfPresent(Bool.self, forKey: .hudToggleDisabled) == true { hudToggleKeyCode = nil }
        referenceAspectRatio = try values.decodeIfPresent(CGFloat.self, forKey: .referenceAspectRatio)
        fitAspectRatio = try values.decodeIfPresent(Bool.self, forKey: .fitAspectRatio) ?? false
        if let aspect = referenceAspectRatio, !aspect.isFinite || !(0.1...10).contains(aspect) {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid reference aspect ratio"))
        }
    }
}

struct KeymapConfig: Codable {
    var defaultKm: URL
    var keymapOrder: [URL]
}
