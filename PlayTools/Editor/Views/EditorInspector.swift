import Foundation
import UIKit

final class EditorInspector: UIView {
    private enum Category: String {
        case position = "Position & size"
        case behavior = "Behavior"
        case response = "Response"
        case movement = "Movement"
        case activation = "Activation"
        case gesture = "Gesture"
        case playback = "Playback"
        case blocks = "Macro steps"
    }

    var floatingOffset = CGPoint.zero
    var isPresented = false
    var pickMacroPoint: ((CGPoint) -> Void)?
    private let header = UIView()
    private let title = UILabel()
    private let done = UIButton(type: .system)
    private let footer = UIStackView()
    private lazy var bindLeftClick = inspectorButton("Bind LMB") { [weak self] in
        self?.bindSelectedToLeftClick()
    }
    private let divider = UIView()
    private let sidebar = UIStackView()
    private let categoryRowHeight: CGFloat = 34
    private let compactNavigation = UIButton(type: .system)
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var category: Category = .position
    private weak var displayedControl: ControlElement?
    private var expandedMacroStep: Int?
    private weak var expandedStepHeader: UIButton?

    init() {
        super.init(frame: .zero)
        EditorStyle.configurePanel(self)
        backgroundColor = UIColor(white: 0.10, alpha: 1)
        header.backgroundColor = UIColor(white: 0.15, alpha: 1)
        addSubview(header)
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        title.textColor = EditorStyle.text
        title.lineBreakMode = .byTruncatingTail
        header.addSubview(title)
        header.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(movePanel(_:))))
        done.setTitle(editorText("Done"), for: .normal)
        styleInspectorButton(done, prominent: true)
        done.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchUpInside)
        header.addSubview(done)

        sidebar.axis = .vertical
        sidebar.distribution = .fillEqually
        sidebar.spacing = 5
        addSubview(sidebar)
        styleInspectorButton(compactNavigation)
        compactNavigation.showsMenuAsPrimaryAction = true
        addSubview(compactNavigation)
        divider.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        addSubview(divider)

        scroll.indicatorStyle = .white
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.verticalScrollIndicatorInsets = UIEdgeInsets(top: 10, left: 0, bottom: 10, right: 7)
        scroll.keyboardDismissMode = .interactive
        addSubview(scroll)
        scroll.addSubview(stack)
        stack.axis = .vertical
        stack.spacing = 12
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 18, leading: 16, bottom: 22, trailing: 28)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])

        footer.spacing = 10
        footer.distribution = .fillEqually
        footer.addArrangedSubview(bindLeftClick)
        footer.addArrangedSubview(inspectorButton("Preview selected") { editor.view.previewSelected() })
        footer.addArrangedSubview(inspectorButton("Delete control") { editor.removeControl() })
        addSubview(footer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let compact = bounds.width < 475 || bounds.height < 310
        let headerHeight: CGFloat = 52
        let footerHeight: CGFloat = 54
        let sidebarWidth: CGFloat = compact ? 0 : 156
        let bodyTop = headerHeight + (compact ? 49 : 0)
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        let doneWidth = min(bounds.width / 2, max(74, done.intrinsicContentSize.width))
        done.frame = CGRect(x: max(0, bounds.width - doneWidth - 14), y: 9, width: doneWidth, height: 34)
        title.frame = CGRect(x: 16, y: 0, width: max(0, done.frame.minX - 26), height: headerHeight)
        sidebar.isHidden = compact
        compactNavigation.isHidden = !compact
        divider.isHidden = compact
        let rowCount = sidebar.arrangedSubviews.count
        sidebar.frame = CGRect(x: 10, y: headerHeight + 12, width: max(0, sidebarWidth - 20),
                               height: CGFloat(rowCount) * categoryRowHeight + CGFloat(max(0, rowCount - 1)) * sidebar.spacing)
        divider.frame = CGRect(x: sidebarWidth, y: headerHeight, width: 1,
                               height: max(0, bounds.height - headerHeight - footerHeight))
        compactNavigation.frame = CGRect(x: 16, y: headerHeight + 8, width: max(0, bounds.width - 32), height: 36)
        scroll.frame = CGRect(x: sidebarWidth, y: bodyTop, width: max(0, bounds.width - sidebarWidth),
                              height: max(0, bounds.height - bodyTop - footerHeight))
        footer.frame = CGRect(x: sidebarWidth + 16, y: max(bodyTop, bounds.height - footerHeight + 7),
                              width: max(0, bounds.width - sidebarWidth - 44), height: 36)
    }

    func close() {
        editor.view.endEditing(true)
        let wasPicking = pickMacroPoint != nil
        pickMacroPoint = nil
        if wasPicking { editor.view.refreshChrome() }
        displayedControl = nil
        isPresented = false
        isHidden = true
    }

    private func categories(for control: ControlElement) -> [Category] {
        if let gesture = control as? GestureElementModel {
            return gesture.data.kind == .tapChain ? [.blocks, .playback] : [.position, .behavior, .gesture]
        }
        if control is JoystickModel { return [.position, .response, .movement] }
        if control is MouseAreaModel { return [.position, .activation, .response, .movement] }
        if control is ButtonModel || control is DraggableButtonModel { return [.position, .behavior] }
        return [.position]
    }

    private func chooseCategory(_ next: Category) {
        guard category != next else { return }
        endEditing(true)
        category = next
        scroll.setContentOffset(.zero, animated: false)
        refresh()
    }

    private func updateNavigation(_ categories: [Category]) {
        sidebar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for item in categories {
            let button = inspectorButton(item.rawValue) { [weak self] in self?.chooseCategory(item) }
            button.configuration?.contentInsets.top = 6
            button.configuration?.contentInsets.bottom = 6
            button.configuration?.titleAlignment = .leading
            button.contentHorizontalAlignment = .leading
            button.isSelected = item == category
            button.accessibilityTraits = item == category ? [.button, .selected] : .button
            sidebar.addArrangedSubview(button)
        }
        compactNavigation.setTitle(editorText(category.rawValue) + "  ▾", for: .normal)
        compactNavigation.menu = UIMenu(children: categories.map { item in
            UIAction(title: editorText(item.rawValue), state: item == category ? .on : .off) { [weak self] _ in
                self?.chooseCategory(item)
            }
        })
        setNeedsLayout()
    }

    func refresh() {
        if editor.view?.isEditingText == true || pickMacroPoint != nil { return }
        guard isPresented, let selected = editor.selectedEditingControl else { isHidden = true; return }
        isHidden = false
        bindLeftClick.isHidden = selected is JoystickModel
        let available = categories(for: selected)
        if displayedControl !== selected {
            displayedControl = selected
            category = available[0]
            expandedMacroStep = nil
            scroll.setContentOffset(.zero, animated: false)
        }
        title.text = available.contains(.blocks) ? editorText("Macro editor") : editorText("Control settings")
        updateNavigation(available)
        expandedStepHeader = nil
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        switch category {
        case .position:
            positionFields(selected)
        case .behavior:
            behaviorFields(selected)
        case .response:
            responseFields(selected)
        case .movement:
            if let joystick = selected as? JoystickModel { joystickFields(joystick) }
            if let mouse = selected as? MouseAreaModel { mouseMovementFields(mouse) }
        case .activation:
            if let mouse = selected as? MouseAreaModel { mouseActivationFields(mouse) }
        case .gesture:
            if let gesture = selected as? GestureElementModel { gestureFields(gesture) }
        case .playback:
            if let macro = selected as? GestureElementModel { macroPlaybackFields(macro) }
        case .blocks:
            if let macro = selected as? GestureElementModel { macroFields(macro) }
        }
    }

    private func bindSelectedToLeftClick() {
        guard let control = editor.selectedEditingControl, !(control is JoystickModel) else { return }
        endEditing(true)
        if editor.captureShortcut == "mouseActivation" { editor.captureShortcut = nil }
        control.setKey(name: KeyCodeNames.leftMouseButton)
        editor.view.refreshChrome()
        editor.view.refreshSelection()
    }

    private func positionFields(_ selected: ControlElement) {
        addLabel("Click a control, then press its binding key. Arrow keys nudge 1 physical pixel.")
        let transform = selected.editableTransform
        number("X ratio", value: transform.xCoord, limits: 0...1) { value in
            var transform = selected.editableTransform
            transform.xCoord = value
            selected.editableTransform = transform
        }
        number("Y ratio", value: transform.yCoord, limits: 0...1) { value in
            var transform = selected.editableTransform
            transform.yCoord = value
            selected.editableTransform = transform
        }
        number("Diameter", value: transform.size, limits: 0.01...1) { value in
            var transform = selected.editableTransform
            transform.size = value
            selected.editableTransform = transform
        }
    }

    private func behaviorFields(_ selected: ControlElement) {
        let options = selected.editableOptions
        if options.layerSwitcher {
            addLabel("Layer switcher: no game touch. Toggle switches context; Hold returns on release.")
            let targets = keymap.currentKeymap.layers
            if !targets.isEmpty {
                macroMenu(editorText("Target layer"), selected: macroLayerName(options.layerTargetID),
                          choices: targets.map(\.name)) { [weak self] index in
                    var updated = selected.editableOptions
                    updated.layerTargetID = targets[index].id
                    selected.editableOptions = updated
                    editor.view.chrome.refreshConflicts()
                    self?.refresh()
                }
            }
            let modes: [TriggerMode] = [.toggle, .hold]
            segment(["Toggle layer", "Hold layer"], selected: options.triggerMode == .hold ? 1 : 0) { index in
                var updated = selected.editableOptions
                updated.triggerMode = modes[index]
                selected.editableOptions = updated
            }
        }
        if selected is DraggableButtonModel {
            activationMode(for: selected)
        } else if !options.layerSwitcher && (selected is ButtonModel || selected is GestureElementModel) {
            let triggers: [TriggerMode] = selected is GestureElementModel ? [.tap, .hold, .toggle, .macro] : [.tap, .hold, .toggle]
            let names = triggers.map { $0.rawValue.capitalized }
            addLabel("Trigger mode")
            segment(names, selected: triggers.firstIndex(of: options.triggerMode) ?? 1) { index in
                var updated = selected.editableOptions
                updated.triggerMode = triggers[index]
                selected.editableOptions = updated
            }
        }
    }

    private func responseFields(_ selected: ControlElement) {
        let options = selected.editableOptions
        let graph = EditorResponseCurveView()
        graph.control = selected
        graph.heightAnchor.constraint(equalToConstant: 90).isActive = true
        stack.addArrangedSubview(graph)
        segment(["Linear", "Exponential"], selected: options.responseCurve == .linear ? 0 : 1) { index in
            var updated = selected.editableOptions
            updated.responseCurve = index == 0 ? .linear : .exponential
            selected.editableOptions = updated
            graph.setNeedsDisplay()
        }
        number("Exponent", value: options.responseExponent, limits: 1...6) {
            var updated = selected.editableOptions
            updated.responseExponent = $0
            selected.editableOptions = updated
            graph.setNeedsDisplay()
        }
        number("Deadzone", value: options.deadzone, limits: 0...0.95) {
            var updated = selected.editableOptions
            updated.deadzone = $0
            selected.editableOptions = updated
            graph.setNeedsDisplay()
        }
    }

    private func joystickFields(_ joystick: JoystickModel) {
        let options = joystick.editableOptions
        let isAnalog = JoystickModel.isAnalog(joystick.data)
        number(isAnalog ? "Walk radius" : "Normal radius", value: options.walkRadius, limits: 0...1) {
            var updated = joystick.editableOptions
            updated.walkRadius = $0
            joystick.editableOptions = updated
        }
        if isAnalog {
            number("Sprint at", value: options.sprintThreshold, limits: 0.01...1) {
                var updated = joystick.editableOptions
                updated.sprintThreshold = $0
                joystick.editableOptions = updated
            }
        } else {
            text("Radius modifier key", value: options.sprintKey) {
                var updated = joystick.editableOptions
                updated.sprintKey = $0
                joystick.editableOptions = updated
            }
            let legacyPercent = options.walkRadius > 0 ? 100 / options.walkRadius : 200
            number("Held radius (% of normal)", value: options.joystickModifierPercent ?? min(200, legacyPercent),
                   limits: 50...200, integer: true) {
                var updated = joystick.editableOptions
                updated.joystickModifierPercent = $0
                joystick.editableOptions = updated
            }
            addLabel("Hold the modifier to change tilt. Use 50% to reduce it or 200% to double it.")
            if options.joystickModifierPercent == nil {
                addLabel("The modifier uses full tilt until you set a percentage.")
            }
        }
    }

    private func mouseActivationFields(_ mouse: MouseAreaModel) {
        if let key = mouse.data.activationKey {
            let hint = mouse.editableOptions.triggerMode == .toggle
                ? "Press %@ to start or stop mouse-look." : "Hold %@ while moving the mouse to aim."
            addLabel(String(format: editorText(hint), key))
            activationMode(for: mouse)
        } else {
            addLabel("Mouse movement is always active in camera mode.")
        }
        action("Bind an activation key…") {
            editor.view.endEditing(true)
            editor.captureShortcut = "mouseActivation"
            editor.view.refreshChrome()
        }
        action("Use mouse without an activation key") { [weak self] in
            mouse.data.keyName = "Mouse"
            mouse.data.activationKey = nil
            mouse.button.setTitle(mouse.displayName, for: .normal)
            self?.refresh()
            editor.view.chrome.refreshConflicts()
            editor.scheduleTestRefresh()
        }
    }

    private func activationMode(for control: ControlElement) {
        addLabel("Activation mode")
        segment(["Hold", "Toggle"], selected: control.editableOptions.triggerMode == .toggle ? 1 : 0) { [weak self] index in
            var options = control.editableOptions
            options.triggerMode = index == 1 ? .toggle : .hold
            control.editableOptions = options
            self?.refresh()
        }
    }

    private func mouseMovementFields(_ mouse: MouseAreaModel) {
        let options = mouse.editableOptions
        for (name, value, keyPath) in [("Sensitivity X", options.sensitivityX, \InputOptions.sensitivityX),
                                        ("Sensitivity Y", options.sensitivityY, \InputOptions.sensitivityY)] {
            number(name, value: value, limits: 0.01...20) {
                var updated = mouse.editableOptions
                updated[keyPath: keyPath] = $0
                mouse.editableOptions = updated
            }
        }
        number("Acceleration", value: options.acceleration, limits: 0...4) {
            var updated = mouse.editableOptions
            updated.acceleration = $0
            mouse.editableOptions = updated
        }
        number("Recenter edge", value: options.recenterMargin, limits: 0.01...0.25) {
            var updated = mouse.editableOptions
            updated.recenterMargin = $0
            mouse.editableOptions = updated
        }
    }

    private func gestureFields(_ model: GestureElementModel) {
        addLabel("Coordinates use the usable screen area. Preview shows the gesture without touching the game.")
        number("Duration (ms)", value: CGFloat(model.data.durationMS), limits: 16...60000, integer: true) {
            model.data.durationMS = Int($0.rounded())
        }
        let easings: [GestureEasing] = [.linear, .easeInOut, .easeOut]
        segment(["Linear", "Smooth", "Ease out"], selected: easings.firstIndex(of: model.data.easing) ?? 1) {
            model.data.easing = easings[$0]
        }
        switch model.data.kind {
        case .swipe:
            pointFields("End", point: model.data.endPoint) { model.data.endPoint = $0 }
            let control = model.data.controlPoint ?? NormalizedPoint(x: model.data.transform.xCoord,
                                                                    y: model.data.transform.yCoord)
            pointFields("Arc", point: control) { model.data.controlPoint = $0 }
            action("Make swipe straight") { [weak self] in
                model.data.controlPoint = nil
                self?.refresh()
                editor.view.refreshSelection()
            }
        case .pinch:
            number("Start radius", value: model.data.pinchStartRadius, limits: 0...0.5) { model.data.pinchStartRadius = $0 }
            number("End radius", value: model.data.pinchEndRadius, limits: 0...0.5) { model.data.pinchEndRadius = $0 }
        case .tapChain:
            break
        }
    }

    private func macroPlaybackFields(_ model: GestureElementModel) {
        if keymap.activeLayerID == nil {
            segment(["Default layer only", "All layers"], selected: model.data.availableInAllLayers == true ? 1 : 0) { [weak self] index in
                model.data.availableInAllLayers = index == 1
                editor.view.chrome.refreshConflicts()
                self?.macroChanged(model, rebuild: false)
            }
        }
        let modes: [TriggerMode] = [.macro, .hold, .toggle]
        addLabel("Trigger mode")
        let selectedMode = model.data.resolvedOptions.triggerMode
        segment(["Run once", "Hold key", "Toggle"], selected: modes.firstIndex(of: selectedMode) ?? 0) { [weak self] index in
            var options = model.data.resolvedOptions
            options.triggerMode = modes[index]
            model.data.options = options
            if index == 0 { model.data.loops = false }
            self?.macroChanged(model, rebuild: true)
        }
        addLabel("Run once completes the sequence. Hold cancels on key release. Toggle stops when you press the key again.")
        number("Pause between repeats (ms)", value: CGFloat(model.data.repeatGapMS ?? 0),
               limits: 0...60000, integer: true) { value in
            model.data.repeatGapMS = Int(value)
        }
        addLabel("Repeat mode")
        segment(["Counted repeats", "Continuous"], selected: model.data.loops ? 1 : 0) { [weak self] index in
            model.data.loops = index == 1
            if model.data.loops {
                var options = model.data.resolvedOptions
                if options.triggerMode != .hold && options.triggerMode != .toggle { options.triggerMode = .hold }
                model.data.options = options
            }
            self?.macroChanged(model, rebuild: true)
        }
        if model.data.loops {
            addLabel("Continuous repeats stop on release (Hold) or another press (Toggle). Preview always uses a finite count.")
        } else {
            number("Repeat count", value: CGFloat(model.data.repeatCount), limits: 1...64, integer: true) {
                model.data.repeatCount = Int($0.rounded())
            }
        }
    }

    private func macroFields(_ model: GestureElementModel) {
        let steps = model.data.resolvedMacroSteps
        addLabel("Steps run from top to bottom. A condition checks the layer that was active when you pressed the binding.")
        let examples = UIButton(type: .system)
        examples.setTitle(editorText("Start from an example…"), for: .normal)
        styleInspectorButton(examples, prominent: true)
        examples.showsMenuAsPrimaryAction = true
        var examplesList: [UIMenuElement] = ["Tap burst", "Double tap", "Tap → wait → swipe", "Pinch out → wait → pinch in", "Toggle cursor"].map { name in
            UIAction(title: editorText(name)) { [weak self] _ in self?.loadMacroExample(name, model: model) }
        }
        let layers = keymap.currentKeymap.layers
        if keymap.activeLayerID == nil && !layers.isEmpty {
            examplesList.append(UIMenu(title: editorText("Open and close a menu"), children: layers.map { layer in
                UIAction(title: layer.name) { [weak self] _ in self?.loadMenuMacro(layer: layer, model: model) }
            }))
        }
        examples.menu = UIMenu(children: examplesList)
        stack.addArrangedSubview(examples)
        for (index, step) in steps.enumerated() {
            let header = UIButton(type: .system)
            let title = String(format: editorText("%d. %@"), Int32(index + 1), macroStepTitle(step.kind))
            header.setTitle(title, for: .normal)
            styleInspectorButton(header, prominent: expandedMacroStep == index)
            header.contentHorizontalAlignment = .fill
            if var configuration = header.configuration {
                configuration.subtitle = macroConditionTitle(step.condition)
                configuration.titleAlignment = .leading
                configuration.image = UIImage(systemName: expandedMacroStep == index ? "chevron.up" : "chevron.down")
                configuration.imagePlacement = .trailing
                configuration.imagePadding = 12
                header.configuration = configuration
            }
            header.addAction(UIAction { [weak self] _ in
                guard let self = self else { return }
                self.expandedMacroStep = self.expandedMacroStep == index ? nil : index
                self.editorRefresh()
            }, for: .touchUpInside)
            stack.addArrangedSubview(header)
            guard expandedMacroStep == index else { continue }
            expandedStepHeader = header
            let operations = UIStackView()
            operations.spacing = 6
            operations.distribution = .fillEqually
            let changes: [(String, Int)] = [("↑", -1), ("↓", 1), ("Copy", 0), ("Delete", 2)]
            for (title, operation) in changes {
                let button = UIButton(type: .system)
                button.setTitle(editorText(title), for: .normal)
                styleInspectorButton(button)
                switch operation {
                case -1: button.isEnabled = index > 0
                case 1: button.isEnabled = index + 1 < steps.count
                case 0: button.isEnabled = steps.count < 128
                default: button.isEnabled = steps.count > 1
                }
                button.accessibilityLabel = editorText(
                    operation == -1 ? "Move step up" : operation == 1 ? "Move step down" : title + " step")
                button.addAction(UIAction { [weak self] _ in
                    var sequence = model.data.resolvedMacroSteps
                    guard sequence.indices.contains(index) else { return }
                    switch operation {
                    case -1, 1:
                        let target = index + operation
                        guard sequence.indices.contains(target) else { return }
                        sequence.swapAt(index, target)
                        self?.expandedMacroStep = target
                    case 0:
                        guard sequence.count < 128 else { return }
                        sequence.insert(sequence[index], at: index + 1)
                        self?.expandedMacroStep = index + 1
                    default:
                        sequence.remove(at: index)
                        self?.expandedMacroStep = sequence.isEmpty ? nil : min(index, sequence.count - 1)
                    }
                    model.data.macroSteps = sequence
                    if sequence.isEmpty { model.data.tapSteps = [] }
                    self?.macroChanged(model, rebuild: true)
                }, for: .touchUpInside)
                operations.addArrangedSubview(button)
            }
            stack.addArrangedSubview(operations)
            macroMenu(editorText("Action"), selected: macroStepTitle(step.kind),
                      choices: MacroStepKind.allCases.map(macroStepTitle)) { [weak self] choice in
                self?.updateMacroStep(model, index: index) { value in
                    let kind = MacroStepKind.allCases[choice]
                    if kind == .autoClick && value.kind != .autoClick { value.durationMS = 1000 }
                    value.kind = kind
                    if value.kind.usesTouch { value.durationMS = max(16, value.durationMS) }
                    if value.kind == .swipe && value.endPoint == nil { value.endPoint = model.data.endPoint }
                    if value.kind == .cursor && value.cursorMode == nil { value.cursorMode = .unlocked }
                }
                self?.editorRefresh()
            }
            macroContextFields(step, model: model, index: index)
            number("Delay before this step (ms)", value: CGFloat(step.delayMS), limits: 0...60000, integer: true) { [weak self] value in
                self?.updateMacroStep(model, index: index) { $0.delayMS = Int(value.rounded()) }
            }
            if !step.kind.endsSequence {
                let title: String
                switch step.kind {
                case .wait: title = "Wait time (ms)"
                case .tap, .tapBurst: title = "Finger-down time (ms)"
                case .autoClick: title = "Auto-click duration (ms)"
                default: title = "Movement duration (ms)"
                }
                let limits: ClosedRange<CGFloat> = (step.kind.usesTouch ? 16 : 0)...60000
                number(title, value: CGFloat(step.durationMS), limits: limits, integer: true) { [weak self] value in
                    self?.updateMacroStep(model, index: index) { $0.durationMS = Int(value.rounded()) }
                }
            }
            if step.kind == .tapBurst {
                number("Clicks per burst", value: CGFloat(step.resolvedBurstCount), limits: 2...64, integer: true) { [weak self] value in
                    self?.updateMacroStep(model, index: index) { $0.burstCount = Int(value) }
                }
                number("Pause between clicks (ms)", value: CGFloat(step.resolvedBurstGapMS), limits: 20...60000, integer: true) { [weak self] value in
                    self?.updateMacroStep(model, index: index) { $0.burstGapMS = Int(value) }
                }
            }
            if step.kind == .autoClick {
                number("Click interval (ms)", value: CGFloat(step.resolvedAutoClickIntervalMS),
                       limits: 32...1000, integer: true) { [weak self] value in
                    self?.updateMacroStep(model, index: index) { $0.autoClickIntervalMS = Int(value) }
                }
            }
            if step.kind.usesTouch {
                action(step.kind == .pinch ? "Pick center on canvas" : "Pick start on canvas") { [weak self] in
                    self?.chooseMacroPoint(model: model, index: index, setEnd: false)
                }
                pointFields(step.kind == .pinch ? "Center" : "Start", point: step.point) { [weak self] value in
                    self?.updateMacroStep(model, index: index) { $0.point = value }
                }
            }
            if step.kind == .swipe {
                action("Pick end on canvas") { [weak self] in
                    self?.chooseMacroPoint(model: model, index: index, setEnd: true)
                }
                pointFields("End", point: step.endPoint ?? model.data.endPoint) { [weak self] value in
                    self?.updateMacroStep(model, index: index) { $0.endPoint = value }
                }
            }
            if step.kind == .pinch {
                number("Start radius", value: step.pinchStartRadius, limits: 0...0.5) { [weak self] value in
                    self?.updateMacroStep(model, index: index) { $0.pinchStartRadius = value }
                }
                number("End radius", value: step.pinchEndRadius, limits: 0...0.5) { [weak self] value in
                    self?.updateMacroStep(model, index: index) { $0.pinchEndRadius = value }
                }
            }
            if step.kind == .swipe || step.kind == .pinch {
                let easings: [GestureEasing] = [.linear, .easeInOut, .easeOut]
                segment(["Linear", "Smooth", "Ease out"], selected: easings.firstIndex(of: step.easing) ?? 1) { [weak self] choice in
                    self?.updateMacroStep(model, index: index) { $0.easing = easings[choice] }
                }
            }
        }
        let add = UIButton(type: .system)
        add.setTitle(editorText("+ Add a step"), for: .normal)
        styleInspectorButton(add, prominent: true)
        add.showsMenuAsPrimaryAction = true
        add.menu = UIMenu(children: MacroStepKind.allCases.map { kind in
            UIAction(title: macroStepTitle(kind)) { [weak self] _ in
                var sequence = model.data.resolvedMacroSteps
                guard sequence.count < 128 else { return }
                var step = MacroStep(kind: kind, point: NormalizedPoint(x: model.data.transform.xCoord,
                                                                       y: model.data.transform.yCoord))
                if kind == .wait { step.durationMS = 500 }
                if kind == .autoClick { step.durationMS = 1000 }
                if kind == .cursor { step.cursorMode = .unlocked }
                if kind.endsSequence { step.durationMS = 0 }
                if kind == .swipe { step.endPoint = model.data.endPoint; step.durationMS = 300 }
                sequence.append(step)
                model.data.macroSteps = sequence
                self?.expandedMacroStep = sequence.count - 1
                self?.macroChanged(model, rebuild: true)
                if let self = self, let header = self.expandedStepHeader {
                    self.scroll.layoutIfNeeded()
                    self.scroll.scrollRectToVisible(header.convert(header.bounds, to: self.scroll), animated: true)
                }
            }
        })
        stack.addArrangedSubview(add)
        addLabel("Maximum 128 steps and 64 finite repeats. Focus loss, layer changes, and keymapping-off cancel all active fingers.")
    }

    private func chooseMacroPoint(model: GestureElementModel, index: Int, setEnd: Bool) {
        isHidden = true
        pickMacroPoint = { [weak self, weak model] point in
            guard let self = self, let model = model else { return }
            let location = NormalizedPoint(x: min(1, max(0, point.x.relativeX)),
                                           y: min(1, max(0, point.y.relativeY)))
            self.updateMacroStep(model, index: index) { step in
                if setEnd { step.endPoint = location } else { step.point = location }
            }
            self.editorRefresh()
        }
        editor.view.refreshChrome()
    }

    private func loadMenuMacro(layer: InputLayer, model: GestureElementModel) {
        let open = MacroLayerCondition(layerID: nil)
        let close = MacroLayerCondition(layerID: layer.id)
        let origin = NormalizedPoint(x: model.data.transform.xCoord, y: model.data.transform.yCoord)
        model.data.availableInAllLayers = true
        model.data.loops = false
        model.data.repeatCount = 1
        var options = model.data.resolvedOptions
        options.triggerMode = .macro
        model.data.options = options
        model.data.macroSteps = [
            MacroStep(kind: .tap, point: origin, durationMS: 60, condition: open),
            MacroStep(kind: .layer, point: origin, delayMS: 80, durationMS: 0, condition: open, targetLayerID: layer.id),
            MacroStep(kind: .tap, point: NormalizedPoint(x: 0.95, y: 0.06), durationMS: 60, condition: close),
            MacroStep(kind: .layer, point: origin, delayMS: 80, durationMS: 0, condition: close)
        ]
        expandedMacroStep = 0
        editor.view.chrome.refreshConflicts()
        macroChanged(model, rebuild: true)
    }

    private func macroStepTitle(_ kind: MacroStepKind) -> String {
        switch kind {
        case .tap: return editorText("Tap / Hold")
        case .tapBurst: return editorText("Tap burst")
        case .autoClick: return editorText("Auto-click")
        case .layer: return editorText("Switch layer")
        case .cursor: return editorText("Set cursor")
        case .stop: return editorText("Stop sequence")
        default: return editorText(kind.rawValue.capitalized)
        }
    }

    private func macroConditionTitle(_ condition: MacroLayerCondition?) -> String {
        guard let condition = condition else { return editorText("Always") }
        let name = macroLayerName(condition.layerID)
        return String(format: editorText(condition.inverted ? "Unless layer is %@" : "If layer is %@"), name)
    }

    private func macroLayerName(_ id: String?) -> String {
        guard let id = id else { return editorText("Default") }
        return keymap.currentKeymap.layers.first { $0.id == id }?.name ?? editorText("Missing layer")
    }

    private func macroMenu(_ label: String, selected: String, choices: [String], onSelect: @escaping (Int) -> Void) {
        let control = UIButton(type: .system)
        control.setTitle(String(format: editorText("%@: %@"), label, selected), for: .normal)
        styleInspectorButton(control)
        control.showsMenuAsPrimaryAction = true
        control.menu = UIMenu(children: choices.enumerated().map { index, title in
            UIAction(title: title, state: title == selected ? .on : .off) { _ in onSelect(index) }
        })
        stack.addArrangedSubview(control)
    }

    private func macroContextFields(_ step: MacroStep, model: GestureElementModel, index: Int) {
        let layers = keymap.currentKeymap.layers
        let ids: [String?] = [nil] + layers.map { Optional($0.id) }
        let names = [editorText("Default")] + layers.map(\.name)
        macroMenu(editorText("Run when"), selected: macroConditionTitle(step.condition),
                  choices: [editorText("Always")] + names.map { String(format: editorText("If layer is %@"), $0) } +
                    names.map { String(format: editorText("Unless layer is %@"), $0) }) { [weak self] choice in
            self?.updateMacroStep(model, index: index) { value in
                let offset = choice - 1
                value.condition = choice == 0 ? nil :
                    MacroLayerCondition(layerID: ids[offset % ids.count], inverted: offset >= ids.count)
            }
            self?.editorRefresh()
        }
        if step.kind == .layer {
            macroMenu(editorText("Target layer"), selected: macroLayerName(step.targetLayerID), choices: names) { [weak self] choice in
                self?.updateMacroStep(model, index: index) { $0.targetLayerID = ids[choice] }
                self?.editorRefresh()
            }
        }
        if step.kind == .cursor {
            let choices = ["Unlocked", "Locked", "Toggle"].map(editorText)
            let selected = step.toggleCursor == true ? 2 : (step.cursorMode == .locked ? 1 : 0)
            macroMenu(editorText("Cursor"), selected: choices[selected], choices: choices) { [weak self] choice in
                self?.updateMacroStep(model, index: index) {
                    $0.cursorMode = choice == 1 ? .locked : .unlocked
                    $0.toggleCursor = choice == 2 ? true : nil
                }
                self?.editorRefresh()
            }
        }
        if step.kind.endsSequence {
            addLabel("This block ends the sequence, including any repeats.")
        }
    }

    private func updateMacroStep(_ model: GestureElementModel, index: Int, change: (inout MacroStep) -> Void) {
        var sequence = model.data.resolvedMacroSteps
        guard sequence.indices.contains(index) else { return }
        change(&sequence[index])
        model.data.macroSteps = sequence
        macroChanged(model, rebuild: false)
    }

    private func macroChanged(_ model: GestureElementModel, rebuild: Bool) {
        model.updateTitle()
        editor.scheduleTestRefresh()
        editor.view.canvas.setNeedsDisplay()
        editor.view.setNeedsLayout()
        if rebuild { editorRefresh() }
    }

    private func editorRefresh() {
        editor.view.endEditing(true)
        refresh()
    }

    private func loadMacroExample(_ name: String, model: GestureElementModel) {
        let center = NormalizedPoint(x: model.data.transform.xCoord, y: model.data.transform.yCoord)
        let end = NormalizedPoint(x: min(1, center.x + 0.18), y: center.y)
        switch name {
        case "Tap burst":
            var options = model.data.resolvedOptions
            options.triggerMode = .macro
            model.data.options = options
            model.data.loops = false
            model.data.repeatCount = 1
            model.data.macroSteps = [MacroStep(kind: .tapBurst, point: center, durationMS: 40)]
        case "Toggle cursor":
            var options = model.data.resolvedOptions
            options.triggerMode = .macro
            model.data.options = options
            model.data.loops = false
            model.data.repeatCount = 1
            model.data.macroSteps = [MacroStep(kind: .cursor, point: center, durationMS: 0, toggleCursor: true)]
        case "Double tap":
            model.data.macroSteps = [MacroStep(kind: .tap, point: center, durationMS: 60),
                                     MacroStep(kind: .tap, point: center, delayMS: 100, durationMS: 60)]
        case "Tap → wait → swipe":
            model.data.macroSteps = [MacroStep(kind: .tap, point: center, durationMS: 80),
                                     MacroStep(kind: .wait, point: center, durationMS: 350),
                                     MacroStep(kind: .swipe, point: center, endPoint: end, durationMS: 300)]
        default:
            model.data.macroSteps = [MacroStep(kind: .pinch, point: center, durationMS: 350,
                                              pinchStartRadius: 0.04, pinchEndRadius: 0.13),
                                     MacroStep(kind: .wait, point: center, durationMS: 300),
                                     MacroStep(kind: .pinch, point: center, durationMS: 350,
                                              pinchStartRadius: 0.13, pinchEndRadius: 0.04)]
        }
        expandedMacroStep = 0
        macroChanged(model, rebuild: true)
    }

    private func pointFields(_ name: String, point: NormalizedPoint, changed: @escaping (NormalizedPoint) -> Void) {
        var current = point
        number(name + " X", value: point.x, limits: 0...1) { current.x = $0; changed(current) }
        number(name + " Y", value: point.y, limits: 0...1) { current.y = $0; changed(current) }
    }
    private func addLabel(_ text: String) {
        let label = UILabel()
        label.text = editorText(text)
        label.font = .systemFont(ofSize: 13)
        label.textColor = EditorStyle.mutedText
        label.numberOfLines = 0
        stack.addArrangedSubview(label)
    }
    private func number(_ title: String, value: CGFloat, limits: ClosedRange<CGFloat>, integer: Bool = false,
                        changed: @escaping (CGFloat) -> Void) {
        addLabel(title)
        let row = UIStackView()
        row.spacing = 12
        row.alignment = .center
        let slider = UISlider()
        slider.minimumTrackTintColor = EditorStyle.accent
        slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.10)
        slider.thumbTintColor = .white
        slider.minimumValue = Float(limits.lowerBound)
        slider.maximumValue = Float(limits.upperBound)
        slider.value = Float(value)
        let field = UITextField()
        field.text = integer ? String(Int(value)) : String(format: "%.3f", Double(value))
        field.borderStyle = .roundedRect
        field.backgroundColor = UIColor.white.withAlphaComponent(0.065)
        field.textColor = EditorStyle.text
        field.tintColor = EditorStyle.accent
        field.keyboardType = .decimalPad
        field.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        field.widthAnchor.constraint(equalToConstant: 86).isActive = true
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
        field.accessibilityLabel = editorText(title)
        slider.addAction(UIAction { [weak slider, weak field] _ in
            guard let slider = slider, let field = field else { return }
            let next = integer ? CGFloat(slider.value.rounded()) : CGFloat(slider.value)
            field.text = integer ? String(Int(next)) : String(format: "%.3f", Double(next))
            changed(next)
            editor.view.setNeedsLayout()
            editor.view.canvas.setNeedsDisplay()
            editor.scheduleTestRefresh()
        }, for: .valueChanged)
        field.addAction(UIAction { [weak slider, weak field] _ in
            guard let slider = slider, let field = field,
                  let text = field.text,
                  let number = Double(text.replacingOccurrences(of: ",", with: ".")), number.isFinite else { return }
            let next = min(limits.upperBound, max(limits.lowerBound, CGFloat(number)))
            slider.value = Float(next)
            changed(integer ? next.rounded() : next)
            editor.view.setNeedsLayout()
            editor.view.canvas.setNeedsDisplay()
            editor.scheduleTestRefresh()
        }, for: .editingChanged)
        row.addArrangedSubview(slider)
        row.addArrangedSubview(field)
        if let label = stack.arrangedSubviews.last { stack.setCustomSpacing(6, after: label) }
        stack.addArrangedSubview(row)
    }
    private func text(_ title: String, value: String, changed: @escaping (String) -> Void) {
        addLabel(title)
        let field = UITextField()
        field.text = value
        field.borderStyle = .roundedRect
        field.backgroundColor = UIColor.white.withAlphaComponent(0.065)
        field.textColor = EditorStyle.text
        field.tintColor = EditorStyle.accent
        field.font = .systemFont(ofSize: 14)
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
        field.accessibilityLabel = editorText(title)
        field.addAction(UIAction { [weak field] _ in changed(field?.text ?? value) }, for: .editingChanged)
        if let label = stack.arrangedSubviews.last { stack.setCustomSpacing(6, after: label) }
        stack.addArrangedSubview(field)
    }
    private func segment(_ names: [String], selected: Int, changed: @escaping (Int) -> Void) {
        let control = UISegmentedControl(items: names.map(editorText))
        control.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        control.selectedSegmentIndex = selected
        control.selectedSegmentTintColor = EditorStyle.accent.withAlphaComponent(0.25)
        control.backgroundColor = UIColor.white.withAlphaComponent(0.04)
        control.setTitleTextAttributes([.foregroundColor: EditorStyle.mutedText,
                                       .font: UIFont.systemFont(ofSize: 13, weight: .medium)], for: .normal)
        control.setTitleTextAttributes([.foregroundColor: EditorStyle.text], for: .selected)
        control.addAction(UIAction { [weak control] _ in
            guard let control = control, control.selectedSegmentIndex >= 0 else { return }
            changed(control.selectedSegmentIndex)
            editor.view.setNeedsLayout()
            editor.view.canvas.setNeedsDisplay()
            editor.scheduleTestRefresh()
        }, for: .valueChanged)
        stack.addArrangedSubview(control)
    }
    private func styleInspectorButton(_ button: UIButton, prominent: Bool = false) {
        EditorStyle.styleButton(button, prominent: prominent)
        button.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        button.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = .systemFont(ofSize: 13, weight: .medium)
            return attributes
        }
    }

    private func inspectorButton(_ title: String, handler: @escaping () -> Void) -> UIButton {
        let control = UIButton(type: .system)
        control.setTitle(editorText(title), for: .normal)
        styleInspectorButton(control)
        control.addAction(UIAction { _ in handler() }, for: .touchUpInside)
        return control
    }

    private func action(_ title: String, handler: @escaping () -> Void) {
        stack.addArrangedSubview(inspectorButton(title, handler: handler))
    }
    @objc private func movePanel(_ sender: UIPanGestureRecognizer) {
        guard let host = superview else { return }
        let safe = host.bounds.inset(by: host.safeAreaInsets)
        let delta = sender.translation(in: host)
        let proposed = CGPoint(x: center.x + delta.x, y: center.y + delta.y)
        let clamped = CGPoint(x: min(max(safe.minX + bounds.width / 2, proposed.x), safe.maxX - bounds.width / 2),
                              y: min(max(safe.minY + bounds.height / 2, proposed.y), safe.maxY - bounds.height / 2))
        center = clamped
        floatingOffset = CGPoint(x: clamped.x - safe.midX, y: clamped.y - safe.midY)
        sender.setTranslation(.zero, in: host)
    }
}

final class EditorResponseCurveView: UIView {
    weak var control: ControlElement?
    override func draw(_ rect: CGRect) {
        guard let options = control?.editableOptions else { return }
        let plot = bounds.insetBy(dx: 18, dy: 16)
        UIColor.black.withAlphaComponent(0.3).setFill()
        UIBezierPath(roundedRect: bounds, cornerRadius: 6).fill()
        let axes = UIBezierPath()
        axes.move(to: CGPoint(x: plot.minX, y: plot.minY))
        axes.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
        axes.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        UIColor.white.withAlphaComponent(0.4).setStroke()
        axes.lineWidth = 1
        axes.stroke()
        let curve = UIBezierPath()
        for index in 0...100 {
            let x = CGFloat(index) / 100
            let adjusted = max(0, (x - options.deadzone) / max(0.01, 1 - options.deadzone))
            let y = options.responseCurve == .linear ? adjusted : CGFloat(pow(Double(adjusted), Double(options.responseExponent)))
            let point = CGPoint(x: plot.minX + x * plot.width, y: plot.maxY - y * plot.height)
            if index == 0 { curve.move(to: point) } else { curve.addLine(to: point) }
        }
        EditorStyle.accent.setStroke()
        curve.lineWidth = 2
        curve.stroke()
        ("Input → output" as NSString).draw(at: CGPoint(x: plot.minX, y: bounds.maxY - 14),
            withAttributes: [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.lightGray])
    }
}


