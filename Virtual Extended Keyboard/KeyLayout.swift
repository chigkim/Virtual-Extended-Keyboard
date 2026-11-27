//
//  KeyLayout.swift
//  Virtual Extended Keyboard
//
//  Which keys Fn turns into numpad, function and Escape keys. Key codes are key positions, so the layout is the same with any keyboard language.
//

import Foundation

enum KeyLayout {
	/// Touch Bar Macs have no physical function keys, and the 2016–2019 models no physical Escape, so this layout adds them along with a numpad on U-I-O, J-K-L and M.
	case touchBar
	/// Macs with physical function keys get only a numpad, on the number row, so the other Fn (Globe) shortcuts of macOS keep working.
	case standard

	/// Chosen once at launch: only Touch Bar Macs run TouchBarServer.
	static let current: KeyLayout = isProcessRunning("TouchBarServer") ? .touchBar : .standard

	/// Fn+key code -> new key code.
	var map: [Int64: Int64] {
		switch self {
		case .touchBar:
			return KeyLayout.shared.merging([
				50: 53, // ` -> Escape
				18: 122, 19: 120, 20: 99, 21: 118, // 1 2 3 4 -> F1 F2 F3 F4
				12: 96, 13: 97, 14: 98, 15: 100, // Q W E R -> F5 F6 F7 F8
				0: 101, 1: 109, 2: 103, 3: 111, // A S D F -> F9 F10 F11 F12
				6: 106, 7: 64, 8: 79, 9: 80, // Z X C V -> F16 F17 F18 F19
				38: 83, 40: 84, 37: 85, // J K L -> keypad 1 2 3
				32: 86, 34: 87, 31: 88, // U I O -> keypad 4 5 6
				26: 89, 28: 91, 25: 92, // 7 8 9 -> keypad 7 8 9
				46: 82, // M -> keypad 0
			]) { shared, _ in shared }
		case .standard:
			return KeyLayout.shared.merging([
				18: 83, 19: 84, 20: 85, // 1 2 3 -> keypad 1 2 3
				21: 86, 23: 87, 22: 88, // 4 5 6 -> keypad 4 5 6
				26: 89, 28: 91, 25: 92, // 7 8 9 -> keypad 7 8 9
				29: 82, // 0 -> keypad 0
			]) { shared, _ in shared }
		}
	}

	/// The keypad symbols, the same in both layouts.
	private static let shared: [Int64: Int64] = [
		27: 78, // - -> keypad -
		24: 69, // = -> keypad +
		44: 75, // / -> keypad /
		43: 67, // , -> keypad *
		47: 65, // . -> keypad decimal
		41: 81, // ; -> keypad =
		36: 76, // Return -> keypad Enter
		39: 71, // ' -> keypad Clear
	]

	/// Function keys need Fn to stay set; every other mapped key has it removed.
	static let functionKeys: Set<Int64> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 106, 64, 79, 80]

	private static func isProcessRunning(_ name: String) -> Bool {
		let count = proc_listallpids(nil, 0)
		guard count > 0 else { return false }
		var pids = [pid_t](repeating: 0, count: Int(count) * 2)
		let found = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
		var buffer = [CChar](repeating: 0, count: 256)
		for pid in pids.prefix(Int(max(found, 0))) where pid > 0 {
			if proc_name(pid, &buffer, UInt32(buffer.count)) > 0 && String(cString: buffer) == name {
				return true
			}
		}
		return false
	}
}
