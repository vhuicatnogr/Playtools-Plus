//
//  EditorElement.swift
//  PlayTools
//
//  Created by 许沂聪 on 2023/12/26.
//

import Foundation
import UIKit
class Element: UIButton {
    weak var model: ControlElement?

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    func commonInit() {
        backgroundColor = UIColor(white: 0.17, alpha: 0.86)
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.8
        layer.borderColor = UIColor.white.withAlphaComponent(0.40).cgColor
        setTitleColor(EditorStyle.text, for: .normal)
        titleLabel?.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        let recognizer = UIPanGestureRecognizer(target: editor.view, action: #selector(editor.view.dragged(_:)))
        addGestureRecognizer(recognizer)
        let doubleTap = UITapGestureRecognizer(target: editor.view, action: #selector(EditorView.openControlSettings(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        let singleClick = UITapGestureRecognizer(target: editor.view, action: #selector(EditorView.clickedControl(_:)))
        singleClick.require(toFail: doubleTap)
        addGestureRecognizer(singleClick)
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

    func update() {
        layer.cornerRadius = 0.5 * bounds.size.width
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
        layer.borderColor = (focus ? EditorStyle.accent : UIColor.white.withAlphaComponent(0.40)).cgColor
        setTitleColor(focus ? .white : EditorStyle.text, for: .normal)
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
