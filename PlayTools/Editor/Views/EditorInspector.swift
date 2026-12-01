import Foundation
import UIKit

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
    init() {
        super.init(effect: UIBlurEffect(style: .systemThinMaterialDark))
        layer.cornerRadius = 12
        clipsToBounds = true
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
    override func layoutSubviews() { super.layoutSubviews(); scroll.frame = contentView.bounds }
    func refresh() {
        if editor.view?.isEditingText == true { return }
        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        guard isPresented, let selected = editor.selectedEditingControl else { isHidden = true; return }
        isHidden = false
        let title = UILabel()
        title.text = "Inspector · drag to move"
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = .white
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
        if !options.layerSwitcher && (selected is ButtonModel || selected is GestureElementModel) {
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
        if selected is MouseAreaModel {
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
        number("Duration ms", value: CGFloat(model.data.durationMS), limits: 16...60000, integer: true) {
            model.data.durationMS = Int($0.rounded())
        }
        let easings: [GestureEasing] = [.linear, .easeInOut, .easeOut]
        segment(["Linear", "Ease in/out", "Ease out"], selected: easings.firstIndex(of: model.data.easing) ?? 1) {
            model.data.easing = easings[$0]
        }
        switch model.data.kind {
        case .swipe:
            pointFields("End", point: model.data.endPoint) { model.data.endPoint = $0 }
            let control = model.data.controlPoint ?? NormalizedPoint(x: model.data.transform.xCoord, y: model.data.transform.yCoord)
            pointFields("Arc", point: control) { model.data.controlPoint = $0 }
            action("Straight swipe") { [weak self] in
                model.data.controlPoint = nil
                self?.refresh()
                editor.view.refreshSelection()
            }
        case .pinch:
            number("Start radius", value: model.data.pinchStartRadius, limits: 0...0.5) { model.data.pinchStartRadius = $0 }
            number("End radius", value: model.data.pinchEndRadius, limits: 0...0.5) { model.data.pinchEndRadius = $0 }
        case .tapChain:
            addLabel("Tap order: each delay is before that tap. Coordinates are normalized.")
            for (index, step) in model.data.tapSteps.enumerated() {
                pointFields("Tap \(index + 1)", point: step.point) { point in
                    guard model.data.tapSteps.indices.contains(index) else { return }
                    model.data.tapSteps[index].point = point
                }
                number("Delay \(index + 1) ms", value: CGFloat(step.delayMS), limits: 0...60000, integer: true) {
                    guard model.data.tapSteps.indices.contains(index) else { return }
                    model.data.tapSteps[index].delayMS = Int($0.rounded())
                }
            }
            action("+ Tap at control") { [weak self] in
                guard model.data.tapSteps.count < 128 else { return }
                model.data.tapSteps.append(TapStep(point: NormalizedPoint(x: model.data.transform.xCoord,
                                                                         y: model.data.transform.yCoord), delayMS: 100))
                self?.refresh()
                editor.view.canvas.setNeedsDisplay()
            editor.scheduleTestRefresh()
            }
            action("Remove last tap") { [weak self] in
                if !model.data.tapSteps.isEmpty { model.data.tapSteps.removeLast() }
                self?.refresh()
                editor.view.canvas.setNeedsDisplay()
            editor.scheduleTestRefresh()
            }
        }
    }
    private func pointFields(_ name: String, point: NormalizedPoint, changed: @escaping (NormalizedPoint) -> Void) {
        var current = point
        number(name + " X", value: point.x, limits: 0...1) { current.x = $0; changed(current) }
        number(name + " Y", value: point.y, limits: 0...1) { current.y = $0; changed(current) }
    }
    private func addLabel(_ text: String) {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 11)
        label.textColor = .lightGray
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
        slider.minimumValue = Float(limits.lowerBound)
        slider.maximumValue = Float(limits.upperBound)
        slider.value = Float(value)
        let field = UITextField()
        field.text = integer ? String(Int(value)) : String(format: "%.3f", Double(value))
        field.borderStyle = .roundedRect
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
        field.addAction(UIAction { [weak field] _ in changed(field?.text ?? value) }, for: .editingChanged)
        stack.addArrangedSubview(field)
    }
    private func segment(_ names: [String], selected: Int, changed: @escaping (Int) -> Void) {
        let control = UISegmentedControl(items: names)
        control.selectedSegmentIndex = selected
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
        control.addAction(UIAction { _ in handler() }, for: .touchUpInside)
        stack.addArrangedSubview(control)
    }
    @objc private func movePanel(_ sender: UIPanGestureRecognizer) {
        let delta = sender.translation(in: superview)
        floatingOffset.x += delta.x
        floatingOffset.y += delta.y
        center = CGPoint(x: center.x + delta.x, y: center.y + delta.y)
        sender.setTranslation(.zero, in: superview)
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


