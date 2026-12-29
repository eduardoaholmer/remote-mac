import Carbon.HIToolbox
import CoreGraphics

package enum KeyModifier: String, Codable, Sendable, CaseIterable {
    case control, option, shift, command

    var keyCode: CGKeyCode {
        let code = switch self {
        case .control: kVK_Control
        case .option: kVK_Option
        case .shift: kVK_Shift
        case .command: kVK_Command
        }
        return CGKeyCode(code)
    }

    var flag: CGEventFlags {
        switch self {
        case .control: .maskControl
        case .option: .maskAlternate
        case .shift: .maskShift
        case .command: .maskCommand
        }
    }
}

package enum Key: Equatable, Sendable {
    package enum Special: String, Sendable, CaseIterable {
        case escape, tab, space, `return`, backspace, delete, up, down, left, right

        var keyCode: CGKeyCode {
            let code = switch self {
            case .escape: kVK_Escape
            case .tab: kVK_Tab
            case .space: kVK_Space
            case .return: kVK_Return
            case .backspace: kVK_Delete
            case .delete: kVK_ForwardDelete
            case .up: kVK_UpArrow
            case .down: kVK_DownArrow
            case .left: kVK_LeftArrow
            case .right: kVK_RightArrow
            }
            return CGKeyCode(code)
        }

        /// Um teclado real marca estas teclas. Sem isso, Control + ↑ não abre o Mission Control.
        var flags: CGEventFlags {
            switch self {
            case .up, .down, .left, .right: [.maskNumericPad, .maskSecondaryFn]
            case .delete: .maskSecondaryFn
            default: []
            }
        }
    }

    case special(Special)
    case character(Character)

    package init?(_ name: String) {
        if let special = Special(rawValue: name) {
            self = .special(special)
        } else if name.count == 1, let character = name.first,
                  !name.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
            self = .character(character)
        } else {
            return nil
        }
    }
}

@MainActor
package protocol KeyboardControlling: AnyObject {
    func type(_ text: String)
    /// false se a tecla não existe no teclado em uso no Mac.
    func press(_ key: Key, modifiers: Set<KeyModifier>) -> Bool
}

/// O que se digita aqui pode ser senha: nada é guardado nem registrado.
@MainActor
package final class KeyboardController: KeyboardControlling {
    package init() {}

    /// Envia os caracteres prontos, sem depender do teclado configurado no Mac.
    package func type(_ text: String) {
        for character in text {
            switch character {
            case "\n", "\r\n": post(Key.Special.return.keyCode, flags: [])
            case "\t": post(Key.Special.tab.keyCode, flags: [])
            default: post(0, flags: [], text: Array(String(character).utf16))
            }
        }
    }

    package func press(_ key: Key, modifiers: Set<KeyModifier>) -> Bool {
        var modifiers = modifiers
        let code: CGKeyCode
        var keyFlags: CGEventFlags = []
        var text: [UInt16]?
        switch key {
        case .special(let special):
            code = special.keyCode
            keyFlags = special.flags
        case .character(let character):
            guard let found = Self.keyCode(for: character) else { return false }
            code = found.code
            if found.needsShift { modifiers.insert(.shift) }
            // O evento nasce com o caractere sem Shift nem Option. Em atalhos isso não importa.
            if modifiers.isDisjoint(with: [.command, .control]) {
                text = Self.withLayout { Self.output(of: code, modifiers: modifiers, layout: $0) }
            }
        }
        // Como num teclado: segura os modificadores, toca a tecla e solta na ordem inversa.
        let held = KeyModifier.allCases.filter(modifiers.contains)
        var flags: CGEventFlags = []
        for modifier in held {
            flags.insert(modifier.flag)
            postOne(modifier.keyCode, down: true, flags: flags)
        }
        post(code, flags: flags.union(keyFlags), text: text)
        for modifier in held.reversed() {
            flags.remove(modifier.flag)
            postOne(modifier.keyCode, down: false, flags: flags)
        }
        return true
    }

    private func post(_ code: CGKeyCode, flags: CGEventFlags, text: [UInt16]? = nil) {
        postOne(code, down: true, flags: flags, text: text)
        postOne(code, down: false, flags: flags, text: text)
    }

    private func postOne(_ code: CGKeyCode, down: Bool, flags: CGEventFlags, text: [UInt16]? = nil) {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { return }
        event.flags = flags
        if let text { event.keyboardSetUnicodeString(stringLength: text.count, unicodeString: text) }
        event.post(tap: .cghidEventTap)
    }

    /// Procura a tecla que produz o caractere no teclado em uso: ⌘Z fica em lugares diferentes
    /// em QWERTY e AZERTY.
    static func keyCode(for character: Character) -> (code: CGKeyCode, needsShift: Bool)? {
        let wanted = Array(String(character).lowercased().utf16)
        return withLayout { layout in
            for modifiers in [[], [.shift]] as [Set<KeyModifier>] {
                for code in CGKeyCode(0)..<128 where output(of: code, modifiers: modifiers, layout: layout) == wanted {
                    return (code, !modifiers.isEmpty)
                }
            }
            return nil
        }
    }

    private static func withLayout<T>(_ body: (UnsafePointer<UCKeyboardLayout>) -> T?) -> T? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { $0.bindMemory(to: UCKeyboardLayout.self).baseAddress.flatMap(body) }
    }

    static func output(
        of code: CGKeyCode, modifiers: Set<KeyModifier>, layout: UnsafePointer<UCKeyboardLayout>
    ) -> [UInt16]? {
        let state = (modifiers.contains(.shift) ? shiftKey : 0) | (modifiers.contains(.option) ? optionKey : 0)
        var deadKeys: UInt32 = 0
        var length = 0
        var output = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
            layout, code, UInt16(kUCKeyActionDown), UInt32(state >> 8), UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, output.count, &length, &output
        )
        return status == noErr && length > 0 ? Array(output.prefix(length)) : nil
    }
}
