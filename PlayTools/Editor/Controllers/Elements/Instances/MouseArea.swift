//
//  MouseArea.swift
//  PlayTools
//
//  Created by 许沂聪 on 2023/12/25.
//

import Foundation

class MouseAreaModel: ControlModel<MouseArea> {
    func save() -> MouseArea {
        data
    }

    override func setKey(code: Int, name: String) {
        if code < 0 && name.hasSuffix("tick") {
            data.keyName = name
            data.activationKey = nil
        } else if code < 0 {
            self.data.keyName = "Mouse"
            self.data.activationKey = name == "Mouse" ? nil : name
        } else {
            self.data.keyName = "Mouse"
            self.data.activationKey = KeyCodeNames.keyCodes[code] ?? name
        }
        button.setTitle(displayName, for: UIControl.State.normal)
    }

    var displayName: String {
        if data.keyName.hasSuffix("tick") { return data.keyName }
        if let key = data.activationKey, !key.isEmpty { return "Mouse · \(key)" }
        return "Mouse"
    }

    override init(data: MouseArea) {
        super.init(data: data)
        button.setTitle(displayName, for: .normal)
    }
}
