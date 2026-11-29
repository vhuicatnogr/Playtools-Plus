import Foundation
import UIKit

protocol ControlElement: AnyObject {
    var button: Element { get }
    var editableTransform: KeyModelTransform { get set }
    var editableOptions: InputOptions { get set }
    func move(deltaY: CGFloat, deltaX: CGFloat)
    func focus(_ focus: Bool)
    func setKey(code: Int)
    func setKey(name: String)
    func resize(down: Bool)
    func remove()
    func refreshGeometry()
}

class ControlModel<ElementType: BaseElement>: ControlElement {
    var data: ElementType
    var button: Element
    var editableTransform: KeyModelTransform {
        get { data.transform }
        set {
            data.transform = newValue
            refreshGeometry()
            editor.scheduleTestRefresh()
        }
    }
    var editableOptions: InputOptions {
        get {
            if let value = data as? Button { return value.options ?? InputOptions() }
            if let value = data as? Joystick { return value.options ?? InputOptions() }
            if let value = data as? MouseArea { return value.resolvedOptions }
            if let value = data as? GestureMapping { return value.options ?? InputOptions() }
            return InputOptions()
        }
        set {
            if var value = data as? Button {
                value.options = newValue
                if let typed = value as? ElementType { data = typed }
            } else if var value = data as? Joystick {
                value.options = newValue
                if let typed = value as? ElementType { data = typed }
            } else if var value = data as? MouseArea {
                value.options = newValue
                if let typed = value as? ElementType { data = typed }
            } else if var value = data as? GestureMapping {
                value.options = newValue
                if let typed = value as? ElementType { data = typed }
            }
            editor.scheduleTestRefresh()
        }
    }
    func focus(_ focus: Bool) { button.focus(focus) }
    init(data: ElementType) {
        self.data = data
        button = Element(frame: .zero)
        button.model = self
        refreshGeometry()
    }
    func refreshGeometry() {
        let size = max(12, data.transform.size.absoluteSize)
        button.bounds.size = CGSize(width: size, height: size)
        button.center = CGPoint(x: data.transform.xCoord.absoluteX, y: data.transform.yCoord.absoluteY)
        button.update()
    }
    func remove() { button.removeFromSuperview() }
    func move(deltaY: CGFloat, deltaX: CGFloat) {
        data.transform.xCoord = min(1, max(0, (button.center.x + deltaX).relativeX))
        data.transform.yCoord = min(1, max(0, (button.center.y + deltaY).relativeY))
        refreshGeometry()
        editor.scheduleTestRefresh()
    }
    func resize(down: Bool) {
        data.transform.size = min(1, max(0.01, data.transform.size * (down ? 0.9 : 1 / 0.9)))
        refreshGeometry()
        editor.view?.refreshSelection()
        editor.scheduleTestRefresh()
    }
    func setKey(code: Int, name: String) {}
    func setKey(code: Int) {
        setKey(code: code, name: KeyCodeNames.keyCodes[code] ?? "Btn")
        editor.scheduleTestRefresh()
    }
    func setKey(name: String) {
        setKey(code: KeyCodeNames.defaultCode, name: name)
        editor.scheduleTestRefresh()
    }
}
