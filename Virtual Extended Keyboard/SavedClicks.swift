//
//  SavedClicks.swift
//  Virtual Extended Keyboard
//
//  Clicks the user saves with a name, a position and the app and window they belong to.
//

import Cocoa

/// What a saved click checks about the front window.
protocol ClickWindow: AnyObject {
	var title: String { get }
	/// The text of the window's elements, such as labels, buttons and field values. Read only when a click needs it, because it takes many Accessibility calls.
	var texts: [String] { get }
}

/// A click the user saved: where to click, with which modifiers, and in which app and window.
struct SavedClick: Codable, Equatable {
	var id = UUID()
	var name = ""
	/// Blank matches any app. Otherwise the front app's name must contain it, or match it as a regular expression.
	var app = ""
	var appIsRegex = false
	/// Blank matches any window. Otherwise the front window's title must contain it, or match it as a regular expression.
	var window = ""
	var windowIsRegex = false
	/// Blank matches any window. Otherwise one of the texts in the front window must contain it, or match it as a regular expression. Tells apart windows with the same title, such as two plug-ins on one track.
	var windowText = ""
	var windowTextIsRegex = false
	/// Points from the top left of the main screen. Otherwise points from the top left of the front window.
	var usesScreenCoordinates = false
	var x = 0
	var y = 0
	var command = false
	var option = false
	var control = false
	var shift = false
	/// Runs the click when the front app and window match. Missing in clicks saved before shortcuts existed.
	var shortcut: ClickShortcut?

	var modifiers: CGEventFlags {
		var flags: CGEventFlags = []
		if command { flags.insert(.maskCommand) }
		if option { flags.insert(.maskAlternate) }
		if control { flags.insert(.maskControl) }
		if shift { flags.insert(.maskShift) }
		return flags
	}

	/// "Command+Shift", or "None".
	var modifierNames: String {
		let names = [(command, "Command"), (option, "Option"), (control, "Control"), (shift, "Shift")].filter { $0.0 }.map { $0.1 }
		return names.isEmpty ? "None" : names.joined(separator: "+")
	}

	func matchesApp(_ appName: String) -> Bool {
		return SavedClick.matches(app, isRegex: appIsRegex, appName)
	}

	/// True when the click checks the window's title or text, rather than working in any window.
	var isForWindow: Bool {
		return !window.isEmpty || !windowText.isEmpty
	}

	/// A click for a particular window never matches when there is no front window. The window's text is read only when the title matches.
	func matchesWindow(_ frontWindow: ClickWindow?) -> Bool {
		guard let frontWindow = frontWindow else { return !isForWindow }
		guard SavedClick.matches(window, isRegex: windowIsRegex, frontWindow.title) else { return false }
		return windowText.isEmpty || frontWindow.texts.contains { SavedClick.matches(windowText, isRegex: windowTextIsRegex, $0) }
	}

	/// "Inst 1", "Inst 1 with Compressor", or "Window with Compressor". Blank for a click that works in any window.
	var windowDescription: String {
		if windowText.isEmpty {
			return window
		}
		return "\(window.isEmpty ? "Window" : window) with \(windowText)"
	}

	/// Two clicks with the same name for the same app and window would be indistinguishable in the menu.
	func hasSameNameAndPlace(as other: SavedClick) -> Bool {
		return [name, app, window, windowText].map { $0.lowercased() } == [other.name, other.app, other.window, other.windowText].map { $0.lowercased() }
	}

	/// Case-insensitive, both as plain text and as a regular expression, which only has to match part of the text. A blank pattern matches anything.
	static func matches(_ pattern: String, isRegex: Bool, _ text: String) -> Bool {
		if pattern.isEmpty {
			return true
		}
		if isRegex {
			guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return false }
			return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
		}
		return text.range(of: pattern, options: .caseInsensitive) != nil
	}
}

extension SavedClick {
	/// Clicks saved or exported by earlier versions lack the fields added since, which then keep their defaults.
	init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		id = try c.decode(UUID.self, forKey: .id)
		name = try c.decode(String.self, forKey: .name)
		app = try c.decode(String.self, forKey: .app)
		appIsRegex = try c.decode(Bool.self, forKey: .appIsRegex)
		window = try c.decode(String.self, forKey: .window)
		windowIsRegex = try c.decode(Bool.self, forKey: .windowIsRegex)
		windowText = try c.decodeIfPresent(String.self, forKey: .windowText) ?? ""
		windowTextIsRegex = try c.decodeIfPresent(Bool.self, forKey: .windowTextIsRegex) ?? false
		usesScreenCoordinates = try c.decode(Bool.self, forKey: .usesScreenCoordinates)
		x = try c.decode(Int.self, forKey: .x)
		y = try c.decode(Int.self, forKey: .y)
		command = try c.decode(Bool.self, forKey: .command)
		option = try c.decode(Bool.self, forKey: .option)
		control = try c.decode(Bool.self, forKey: .control)
		shift = try c.decode(Bool.self, forKey: .shift)
		shortcut = try c.decodeIfPresent(ClickShortcut.self, forKey: .shortcut)
	}
}

/// The saved clicks, kept in the app's preferences.
enum ClickStore {
	static let didChange = Notification.Name("ClickStoreDidChange")
	private static let key = "savedClicks"
	private static var cachedShortcuts: Set<ClickShortcut>?

	/// Every shortcut in use. The event tap checks each key against it, so it is kept rather than decoded each time.
	static var shortcuts: Set<ClickShortcut> {
		if let shortcuts = cachedShortcuts {
			return shortcuts
		}
		let shortcuts = Set(clicks.compactMap { $0.shortcut })
		cachedShortcuts = shortcuts
		return shortcuts
	}

	/// Sorted by name.
	static var clicks: [SavedClick] {
		guard let data = UserDefaults.standard.data(forKey: key), let clicks = try? JSONDecoder().decode([SavedClick].self, from: data) else { return [] }
		return clicks.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
	}

	/// Adds the click, or replaces the saved click with the same id.
	static func save(_ click: SavedClick) {
		var all = clicks.filter { $0.id != click.id }
		all.append(click)
		write(all)
	}

	/// Another saved click with the same name for the same app and window.
	static func duplicate(of click: SavedClick) -> SavedClick? {
		return clicks.first { $0.id != click.id && $0.hasSameNameAndPlace(as: click) }
	}

	static func delete(_ id: UUID) {
		delete([id])
	}

	static func delete(_ ids: Set<UUID>) {
		write(clicks.filter { !ids.contains($0.id) })
	}

	/// Adds `clicks` in one change, after removing the saved clicks in `replacing`. A click with the id of a saved click replaces it.
	static func add(_ clicks: [SavedClick], replacing ids: Set<UUID>) {
		let newIDs = Set(clicks.map { $0.id })
		write(self.clicks.filter { !ids.contains($0.id) && !newIDs.contains($0.id) } + clicks)
	}

	private static func write(_ clicks: [SavedClick]) {
		guard let data = try? JSONEncoder().encode(clicks) else { return }
		UserDefaults.standard.set(data, forKey: key)
		cachedShortcuts = nil
		NotificationCenter.default.post(name: didChange, object: nil)
	}

	/// The clicks that can run in front of `appName` and `window`, as the click menu lists them.
	/// `here`: clicks for a window that matches, whether they name the app or not. `anyWindow`: clicks for this app with no window. `global`: clicks with neither.
	static func groups(appName: String, window: ClickWindow?) -> (here: [SavedClick], anyWindow: [SavedClick], global: [SavedClick]) {
		let all = clicks
		let here = all.filter { $0.isForWindow && $0.matchesApp(appName) && $0.matchesWindow(window) }
		let anyWindow = all.filter { !$0.app.isEmpty && !$0.isForWindow && $0.matchesApp(appName) }
		let global = all.filter { $0.app.isEmpty && !$0.isForWindow }
		return (here, anyWindow, global)
	}

	/// The click `shortcut` runs in front of `appName` and its window, picked in the click menu's order: a click for the window, then for any window of the app, then a global click.
	/// `window` is only asked for when a click for a particular window has the shortcut, because it needs Accessibility calls to the front app.
	static func click(for shortcut: ClickShortcut, appName: String, window: () -> ClickWindow?, in clicks: [SavedClick] = ClickStore.clicks) -> SavedClick? {
		let candidates = clicks.filter { $0.shortcut == shortcut && $0.matchesApp(appName) }
		let forWindow = candidates.filter { $0.isForWindow }
		if !forWindow.isEmpty {
			let frontWindow = window()
			if let click = forWindow.first(where: { $0.matchesWindow(frontWindow) }) {
				return click
			}
		}
		return candidates.first { !$0.app.isEmpty && !$0.isForWindow } ?? candidates.first { $0.app.isEmpty && !$0.isForWindow }
	}
}
