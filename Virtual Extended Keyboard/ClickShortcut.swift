//
//  ClickShortcut.swift
//  Virtual Extended Keyboard
//
//  A key with modifiers that runs a saved click, and its name for menus and speech.
//

import Cocoa
import Carbon

/// A key and the modifiers held with it. Fn is ignored, because function keys, arrows and the keys near them always carry it.
struct ClickShortcut: Codable, Hashable {
	var keyCode: Int
	var command = false
	var option = false
	var control = false
	var shift = false

	private static let modifierMask: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]

	private static let functionKeys: [Int: Int] = [122: 1, 120: 2, 99: 3, 118: 4, 96: 5, 97: 6, 98: 7, 100: 8, 101: 9, 109: 10, 103: 11, 111: 12, 105: 13, 107: 14, 113: 15, 106: 16, 64: 17, 79: 18, 80: 19, 90: 20]
	/// Names and menu key equivalents of keys that do not type a character.
	private static let specialKeys: [Int: (name: String, equivalent: Int?)] = [
		36: ("Return", 0x0D), 48: ("Tab", 0x09), 49: ("Space", 0x20), 51: ("Delete", 0x08), 53: ("Escape", 0x1B),
		117: ("Forward Delete", NSDeleteFunctionKey), 114: ("Help", NSHelpFunctionKey),
		115: ("Home", NSHomeFunctionKey), 119: ("End", NSEndFunctionKey), 116: ("Page Up", NSPageUpFunctionKey), 121: ("Page Down", NSPageDownFunctionKey),
		123: ("Left Arrow", NSLeftArrowFunctionKey), 124: ("Right Arrow", NSRightArrowFunctionKey), 125: ("Down Arrow", NSDownArrowFunctionKey), 126: ("Up Arrow", NSUpArrowFunctionKey),
		65: ("Keypad .", nil), 67: ("Keypad *", nil), 69: ("Keypad +", nil), 71: ("Keypad Clear", nil), 75: ("Keypad /", nil), 76: ("Keypad Enter", nil), 78: ("Keypad -", nil), 81: ("Keypad =", nil),
		82: ("Keypad 0", nil), 83: ("Keypad 1", nil), 84: ("Keypad 2", nil), 85: ("Keypad 3", nil), 86: ("Keypad 4", nil), 87: ("Keypad 5", nil), 88: ("Keypad 6", nil), 89: ("Keypad 7", nil), 91: ("Keypad 8", nil), 92: ("Keypad 9", nil),
	]
	/// Keys whose events carry the Fn flag without the user holding Fn. Any other key with Fn belongs to the numpad and function key mapping.
	private static func carriesFn(_ keyCode: Int) -> Bool {
		return functionKeys[keyCode] != nil || (114...126).contains(keyCode)
	}

	/// The shortcut a key down event would trigger. Nil for keys held with Fn that the numpad and function key mapping uses.
	init?(keyCode: Int64, flags: CGEventFlags) {
		guard !flags.contains(.maskSecondaryFn) || ClickShortcut.carriesFn(Int(keyCode)) else { return nil }
		self.keyCode = Int(keyCode)
		command = flags.contains(.maskCommand)
		option = flags.contains(.maskAlternate)
		control = flags.contains(.maskControl)
		shift = flags.contains(.maskShift)
	}

	var modifiers: CGEventFlags {
		var flags: CGEventFlags = []
		if command { flags.insert(.maskCommand) }
		if option { flags.insert(.maskAlternate) }
		if control { flags.insert(.maskControl) }
		if shift { flags.insert(.maskShift) }
		return flags
	}

	/// Why this key cannot be a shortcut, or nil when it can.
	var problem: String? {
		let modifiers = self.modifiers
		if ClickShortcut.functionKeys[keyCode] == nil && modifiers.intersection([.maskCommand, .maskAlternate, .maskControl]).isEmpty {
			return "\(name) types text. Add command, option or control."
		}
		let isMouseCommand: Bool
		switch keyCode {
		case 50: isMouseCommand = true
		case 53: isMouseCommand = modifiers == .maskControl
		case 8, 46, 123, 124, 125, 126: isMouseCommand = modifiers == [.maskCommand, .maskAlternate, .maskShift]
		default: isMouseCommand = false
		}
		return isMouseCommand ? "\(name) is already a mouse command." : nil
	}

	/// "Command+Option+K", in the order the app names modifiers elsewhere.
	var name: String {
		let names = [(command, "Command"), (option, "Option"), (control, "Control"), (shift, "Shift")].filter { $0.0 }.map { $0.1 }
		return (names + [keyName]).joined(separator: "+")
	}

	private var keyName: String {
		if let number = ClickShortcut.functionKeys[keyCode] {
			return "F\(number)"
		}
		if let special = ClickShortcut.specialKeys[keyCode] {
			return special.name
		}
		return ClickShortcut.character(for: keyCode)?.uppercased() ?? "Key \(keyCode)"
	}

	/// Shows the shortcut on `item`: as its key equivalent when the menu can show the key, otherwise after its title.
	func show(in item: NSMenuItem) {
		var equivalent: String?
		if let number = ClickShortcut.functionKeys[keyCode] {
			equivalent = ClickShortcut.string(NSF1FunctionKey + number - 1)
		} else if let special = ClickShortcut.specialKeys[keyCode] {
			equivalent = special.equivalent.flatMap(ClickShortcut.string)
		} else {
			equivalent = ClickShortcut.character(for: keyCode)?.lowercased()
		}
		guard let key = equivalent, !key.isEmpty else {
			item.title += " (\(name))"
			return
		}
		var mask: NSEvent.ModifierFlags = []
		if command { mask.insert(.command) }
		if option { mask.insert(.option) }
		if control { mask.insert(.control) }
		if shift { mask.insert(.shift) }
		item.keyEquivalent = key
		item.keyEquivalentModifierMask = mask
	}

	private static func string(_ code: Int) -> String? {
		return UnicodeScalar(code).map { String(Character($0)) }
	}

	/// What the key types without modifiers in the current keyboard layout.
	private static func character(for keyCode: Int) -> String? {
		guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
			let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
		let layout = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
		var deadKeyState: UInt32 = 0
		var length = 0
		var characters = [UniChar](repeating: 0, count: 4)
		let status = layout.withUnsafeBytes { bytes -> OSStatus in
			guard let base = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return OSStatus(paramErr) }
			return UCKeyTranslate(base, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, characters.count, &length, &characters)
		}
		guard status == noErr, length > 0 else { return nil }
		let text = String(utf16CodeUnits: characters, count: length).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
		return text.isEmpty ? nil : text
	}
}
