import UIKit
import GameController
import UniformTypeIdentifiers

class EditorViewController: UIViewController {
    override func loadView() { view = EditorView() }

    override var keyCommands: [UIKeyCommand]? {
        let undo = UIKeyCommand(input: "z", modifierFlags: .command, action: #selector(undoDrag))
        undo.discoverabilityTitle = editorText("Undo move")
        undo.wantsPriorityOverSystemBehavior = true
        let redo = UIKeyCommand(input: "z", modifierFlags: [.command, .shift], action: #selector(redoDrag))
        redo.discoverabilityTitle = editorText("Redo move")
        redo.wantsPriorityOverSystemBehavior = true
        return [undo, redo]
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        guard let view = viewIfLoaded as? EditorView else { return super.canPerformAction(action, withSender: sender) }
        if action == #selector(undoDrag) { return !view.isEditingText && view.dragHistory.canUndo }
        if action == #selector(redoDrag) { return !view.isEditingText && view.dragHistory.canRedo }
        return super.canPerformAction(action, withSender: sender)
    }

    @objc private func undoDrag() { (viewIfLoaded as? EditorView)?.undoMove() }
    @objc private func redoDrag() { (viewIfLoaded as? EditorView)?.undoMove(redo: true) }
}
extension UIResponder {
    public var parentViewController: UIViewController? {
        next as? UIViewController ?? next?.parentViewController
    }
}

/// Stateful per-axis magnetism: acquire close to a guide, release after deliberate movement.
/// The caller supplies the raw pointer position, never a previously snapped position.
struct EditorSnapAxis {
    private(set) var anchor: CGFloat?
    var acquireDistance: CGFloat = 3
    var releaseDistance: CGFloat = 7

    mutating func reset() { anchor = nil }

    mutating func resolve(_ raw: CGFloat, candidates: [CGFloat], enabled: Bool) -> CGFloat {
        guard enabled else { reset(); return raw }
        if let held = anchor {
            let stillAvailable = candidates.contains { abs($0 - held) < 0.5 }
            if stillAvailable && abs(raw - held) <= releaseDistance { return held }
            anchor = nil
            // Do not re-acquire in the same event that breaks free of an anchor.
            return raw
        }
        guard let nearest = candidates.min(by: { abs($0 - raw) < abs($1 - raw) }),
              abs(nearest - raw) <= acquireDistance else { return raw }
        anchor = nearest
        return nearest
    }
}

final class EditorView: UIView, UIGestureRecognizerDelegate, UIDropInteractionDelegate {
    let referenceImage = UIImageView()
    let canvas = EditorCanvasView()
    let chrome = AdvancedEditorChrome()
    let inspector = EditorInspector()
    var label: UILabel?
    let dragHistory = UndoManager()
    var gridEnabled = false
    var snapEnabled = false
    var centerLines = true
    var guideX: CGFloat?
    var guideY: CGFloat?
    private var observers: [NSObjectProtocol] = []
    private var handles: [EditorDragHandle] = []
    private weak var draggingControl: ControlElement?
    private var dragOrigin: CGPoint?
    private var dragStartTransform: KeyModelTransform?
    private var horizontalSnap = EditorSnapAxis()
    private var verticalSnap = EditorSnapAxis()
    var isEditingText: Bool {
        func containsResponder(_ view: UIView) -> Bool {
            view.isFirstResponder || view.subviews.contains(where: containsResponder)
        }
        if let window = window { return containsResponder(window) }
        return containsResponder(self)
    }
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if let button = editor.focusedControl?.button { return [button] }
        return [self]
    }
    init() {
        super.init(frame: screen.screenRect)
        dragHistory.groupsByEvent = false
        dragHistory.levelsOfUndo = 50
        backgroundColor = UIColor.black.withAlphaComponent(0.12)
        referenceImage.contentMode = .scaleAspectFit
        referenceImage.isUserInteractionEnabled = false
        addSubview(referenceImage)
        canvas.isUserInteractionEnabled = false
        addSubview(canvas)
        addSubview(chrome)
        addSubview(inspector)
        inspector.isHidden = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(doubleClick(sender:)))
        tap.delegate = self
        addGestureRecognizer(tap)
        addInteraction(UIDropInteraction(delegate: self))
        observers.append(NotificationCenter.default.addObserver(
            forName: .playtoolsGeometryChanged, object: nil, queue: .main) { [weak self] _ in
                self?.setNeedsLayout()
            })
        observers.append(NotificationCenter.default.addObserver(
            forName: .inputVisualized, object: nil, queue: .main) { [weak self] event in
                guard let point = event.userInfo?["point"] as? CGPoint else { return }
                self?.canvas.record(point: point, id: event.userInfo?["id"] as? Int ?? 0,
                                    phase: event.userInfo?["phase"] as? Int ?? 0)
                let key = event.userInfo?["key"] as? String ?? ""
                for control in editor.controls where control.button.title(for: .normal)?.contains(key) == true && !key.isEmpty {
                    let restingColor = control.button.backgroundColor
                    control.button.backgroundColor = EditorStyle.accent.withAlphaComponent(0.8)
                    UIView.animate(withDuration: 0.35) { control.button.backgroundColor = restingColor }
                }
            })
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func stopObserving() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }
    deinit { stopObserving() }
    override func layoutSubviews() {
        super.layoutSubviews()
        referenceImage.frame = screen.contentRect
        canvas.frame = bounds
        let safe = bounds.inset(by: safeAreaInsets)
        let width = max(1, min(680, safe.width - 16))
        let height = min(chrome.preferredHeight, max(34, safe.height - 16))
        let origin = chrome.draggedOrigin ?? CGPoint(x: safe.midX - width / 2, y: safe.minY + 8)
        chrome.frame = CGRect(x: min(max(safe.minX, origin.x), safe.maxX - width),
                              y: min(max(safe.minY, origin.y), safe.maxY - height), width: width, height: height)
        let inspectorWidth = max(1, min(620, safe.width - 24))
        let inspectorHeight = min(620, max(1, safe.height - 24))
        inspector.frame = CGRect(x: min(max(safe.minX, safe.midX - inspectorWidth / 2 + inspector.floatingOffset.x), safe.maxX - inspectorWidth),
                                 y: min(max(safe.minY, safe.midY - inspectorHeight / 2 + inspector.floatingOffset.y), safe.maxY - inspectorHeight),
                                 width: inspectorWidth, height: inspectorHeight)
        editor.controls.forEach { $0.refreshGeometry() }
        layoutHandles()
        canvas.setNeedsDisplay()
        bringChromeForward()
    }
    func bringChromeForward() {
        bringSubviewToFront(chrome)
        handles.forEach { bringSubviewToFront($0) }
        bringSubviewToFront(inspector)
    }
    func refreshChrome() { chrome.refresh(); setNeedsLayout() }
    func refreshSelection() {
        chrome.refreshConflicts()
        inspector.refresh()
        handles.forEach { $0.removeFromSuperview() }
        handles.removeAll()
        if editor.selectedEditingControl != nil {
            addHandle(kind: "size")
            if let gesture = editor.selectedEditingControl as? GestureElementModel {
                if gesture.data.kind == .swipe {
                    addHandle(kind: "end")
                    addHandle(kind: "curve")
                } else if gesture.data.kind == .pinch { addHandle(kind: "pinch") }
            }
        }
        layoutHandles()
        canvas.setNeedsDisplay()
        bringChromeForward()
    }
    private func addHandle(kind: String) {
        let handle = EditorDragHandle(kind: kind)
        handle.onDrag = { [weak self] delta in self?.dragHandle(kind, delta: delta) }
        handles.append(handle)
        addSubview(handle)
    }
    private func layoutHandles() {
        guard let selected = editor.selectedEditingControl else { return }
        for handle in handles {
            var point = CGPoint(x: selected.button.frame.maxX, y: selected.button.frame.maxY)
            if let gesture = selected as? GestureElementModel {
                if handle.kind == "end" { point = gesture.data.endPoint.cgPoint }
                if handle.kind == "curve" {
                    point = gesture.data.controlPoint?.cgPoint ?? CGPoint(x: selected.button.center.x, y: selected.button.center.y - 80)
                }
                if handle.kind == "pinch" {
                    point = CGPoint(x: selected.button.center.x + gesture.data.pinchEndRadius.absoluteSize,
                                    y: selected.button.center.y)
                }
            }
            handle.frame = CGRect(x: point.x - 9, y: point.y - 9, width: 18, height: 18)
        }
    }
    private func dragHandle(_ kind: String, delta: CGPoint) {
        guard let selected = editor.selectedEditingControl else { return }
        if kind == "size" {
            var transform = selected.editableTransform
            transform.size = min(1, max(0.01, transform.size + (delta.x + delta.y) / max(1, max(screen.contentRect.width, screen.contentRect.height))))
            selected.editableTransform = transform
        } else if let gesture = selected as? GestureElementModel {
            if kind == "pinch" {
                gesture.data.pinchEndRadius = min(0.5, max(0, gesture.data.pinchEndRadius + delta.x / max(1, max(screen.contentRect.width, screen.contentRect.height))))
            } else {
                var point = kind == "end" ? gesture.data.endPoint : gesture.data.controlPoint ?? NormalizedPoint(x: 0.5, y: 0.5)
                point.x = min(1, max(0, point.x + delta.x / max(1, screen.contentRect.width)))
                point.y = min(1, max(0, point.y + delta.y / max(1, screen.contentRect.height)))
                if kind == "end" { gesture.data.endPoint = point } else { gesture.data.controlPoint = point }
            }
        }
        inspector.refresh()
        editor.scheduleTestRefresh()
        layoutHandles()
        canvas.setNeedsDisplay()
    }
    @objc func doubleClick(sender: UITapGestureRecognizer) {
        if let pickPoint = inspector.pickMacroPoint {
            inspector.pickMacroPoint = nil
            pickPoint(sender.location(in: self))
            refreshChrome()
            return
        }
        endEditing(true)
        editor.controls.forEach { $0.focus(false) }
        editor.focusedControl = nil
        refreshSelection()
        inspector.close()
        editor.createPendingButton(at: sender.location(in: self))
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if inspector.pickMacroPoint != nil, let touched = touch.view {
            return touched === self || !touched.isDescendant(of: chrome)
        }
        return touch.view === self || touch.view === canvas || touch.view === referenceImage
    }
    @objc func openControlSettings(_ sender: UITapGestureRecognizer) {
        guard let element = sender.view as? Element else { return }
        guard let control = element.model else { return }
        revealControl(control)
    }

    func revealControl(_ control: ControlElement) {
        editor.finishInputCapture()
        editor.updateFocus(button: control.button)
        inspector.isPresented = true
        inspector.refresh()
        setNeedsLayout()
        bringChromeForward()
    }
    @objc func clickedControl(_ sender: UITapGestureRecognizer) {
        guard let element = sender.view as? Element, let control = element.model else { return }
        if !editor.testMode && editor.focusedControl === control && !(control is JoystickModel) &&
           !((control as? ChildButtonModel)?.parent is JoystickModel) {
            if editor.captureShortcut == "mouseActivation" && control is MouseAreaModel {
                editor.captureShortcut = nil
                refreshChrome()
            }
            guard editor.captureShortcut == nil else { return }
            editor.setKey(KeyCodeNames.leftMouseButton)
        } else {
            editor.updateFocus(button: element)
            if editor.testMode { previewSelected() }
        }
    }
    @objc func dragged(_ sender: UIPanGestureRecognizer) {
        guard let element = sender.view as? Element else { return }
        if editor.focusedControl?.button !== element { editor.updateFocus(button: element) }
        guard let control = editor.selectedEditingControl else { return }
        if sender.state == .began || draggingControl !== control || dragOrigin == nil {
            draggingControl = control
            dragOrigin = control.button.center
            dragStartTransform = control.editableTransform
            horizontalSnap.reset()
            verticalSnap.reset()
        }
        guard let origin = dragOrigin else { return }
        let translation = sender.translation(in: self)
        // Translation remains cumulative for the entire pan. Snapping must not consume
        // sub-threshold pointer deltas, otherwise slow movement can never escape a guide.
        let raw = CGPoint(x: origin.x + translation.x, y: origin.y + translation.y)
        var xAnchors = [screen.contentRect.midX]
        var yAnchors = [screen.contentRect.midY]
        for other in editor.controls where other !== control {
            xAnchors.append(other.button.center.x)
            yAnchors.append(other.button.center.y)
        }
        if gridEnabled {
            xAnchors.append(screen.contentRect.minX + ((raw.x - screen.contentRect.minX) / 24).rounded() * 24)
            yAnchors.append(screen.contentRect.minY + ((raw.y - screen.contentRect.minY) / 24).rounded() * 24)
        }
        let x = horizontalSnap.resolve(raw.x, candidates: xAnchors, enabled: snapEnabled)
        let y = verticalSnap.resolve(raw.y, candidates: yAnchors, enabled: snapEnabled)
        guideX = snapEnabled ? horizontalSnap.anchor : nearbyGuide(raw.x, anchors: xAnchors)
        guideY = snapEnabled ? verticalSnap.anchor : nearbyGuide(raw.y, anchors: yAnchors)
        control.move(deltaY: y - control.button.center.y, deltaX: x - control.button.center.x)
        if sender.state == .ended || sender.state == .cancelled || sender.state == .failed {
            if let start = dragStartTransform {
                if sender.state != .ended {
                    control.editableTransform = start
                } else if start != control.editableTransform {
                    dragHistory.beginUndoGrouping()
                    registerMove(of: control, to: start)
                    dragHistory.endUndoGrouping()
                    chrome.refreshHistory()
                }
            }
            draggingControl = nil
            dragOrigin = nil
            dragStartTransform = nil
            horizontalSnap.reset()
            verticalSnap.reset()
            guideX = nil
            guideY = nil
        }
        inspector.refresh()
        editor.scheduleTestRefresh()
        layoutHandles()
        canvas.setNeedsDisplay()
    }

    private func nearbyGuide(_ value: CGFloat, anchors: [CGFloat]) -> CGFloat? {
        guard let nearest = anchors.min(by: { abs($0 - value) < abs($1 - value) }),
              abs(nearest - value) <= 3 else { return nil }
        return nearest
    }

    private func registerMove(of control: ControlElement, to transform: KeyModelTransform) {
        dragHistory.registerUndo(withTarget: control.button) { [weak self] element in
            guard let self = self, let control = element.model else { return }
            self.registerMove(of: control, to: control.editableTransform)
            var position = control.editableTransform
            position.xCoord = transform.xCoord
            position.yCoord = transform.yCoord
            control.editableTransform = position
            self.refreshSelection()
        }
        dragHistory.setActionName(editorText("Move control"))
    }

    func undoMove(redo: Bool = false) {
        if redo { dragHistory.redo() } else { dragHistory.undo() }
        chrome.refreshHistory()
    }

    func previewSelected() {
        guard let control = editor.selectedEditingControl else { return }
        let restingColor = control.button.backgroundColor
        control.button.backgroundColor = EditorStyle.accent
        UIView.animate(withDuration: 0.35) {
            control.button.backgroundColor = restingColor
        }
        if let gesture = control as? GestureElementModel {
            AdvancedInputRuntime.shared.previewGesture(gesture.data)
        } else {
            let start = control.button.center
            canvas.record(point: start, id: -1, phase: UITouch.Phase.began.rawValue)
            if control is JoystickModel {
                canvas.record(point: CGPoint(x: start.x, y: start.y - control.button.bounds.height / 2),
                              id: -1, phase: UITouch.Phase.moved.rawValue)
            }
            canvas.record(point: start, id: -1, phase: UITouch.Phase.ended.rawValue)
        }
    }
    func previewKey(_ code: Int) {
        for control in editor.controls {
            let matches: Bool
            if let button = control as? ButtonModel { matches = button.data.keyCode == code }
            else if let gesture = control as? GestureElementModel { matches = gesture.data.keyCode == code }
            else if let stick = control as? JoystickModel {
                matches = [stick.data.upKeyCode, stick.data.downKeyCode, stick.data.leftKeyCode, stick.data.rightKeyCode].contains(code)
            } else { matches = false }
            if matches { editor.updateFocus(button: control.button); previewSelected() }
        }
    }
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        session.canLoadObjects(ofClass: NSString.self)
    }
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: .copy)
    }
    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        let point = session.location(in: self)
        session.loadObjects(ofClass: NSString.self) { [weak self] items in
            guard let name = items.first as? String else { return }
            DispatchQueue.main.async { self?.chrome.addPrimitive(name, at: point) }
        }
    }
}

final class EditorDragHandle: UIView {
    let kind: String
    var onDrag: ((CGPoint) -> Void)?
    init(kind: String) {
        self.kind = kind
        super.init(frame: .zero)
        backgroundColor = kind == "curve" ? .systemOrange : EditorStyle.accent
        layer.cornerRadius = 4
        layer.borderColor = UIColor.white.cgColor
        layer.borderWidth = 1
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    @objc private func drag(_ sender: UIPanGestureRecognizer) {
        onDrag?(sender.translation(in: superview))
        sender.setTranslation(.zero, in: superview)
    }
}




