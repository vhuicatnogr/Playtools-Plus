import Foundation
import UIKit
import QuartzCore

final class EditorInspector: UIVisualEffectView {
    var floatingOffset = CGPoint.zero
    var isPresented = false
    func close() {
        editor.view.endEditing(true)
        isPresented = false
        isHidden = true
    }
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let sheen = CAGradientLayer()
    private var expandedMacroStep: Int? = 0
    init() {
        super.init(effect: UIBlurEffect(style: .systemThinMaterialDark))
        EditorGlassStyle.configurePanel(self, radius: 24)
        sheen.colors = [UIColor.white.withAlphaComponent(0.10).cgColor,
                        EditorGlassStyle.secondary.withAlphaComponent(0.025).cgColor, UIColor.clear.cgColor]
        sheen.locations = [0, 0.5, 1]
        sheen.startPoint = CGPoint(x: 0, y: 0)
        sheen.endPoint = CGPoint(x: 1, y: 0.9)
        contentView.layer.insertSublayer(sheen, at: 0)
        scroll.indicatorStyle = .white
        scroll.keyboardDismissMode = .interactive
        contentView.addSubview(scroll)
        scroll.addSubview(stack)
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -12),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -24)])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = contentView.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheen.frame = contentView.bounds
        CATransaction.commit()
    }
    func refresh() {
        if editor.view?.isEditingText == true { return }
        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        guard isPresented, let selected = editor.selectedEditingControl else { isHidden = true; return }
        isHidden = false
        let title = UILabel()
        title.text = "CONTROL INSPECTOR  ·  Drag to move"
        title.font = .systemFont(ofSize: 12, weight: .bold)
        title.textColor = EditorGlassStyle.text
        title.isUserInteractionEnabled = true
        title.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(movePanel(_:))))
        stack.addArrangedSubview(title)
        action("Done") { [weak self] in self?.close() }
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
        let options = selected.editableOptions
        let isMacroSequence = (selected as? GestureElementModel)?.data.kind == .tapChain
        if options.layerSwitcher {
            addLabel("Layer switcher: no game touch. Toggle switches context; Hold returns on release.")
            let targets = keymap.currentKeymap.layers
            if !targets.isEmpty {
                segment(targets.map { $0.name }, selected: targets.firstIndex { $0.id == options.layerTargetID } ?? 0) { index in
                    var updated = selected.editableOptions
                    updated.layerTargetID = targets[index].id
                    selected.editableOptions = updated
                }
            }
            let modes: [TriggerMode] = [.toggle, .hold]
            segment(["Toggle layer", "Hold layer"], selected: options.triggerMode == .hold ? 1 : 0) { index in
                var updated = selected.editableOptions
                updated.triggerMode = modes[index]
                selected.editableOptions = updated
            }
        }
        if !options.layerSwitcher && !isMacroSequence && (selected is ButtonModel || selected is GestureElementModel) {
            let triggers: [TriggerMode] = selected is GestureElementModel ? [.tap, .hold, .toggle, .macro] : [.tap, .hold, .toggle]
            let names = triggers.map { $0.rawValue.capitalized }
            segment(names, selected: triggers.firstIndex(of: options.triggerMode) ?? 1) { index in
                var updated = selected.editableOptions
                updated.triggerMode = triggers[index]
                selected.editableOptions = updated
            }
        }
        if selected is ButtonModel && !options.layerSwitcher {
            addLabel("Tap location")
            segment(["Center", "Jitter"], selected: options.tapJitter ? 1 : 0) { index in
                var updated = selected.editableOptions
                updated.tapJitter = index == 1
                selected.editableOptions = updated
            }
        }
        if selected is JoystickModel || selected is MouseAreaModel {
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
        if selected is JoystickModel {
            number("Walk radius", value: options.walkRadius, limits: 0...1) {
                var updated = selected.editableOptions
                updated.walkRadius = $0
                selected.editableOptions = updated
            }
            number("Sprint at", value: options.sprintThreshold, limits: 0.01...1) {
                var updated = selected.editableOptions
                updated.sprintThreshold = $0
                selected.editableOptions = updated
            }
            text("Sprint key", value: options.sprintKey) {
                var updated = selected.editableOptions
                updated.sprintKey = $0
                selected.editableOptions = updated
            }
        }
        if let mouse = selected as? MouseAreaModel {
            section("Activation", detail: mouse.data.activationKey.map { "Hold \($0) while moving the mouse to aim." } ?? "Mouse movement is always active in camera mode.")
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
                editor.scheduleTestRefresh()
            }
            for (name, value, keyPath) in [("Sensitivity X", options.sensitivityX, \InputOptions.sensitivityX),
                                            ("Sensitivity Y", options.sensitivityY, \InputOptions.sensitivityY)] {
                number(name, value: value, limits: 0.01...20) {
                    var updated = selected.editableOptions
                    updated[keyPath: keyPath] = $0
                    selected.editableOptions = updated
                }
            }
            number("Acceleration", value: options.acceleration, limits: 0...4) {
                var updated = selected.editableOptions
                updated.acceleration = $0
                selected.editableOptions = updated
            }
            number("Recenter edge", value: options.recenterMargin, limits: 0.01...0.25) {
                var updated = selected.editableOptions
                updated.recenterMargin = $0
                selected.editableOptions = updated
            }
        }
        if let gesture = selected as? GestureElementModel { gestureFields(gesture) }
        action("Preview selected") { editor.view.previewSelected() }
        action("Delete control") { editor.removeControl() }
    }
    private func gestureFields(_ model: GestureElementModel) {
        if model.data.kind == .tapChain {
            macroFields(model)
            return
        }
        section("Gesture", detail: "Coordinates use the usable screen area. Preview shows the gesture without touching the game.")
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

    private func macroFields(_ model: GestureElementModel) {
        let steps = model.data.resolvedMacroSteps
        let cycleMS = steps.reduce(0) { $0 + $1.delayMS + $1.durationMS }
        section("Macro sequence", detail: "One key runs these steps from top to bottom. A delay happens before its step; finger-down time creates a tap or a hold.")
        addLabel("\(steps.count) steps · \(String(format: "%.2f", Double(cycleMS) / 1000)) seconds per cycle")
        let modes: [TriggerMode] = [.macro, .hold, .toggle]
        let selectedMode = model.data.resolvedOptions.triggerMode
        segment(["Run once", "Hold key", "Toggle"], selected: modes.firstIndex(of: selectedMode) ?? 0) { [weak self] index in
            var options = model.data.resolvedOptions
            options.triggerMode = modes[index]
            model.data.options = options
            if index == 0 { model.data.loops = false }
            self?.macroChanged(model, rebuild: true)
        }
        addLabel("Run once completes the sequence. Hold cancels on key release. Toggle stops when you press the key again.")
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
        let examples = UIButton(type: .system)
        examples.setTitle("Start from an example…", for: .normal)
        EditorGlassStyle.styleButton(examples, prominent: true)
        examples.showsMenuAsPrimaryAction = true
        examples.menu = UIMenu(children: ["Double tap", "Tap → wait → swipe", "Pinch out → wait → pinch in"].map { name in
            UIAction(title: name) { [weak self] _ in self?.loadMacroExample(name, model: model) }
        })
        stack.addArrangedSubview(examples)
        for (index, step) in steps.enumerated() {
            let title = step.kind == .tap ? "Tap / Hold" : step.kind.rawValue.capitalized
            let header = UIButton(type: .system)
            header.setTitle("\(index + 1). \(title)  ·  \(step.delayMS) ms delay  ·  \(step.durationMS) ms", for: .normal)
            header.contentHorizontalAlignment = .leading
            EditorGlassStyle.styleButton(header, prominent: expandedMacroStep == index)
            header.addAction(UIAction { [weak self] _ in
                guard let self = self else { return }
                self.expandedMacroStep = self.expandedMacroStep == index ? nil : index
                self.editorRefresh()
            }, for: .touchUpInside)
            stack.addArrangedSubview(header)
            guard expandedMacroStep == index else { continue }
            let kinds = MacroStepKind.allCases
            segment(["Tap / Hold", "Wait", "Swipe", "Pinch"], selected: kinds.firstIndex(of: step.kind) ?? 0) { [weak self] kindIndex in
                self?.updateMacroStep(model, index: index) { value in
                    value.kind = kinds[kindIndex]
                    if value.kind != .wait { value.durationMS = max(16, value.durationMS) }
                    if value.kind == .swipe && value.endPoint == nil { value.endPoint = model.data.endPoint }
                }
                self?.editorRefresh()
            }
            number("Delay before this step (ms)", value: CGFloat(step.delayMS), limits: 0...60000, integer: true) { [weak self] value in
                self?.updateMacroStep(model, index: index) { $0.delayMS = Int(value.rounded()) }
            }
            let durationTitle = step.kind == .wait ? "Wait time (ms)" : step.kind == .tap ? "Finger-down time (ms)" : "Movement duration (ms)"
            let durationLimits: ClosedRange<CGFloat> = (step.kind == .wait ? 0 : 16)...60000
            number(durationTitle, value: CGFloat(step.durationMS), limits: durationLimits, integer: true) { [weak self] value in
                self?.updateMacroStep(model, index: index) { $0.durationMS = Int(value.rounded()) }
            }
            if step.kind != .wait {
                pointFields(step.kind == .pinch ? "Center" : "Start", point: step.point) { [weak self] value in
                    self?.updateMacroStep(model, index: index) { $0.point = value }
                }
            }
            if step.kind == .swipe {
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
            let operations = UIStackView()
            operations.spacing = 6
            operations.distribution = .fillEqually
            let changes: [(String, Int)] = [("↑", -1), ("↓", 1), ("Copy", 0), ("Delete", 2)]
            for (title, operation) in changes {
                let button = UIButton(type: .system)
                button.setTitle(title, for: .normal)
                EditorGlassStyle.styleButton(button)
                switch operation {
                case -1: button.isEnabled = index > 0
                case 1: button.isEnabled = index + 1 < steps.count
                case 0: button.isEnabled = steps.count < 128
                default: button.isEnabled = steps.count > 1
                }
                button.accessibilityLabel = operation == -1 ? "Move step up" : operation == 1 ? "Move step down" : title + " step"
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
        }
        let add = UIButton(type: .system)
        add.setTitle("+ Add a step", for: .normal)
        EditorGlassStyle.styleButton(add, prominent: true)
        add.showsMenuAsPrimaryAction = true
        add.menu = UIMenu(children: MacroStepKind.allCases.map { kind in
            UIAction(title: kind == .tap ? "Tap / Hold" : kind.rawValue.capitalized) { [weak self] _ in
                var sequence = model.data.resolvedMacroSteps
                guard sequence.count < 128 else { return }
                var step = MacroStep(kind: kind, point: NormalizedPoint(x: model.data.transform.xCoord,
                                                                       y: model.data.transform.yCoord))
                if kind == .wait { step.durationMS = 500 }
                if kind == .swipe { step.endPoint = model.data.endPoint; step.durationMS = 300 }
                sequence.append(step)
                model.data.macroSteps = sequence
                self?.expandedMacroStep = sequence.count - 1
                self?.macroChanged(model, rebuild: true)
            }
        })
        stack.addArrangedSubview(add)
        addLabel("Maximum 128 steps and 64 finite repeats. Focus loss, layer changes, and keymapping-off cancel all active fingers.")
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

    private func section(_ title: String, detail: String) {
        let label = UILabel()
        label.attributedText = NSAttributedString(string: title.uppercased(), attributes: [
            .font: UIFont.systemFont(ofSize: 11, weight: .bold),
            .foregroundColor: EditorGlassStyle.accent, .kern: 1.2
        ])
        stack.addArrangedSubview(label)
        addLabel(detail)
    }

    private func pointFields(_ name: String, point: NormalizedPoint, changed: @escaping (NormalizedPoint) -> Void) {
        var current = point
        number(name + " X", value: point.x, limits: 0...1) { current.x = $0; changed(current) }
        number(name + " Y", value: point.y, limits: 0...1) { current.y = $0; changed(current) }
    }
    private func addLabel(_ text: String) {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = EditorGlassStyle.mutedText
        label.numberOfLines = 0
        stack.addArrangedSubview(label)
    }
    private func number(_ title: String, value: CGFloat, limits: ClosedRange<CGFloat>, integer: Bool = false,
                        changed: @escaping (CGFloat) -> Void) {
        addLabel(title)
        let row = UIStackView()
        row.spacing = 8
        row.alignment = .center
        let slider = UISlider()
        slider.minimumTrackTintColor = EditorGlassStyle.accent
        slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.10)
        slider.thumbTintColor = .white
        slider.minimumValue = Float(limits.lowerBound)
        slider.maximumValue = Float(limits.upperBound)
        slider.value = Float(value)
        let field = UITextField()
        field.text = integer ? String(Int(value)) : String(format: "%.3f", Double(value))
        field.borderStyle = .roundedRect
        field.backgroundColor = UIColor.white.withAlphaComponent(0.065)
        field.textColor = EditorGlassStyle.text
        field.tintColor = EditorGlassStyle.accent
        field.keyboardType = .decimalPad
        field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        field.widthAnchor.constraint(equalToConstant: 72).isActive = true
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
        stack.addArrangedSubview(row)
    }
    private func text(_ title: String, value: String, changed: @escaping (String) -> Void) {
        addLabel(title)
        let field = UITextField()
        field.text = value
        field.borderStyle = .roundedRect
        field.backgroundColor = UIColor.white.withAlphaComponent(0.065)
        field.textColor = EditorGlassStyle.text
        field.tintColor = EditorGlassStyle.accent
        field.addAction(UIAction { [weak field] _ in changed(field?.text ?? value) }, for: .editingChanged)
        stack.addArrangedSubview(field)
    }
    private func segment(_ names: [String], selected: Int, changed: @escaping (Int) -> Void) {
        let control = UISegmentedControl(items: names)
        control.selectedSegmentIndex = selected
        control.selectedSegmentTintColor = EditorGlassStyle.accent.withAlphaComponent(0.25)
        control.backgroundColor = UIColor.white.withAlphaComponent(0.04)
        control.setTitleTextAttributes([.foregroundColor: EditorGlassStyle.mutedText,
                                       .font: UIFont.systemFont(ofSize: 10, weight: .semibold)], for: .normal)
        control.setTitleTextAttributes([.foregroundColor: EditorGlassStyle.text], for: .selected)
        control.addAction(UIAction { [weak control] _ in
            guard let control = control, control.selectedSegmentIndex >= 0 else { return }
            changed(control.selectedSegmentIndex)
            editor.view.setNeedsLayout()
            editor.view.canvas.setNeedsDisplay()
            editor.scheduleTestRefresh()
        }, for: .valueChanged)
        stack.addArrangedSubview(control)
    }
    private func action(_ title: String, handler: @escaping () -> Void) {
        let control = UIButton(type: .system)
        control.setTitle(title, for: .normal)
        EditorGlassStyle.styleButton(control)
        control.addAction(UIAction { _ in handler() }, for: .touchUpInside)
        stack.addArrangedSubview(control)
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
        UIColor.systemTeal.setStroke()
        curve.lineWidth = 2
        curve.stroke()
        ("Input → output" as NSString).draw(at: CGPoint(x: plot.minX, y: bounds.maxY - 14),
            withAttributes: [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.lightGray])
    }
}


