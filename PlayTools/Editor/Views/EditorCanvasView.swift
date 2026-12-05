import UIKit

final class EditorCanvasView: UIView {
    private var trails: [Int: [CGPoint]] = [:]
    private var generations: [Int: Int] = [:]
    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = .clear }
    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func record(point: CGPoint, id: Int, phase: Int) {
        if phase == UITouch.Phase.began.rawValue {
            if trails.count > 16 { trails.removeAll() }
            trails[id] = []
            generations[id, default: 0] += 1
        }
        trails[id, default: []].append(point)
        if let count = trails[id]?.count, count > 120 { trails[id]?.removeFirst(count - 120) }
        if phase == UITouch.Phase.ended.rawValue || phase == UITouch.Phase.cancelled.rawValue {
            let generation = generations[id]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard self?.generations[id] == generation else { return }
                self?.trails[id] = nil
                self?.setNeedsDisplay()
            }
        }
        setNeedsDisplay()
    }
    override func draw(_ rect: CGRect) {
        guard let editorView = superview as? EditorView else { return }
        let content = screen.contentRect
        if editorView.gridEnabled {
            let grid = UIBezierPath()
            for x in stride(from: content.minX, through: content.maxX, by: 24) {
                grid.move(to: CGPoint(x: x, y: content.minY))
                grid.addLine(to: CGPoint(x: x, y: content.maxY))
            }
            for y in stride(from: content.minY, through: content.maxY, by: 24) {
                grid.move(to: CGPoint(x: content.minX, y: y))
                grid.addLine(to: CGPoint(x: content.maxX, y: y))
            }
            UIColor.white.withAlphaComponent(0.075).setStroke()
            grid.lineWidth = 0.5
            grid.stroke()
        }
        if editorView.centerLines {
            let cross = UIBezierPath()
            cross.move(to: CGPoint(x: content.midX, y: content.minY))
            cross.addLine(to: CGPoint(x: content.midX, y: content.maxY))
            cross.move(to: CGPoint(x: content.minX, y: content.midY))
            cross.addLine(to: CGPoint(x: content.maxX, y: content.midY))
            EditorGlassStyle.accent.withAlphaComponent(0.30).setStroke()
            cross.lineWidth = 0.75
            cross.setLineDash([5, 5], count: 2, phase: 0)
            cross.stroke()
        }
        UIColor.white.withAlphaComponent(0.16).setStroke()
        let edge = UIBezierPath(roundedRect: content.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 14)
        edge.lineWidth = 0.75
        edge.stroke()
        let guides = UIBezierPath()
        if let x = editorView.guideX {
            guides.move(to: CGPoint(x: x, y: content.minY))
            guides.addLine(to: CGPoint(x: x, y: content.maxY))
        }
        if let y = editorView.guideY {
            guides.move(to: CGPoint(x: content.minX, y: y))
            guides.addLine(to: CGPoint(x: content.maxX, y: y))
        }
        EditorGlassStyle.secondary.withAlphaComponent(0.9).setStroke()
        guides.lineWidth = 1.25
        guides.setLineDash([4, 3], count: 2, phase: 0)
        guides.stroke()
        if let gesture = editor.selectedEditingControl as? GestureElementModel { drawGesture(gesture) }
        for points in trails.values {
            guard let first = points.first, let last = points.last else { continue }
            let path = UIBezierPath()
            path.move(to: first)
            points.dropFirst().forEach { path.addLine(to: $0) }
            UIGraphicsGetCurrentContext()?.saveGState()
            UIGraphicsGetCurrentContext()?.setShadow(offset: .zero, blur: 7, color: EditorGlassStyle.accent.withAlphaComponent(0.5).cgColor)
            EditorGlassStyle.accent.setStroke()
            path.lineWidth = 2
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
            let tip = UIBezierPath(ovalIn: CGRect(x: last.x - 6, y: last.y - 6, width: 12, height: 12))
            UIColor.white.withAlphaComponent(0.85).setFill()
            tip.fill()
            tip.stroke()
            UIGraphicsGetCurrentContext()?.restoreGState()
        }
    }
    private func drawGesture(_ model: GestureElementModel) {
        let gesture = model.data
        let start = model.button.center
        let path = UIBezierPath()
        EditorGlassStyle.accent.withAlphaComponent(0.85).setStroke()
        path.lineWidth = 2
        switch gesture.kind {
        case .swipe:
            path.move(to: start)
            if let control = gesture.controlPoint { path.addQuadCurve(to: gesture.endPoint.cgPoint, controlPoint: control.cgPoint) }
            else { path.addLine(to: gesture.endPoint.cgPoint) }
        case .pinch:
            for radius in [gesture.pinchStartRadius, gesture.pinchEndRadius] {
                let size = radius.absoluteSize
                path.append(UIBezierPath(ovalIn: CGRect(x: start.x - size, y: start.y - size,
                                                       width: size * 2, height: size * 2)))
            }
        case .tapChain:
            path.move(to: start)
            for (index, step) in gesture.tapSteps.enumerated() {
                let point = step.point.cgPoint
                path.addLine(to: point)
                path.append(UIBezierPath(ovalIn: CGRect(x: point.x - 10, y: point.y - 10, width: 20, height: 20)))
                ("\(index + 1) · \(step.delayMS)ms" as NSString).draw(at: CGPoint(x: point.x + 12, y: point.y),
                    withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                                     .foregroundColor: EditorGlassStyle.text])
            }
        }
        path.stroke()
    }
}
