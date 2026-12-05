//
//  EditorElement.swift
//  PlayTools
//
//  Created by 许沂聪 on 2023/12/26.
//

import Foundation
import UIKit
import QuartzCore
class Element: UIButton {
    weak var model: ControlElement?
    private let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let sheen = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    func commonInit() {
        backgroundColor = .clear
        glass.isUserInteractionEnabled = false
        glass.clipsToBounds = true
        insertSubview(glass, at: 0)
        sheen.colors = [UIColor.white.withAlphaComponent(0.23).cgColor, EditorGlassStyle.accent.withAlphaComponent(0.045).cgColor, UIColor.white.withAlphaComponent(0.015).cgColor]
        sheen.locations = [0, 0.48, 1]
        sheen.startPoint = CGPoint(x: 0.1, y: 0)
        sheen.endPoint = CGPoint(x: 0.9, y: 1)
        glass.contentView.layer.addSublayer(sheen)
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.8
        layer.borderColor = UIColor.white.withAlphaComponent(0.40).cgColor
        setTitleColor(EditorGlassStyle.text, for: .normal)
        titleLabel?.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        titleLabel?.layer.shadowColor = UIColor.black.cgColor
        titleLabel?.layer.shadowOpacity = 0.8
        titleLabel?.layer.shadowRadius = 3
        titleLabel?.layer.shadowOffset = CGSize(width: 0, height: 1)
        addTarget(editor.view, action: #selector(editor.view.pressed(sender:)), for: .touchUpInside)
        let recognizer = UIPanGestureRecognizer(target: editor.view, action: #selector(editor.view.dragged(_:)))
        addGestureRecognizer(recognizer)
        let doubleTap = UITapGestureRecognizer(target: editor.view, action: #selector(EditorView.openControlSettings(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        isUserInteractionEnabled = true
        clipsToBounds = true
        titleLabel?.minimumScaleFactor = 0.5
        titleLabel?.numberOfLines = 2
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.textAlignment = .center
        configuration?.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2)
        update()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        glass.layer.cornerRadius = layer.cornerRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheen.frame = glass.bounds
        CATransaction.commit()
    }

    func update() {
        layer.cornerRadius = 0.5 * bounds.size.width
        glass.frame = bounds
        glass.layer.cornerRadius = layer.cornerRadius
        setNeedsLayout()
    }

    func setCenterXY(newX: CGFloat, newY: CGFloat) {
        self.center = CGPoint(x: newX, y: newY)
    }

    func setSize(newSize: CGFloat) {
        let center = self.center
        setWidth(width: newSize)
        setHeight(height: newSize)
        self.center = center
        update()
    }

    func focus(_ focus: Bool) {
        layer.borderWidth = focus ? 2 : 0.8
        layer.borderColor = (focus ? EditorGlassStyle.accent : UIColor.white.withAlphaComponent(0.40)).cgColor
        glass.contentView.backgroundColor = focus ? EditorGlassStyle.accent.withAlphaComponent(0.12) : .clear
        setTitleColor(focus ? .white : EditorGlassStyle.text, for: .normal)
        setNeedsDisplay()
    }

}

extension UIView {
    func setX(xCoord: CGFloat) {
        self.center = CGPoint(x: xCoord, y: self.center.y)
    }

    func setY(yCoord: CGFloat) {
        self.center = CGPoint(x: self.center.x, y: yCoord)
    }

    func setWidth(width: CGFloat) {
        var frame: CGRect = self.frame
        frame.size.width = width
        self.frame = frame
    }

    func setHeight(height: CGFloat) {
        var frame: CGRect = self.frame
        frame.size.height = height
        self.frame = frame
    }
}
