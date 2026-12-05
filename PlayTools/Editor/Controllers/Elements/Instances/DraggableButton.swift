//
//  DraggableButton.swift
//  PlayTools
//
//  Created by 许沂聪 on 2023/12/25.
//

import Foundation

class DraggableButtonModel: ControlModel<Button>, ParentElement {
    func unfocusChildren() {
        childButton?.focus(false)
    }

    var childButton: ChildButtonModel?

    private func synchronizeChildBinding() {
        guard let child = childButton else { return }
        data.keyCode = child.data.keyCode
        data.keyName = child.data.keyCode == KeyCodeNames.defaultCode ? child.data.keyName :
            (KeyCodeNames.keyCodes[child.data.keyCode] ?? child.data.keyName)
    }

    func childBindingDidChange() {
        synchronizeChildBinding()
        refreshBindingLabel()
        editor.scheduleTestRefresh()
    }

    private func refreshBindingLabel() {
        guard let child = childButton else { return }
        let key = child.data.keyCode == KeyCodeNames.defaultCode ? child.data.keyName :
            (KeyCodeNames.keyCodes[child.data.keyCode] ?? child.data.keyName)
        button.setTitle("Drag · \(key)", for: .normal)
    }

    func save() -> Button {
        synchronizeChildBinding()
        return data
    }

    override init(data: Button) {
        super.init(data: data)
        button = DraggableButtonElement(frame: CGRect(
            x: data.transform.xCoord.absoluteX - data.transform.size.absoluteSize/2,
            y: data.transform.yCoord.absoluteY - data.transform.size.absoluteSize/2,
            width: data.transform.size.absoluteSize,
            height: data.transform.size.absoluteSize
        ))
        button.model = self
        // temporarily, cannot map controller keys to draggable buttons
        // The child holds the trigger; mouse movement drives the drag area.
        childButton = ChildButtonModel(
            data: self.data,
            parent: self
        )
        synchronizeChildBinding()
        refreshBindingLabel()
        button.update()
    }

    override func setKey(code: Int, name: String) {
        // Mouse motion identifies the drag source; the child keeps the activation key.
        if code == KeyCodeNames.defaultCode && name == KeyCodeNames.mouseMove {
            refreshBindingLabel()
            return
        }
        childButton?.setKey(code: code, name: name)
        synchronizeChildBinding()
        refreshBindingLabel()
    }

    override func focus(_ focus: Bool) {
        super.focus(focus)
        if !focus {
            unfocusChildren()
        }
    }
}
