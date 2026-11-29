//
//  MouseCommands.swift
//  Virtual Extended Keyboard
//
//  Virtual Extended Keyboard Mouse: keyboard commands that click, move and locate the mouse pointer.
//

import Cocoa
import Carbon

/// Virtual Extended Keyboard Mouse. Control+Escape or Enable Mouse in the menu bar menu turns it on and off; the other commands work only while it is on.
///
/// The event tap calls `handle(_:_:)` on the main thread for every key down and key up. A matching key down is swallowed and its command runs on the next main run loop pass, so the tap callback returns quickly. The key up of a swallowed key is swallowed too.
final class MouseCommands {
	static let shared = MouseCommands()

	private enum Key {
		static let grave: Int64 = 50
		static let escape: Int64 = 53
		static let c: Int64 = 8
		static let m: Int64 = 46
		static let left: Int64 = 123
		static let right: Int64 = 124
		static let down: Int64 = 125
		static let up: Int64 = 126
	}

	private static let modifierMask: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
	private static let commandOptionShift: CGEventFlags = [.maskCommand, .maskAlternate, .maskShift]
	/// How far the arrow commands move the pointer, in points.
	private static let nudge: CGFloat = 10
	private static let enabledKey = "mouseCommandsEnabled"

	/// Modifier+grave clicks, keyed by the modifiers' raw value. The names are spoken before the click.
	private static let clickNames: [UInt64: String] = {
		let names: [(CGEventFlags, String)] = [
			([.maskShift], "Shift-Click"),
			([.maskAlternate], "Option-Click"),
			([.maskAlternate, .maskShift], "Option+Shift-Click"),
			([.maskCommand], "Command-Click"),
			([.maskCommand, .maskShift], "Command+Shift-Click"),
			([.maskCommand, .maskAlternate], "Command+Option-Click"),
			([.maskCommand, .maskAlternate, .maskShift], "Command+Option+Shift-Click"),
			([.maskCommand, .maskControl], "Command+Control-Click"),
			([.maskCommand, .maskControl, .maskShift], "Command+Control+Shift-Click"),
			([.maskCommand, .maskAlternate, .maskControl], "Command+Option+Control-Click"),
			([.maskCommand, .maskAlternate, .maskControl, .maskShift], "Command+Option+Control+Shift-Click"),
			([.maskControl], "Control-Click"),
			([.maskControl, .maskShift], "Control+Shift-Click"),
			([.maskControl, .maskAlternate], "Control+Option-Click"),
			([.maskControl, .maskAlternate, .maskShift], "Control+Option+Shift-Click"),
		]
		var table = [UInt64: String]()
		for (flags, name) in names {
			table[flags.rawValue] = name
		}
		return table
	}()

	/// Saved across launches. Off by default.
	var isEnabled: Bool {
		get { return UserDefaults.standard.bool(forKey: MouseCommands.enabledKey) }
		set { UserDefaults.standard.set(newValue, forKey: MouseCommands.enabledKey) }
	}

	private var swallowedKeys = Set<Int64>()
	/// The saved click performed last, for Relocate to Pointer in the click menu and Select Last Performed in Manage Clicks. Forgotten when the app quits.
	var lastClickID: UUID?
	private var dialogOpen = false
	/// Apple events to VoiceOver wait for its reply, so they are sent off the main thread, one at a time to keep speech in order.
	private let speechQueue = DispatchQueue(label: "com.chikim.Virtual-Extended-Keyboard.speech")
	/// Set while a click editor waits for a shortcut. Gets the next key down, which no app or command sees, or nil when this app is no longer active.
	var shortcutRecorder: (((keyCode: Int64, flags: CGEventFlags)?) -> Void)?

	/// Returns true when the event belongs to a mouse command and must not reach apps.
	func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
		let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
		if type == .keyUp {
			return swallowedKeys.remove(keyCode) != nil
		}
		if type == .keyDown, let recorder = shortcutRecorder, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
			shortcutRecorder = nil
			if NSApp.isActive {
				swallowedKeys.insert(keyCode)
				let flags = event.flags
				RunLoop.main.perform(inModes: [.common, .modalPanel]) { recorder((keyCode, flags)) }
				return true
			}
			RunLoop.main.perform(inModes: [.common, .modalPanel]) { recorder(nil) }
		}
		guard type == .keyDown, let command = command(for: keyCode, flags: event.flags) else {
			return false
		}
		swallowedKeys.insert(keyCode)
		// Auto-repeat is swallowed but does not run the command again.
		if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
			// Not DispatchQueue.main: the coordinates dialog runs a modal loop, and Control+Escape must still work while it is open.
			RunLoop.main.perform(inModes: [.common, .modalPanel], block: command)
		}
		return true
	}

	/// Control+Escape. Speaks the new state.
	func toggle() {
		isEnabled = !isEnabled
		say(isEnabled ? "Mouse On" : "Mouse Off")
	}

	private func command(for keyCode: Int64, flags: CGEventFlags) -> (() -> Void)? {
		let modifiers = flags.intersection(MouseCommands.modifierMask)
		// Arrow keys always carry the fn flag. Other keys with fn belong to the numpad and function key mapping.
		let isArrow = (Key.left...Key.up).contains(keyCode)
		// Function keys carry fn too, and saved click shortcuts can use them.
		let shortcut = isEnabled && !dialogOpen ? ClickShortcut(keyCode: keyCode, flags: flags) : nil
		if flags.contains(.maskSecondaryFn) && !isArrow {
			return shortcut.flatMap(shortcutCommand)
		}
		if keyCode == Key.escape && modifiers == .maskControl {
			return { self.toggle() }
		}
		guard isEnabled, !dialogOpen else {
			return nil
		}
		if keyCode == Key.grave, let name = MouseCommands.clickNames[modifiers.rawValue] {
			return { self.click(name, modifiers: modifiers) }
		}
		if modifiers == MouseCommands.commandOptionShift {
			switch keyCode {
			case Key.m: return { self.showCommandMenu() }
			case Key.c: return { self.showClickMenu() }
			case Key.left: return { self.nudge(dx: -MouseCommands.nudge, dy: 0, "Left") }
			case Key.right: return { self.nudge(dx: MouseCommands.nudge, dy: 0, "Right") }
			case Key.up: return { self.nudge(dx: 0, dy: -MouseCommands.nudge, "Up") }
			case Key.down: return { self.nudge(dx: 0, dy: MouseCommands.nudge, "Down") }
			default: break
			}
		}
		return shortcut.flatMap(shortcutCommand)
	}

	/// Runs the saved click with `shortcut` for the front app and window. When no click with it matches them, the key goes on to the app as usual.
	private func shortcutCommand(_ shortcut: ClickShortcut) -> (() -> Void)? {
		guard ClickStore.shortcuts.contains(shortcut), let app = NSWorkspace.shared.frontmostApplication else { return nil }
		let appName = app.localizedName ?? ""
		var window: FrontWindow?
		guard let click = ClickStore.click(for: shortcut, appName: appName, window: {
			window = self.frontWindow()
			return window
		}) else { return nil }
		return {
			// The window is looked up again only if the check did not need it.
			self.run(click, appName: appName, window: window ?? self.frontWindow())
		}
	}

	// MARK: Commands

	/// Clicks at the pointer with `modifiers` held, but only inside the front window, so a stray pointer does not click another app.
	private func click(_ name: String, modifiers: CGEventFlags) {
		guard let window = frontWindowOrSay() else { return }
		let point = mouseLocation()
		let frame = window.frame
		guard point.x > frame.minX && point.x < frame.maxX && point.y > frame.minY && point.y < frame.maxY else {
			say("Object is outside the window, \(window.title)")
			return
		}
		say(name)
		postClick(at: point, modifiers: modifiers)
	}

	/// Copies `point` as "x,y" to the clipboard and speaks it, in whole points, relative to the top left of the screen, or of `window` when one is given.
	private func copyCoordinates(of point: CGPoint, relativeTo window: FrontWindow?) {
		var x = Int(floor(point.x))
		var y = Int(floor(point.y))
		if let window = window {
			x -= Int(window.frame.minX)
			y -= Int(window.frame.minY)
		}
		let pasteboard = NSPasteboard.general
		pasteboard.clearContents()
		pasteboard.setString("\(x),\(y)", forType: .string)
		say("\(x), \(y)")
	}

	private func moveToWindowCenter(_ window: FrontWindow) {
		moveMouse(to: CGPoint(x: window.frame.midX, y: window.frame.midY))
		say("Mouse moved to center of current window.")
	}

	private func nudge(dx: CGFloat, dy: CGFloat, _ direction: String) {
		let point = mouseLocation()
		moveMouse(to: CGPoint(x: point.x + dx, y: point.y + dy))
		say(direction)
	}

	/// Moves the pointer to "x,y" from the clipboard: relative to the top left of `window`, or of the main screen when `window` is nil.
	private func moveToClipboardCoordinates(relativeTo window: FrontWindow?) {
		guard let offset = parseCoordinates(NSPasteboard.general.string(forType: .string) ?? "") else {
			say("No coordinates on the clipboard.")
			return
		}
		moveMouse(to: CGPoint(x: (window?.frame.minX ?? 0) + offset.x, y: (window?.frame.minY ?? 0) + offset.y))
	}

	/// Asks for "x,y" and moves the pointer there: relative to the top left of the front window, or of the main screen when the user checks Use screen coordinates.
	private func askAndMoveToCoordinates(_ window: FrontWindow?, returningTo previousApp: NSRunningApplication?) {
		let alert = NSAlert()
		alert.messageText = "Enter coordinates from the top left, separated by a comma."
		alert.informativeText = "Coordinates are from the top left of the window, or of the main screen with screen coordinates."
		alert.addButton(withTitle: "OK")
		alert.addButton(withTitle: "Cancel")
		let field = NSTextField(frame: NSRect(x: 0, y: 30, width: 200, height: 24))
		field.stringValue = "0,0"
		field.setAccessibilityLabel("Coordinates")
		let usesScreen = NSButton(checkboxWithTitle: "Use screen coordinates", target: nil, action: nil)
		usesScreen.frame.origin = .zero
		// Without a front window, only screen coordinates can work.
		if window == nil {
			usesScreen.state = .on
			usesScreen.isEnabled = false
		}
		let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 54))
		accessory.addSubview(field)
		accessory.addSubview(usesScreen)
		alert.accessoryView = accessory
		alert.window.initialFirstResponder = field
		let response = runDialog(alert)
		previousApp?.activate(options: [])
		guard response == .alertFirstButtonReturn else { return }
		guard let offset = parseCoordinates(field.stringValue) else {
			say("Invalid coordinates.")
			return
		}
		let origin = usesScreen.state == .on ? .zero : window?.frame.origin ?? .zero
		let target = CGPoint(x: origin.x + offset.x, y: origin.y + offset.y)
		// Gives the previous app time to come back to front.
		DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) {
			self.moveMouse(to: target)
		}
	}

	/// Opens a menu of the window and coordinate commands at the pointer. The menu makes this app active, so the front app and its window are recorded before it opens, and that app is brought back before the chosen command runs.
	private func showCommandMenu() {
		let previousApp = NSWorkspace.shared.frontmostApplication
		let window = frontWindow()
		// The pointer can move while the menu is open, for example when VoiceOver moves it with its cursor, so it is put back afterwards and the copy commands use this position.
		let pointer = mouseLocation()
		/// Runs `command` on the recorded window, or says there is none.
		func onWindow(_ command: @escaping (FrontWindow) -> Void) -> () -> Void {
			return {
				if let window = window {
					command(window)
				} else {
					self.say("No window.")
				}
			}
		}
		let choices = [
			MenuChoice("Copy Screen Coordinates") { self.copyCoordinates(of: pointer, relativeTo: nil) },
			MenuChoice("Copy Window Coordinates", run: onWindow { self.copyCoordinates(of: pointer, relativeTo: $0) }),
			MenuChoice("Move to Window Center", run: onWindow { self.moveToWindowCenter($0) }),
			MenuChoice("Move to Coordinates…") { self.askAndMoveToCoordinates(window, returningTo: previousApp) },
			MenuChoice("Move to Clipboard Window Coordinates", run: onWindow { self.moveToClipboardCoordinates(relativeTo: $0) }),
			MenuChoice("Move to Clipboard Screen Coordinates") { self.moveToClipboardCoordinates(relativeTo: nil) },
			MenuChoice("Zoom Window", run: onWindow { self.zoomWindow($0) }),
		]
		let menu = NSMenu()
		for choice in choices {
			menu.addItem(choice.item())
		}
		popUp(menu, choices: choices, previousApp: previousApp, pointer: pointer)
	}

	/// Shows `menu`, whose items come from `choices`, at the pointer. When the menu closes, brings `previousApp` back to front, puts the pointer back at `pointer` and runs the chosen item.
	func popUp(_ menu: NSMenu, choices: [MenuChoice], previousApp: NSRunningApplication?, pointer: CGPoint) {
		var chosen: MenuChoice?
		for choice in choices {
			choice.onChoose = { [unowned choice] in chosen = choice }
		}
		dialogOpen = true
		NSApp.activate(ignoringOtherApps: true)
		// Returns when the menu closes. The item's action has been sent by then. Menu items hold their targets weakly, so the choices are kept alive until then.
		withExtendedLifetime(choices) {
			_ = menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
		}
		dialogOpen = false
		previousApp?.activate(options: [])
		// Gives the previous app time to come back to front.
		DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200)) {
			self.moveMouse(to: pointer)
			chosen?.run()
		}
	}

	/// Runs `alert` as a modal dialog in front of other apps. Mouse commands other than Control+Escape are off while it is open.
	func runDialog(_ alert: NSAlert) -> NSApplication.ModalResponse {
		dialogOpen = true
		defer { dialogOpen = false }
		NSApp.activate(ignoringOtherApps: true)
		// macOS sometimes refuses the first activation, for example while the command's modifier keys are still down. Then the dialog opens without keyboard focus, so try again once it is up.
		let retry = Timer(timeInterval: 0.3, repeats: false) { _ in
			if !NSApp.isActive {
				NSApp.activate(ignoringOtherApps: true)
				alert.window.makeKeyAndOrderFront(nil)
			}
		}
		RunLoop.main.add(retry, forMode: .modalPanel)
		let response = alert.runModal()
		retry.invalidate()
		return response
	}

	/// Fills the visible area (without menu bar and Dock) of the screen that holds the front window.
	private func zoomWindow(_ window: FrontWindow) {
		guard let primary = NSScreen.screens.first else { return }
		let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
		let primaryHeight = primary.frame.height
		let screen = NSScreen.screens.first { globalRect($0.frame, primaryHeight: primaryHeight).contains(center) } ?? primary
		let visible = globalRect(screen.visibleFrame, primaryHeight: primaryHeight)
		var origin = visible.origin
		var size = visible.size
		guard let positionValue = AXValueCreate(.cgPoint, &origin), let sizeValue = AXValueCreate(.cgSize, &size) else { return }
		AXUIElementSetAttributeValue(window.element, kAXPositionAttribute as CFString, positionValue)
		// A size set right after a move is applied to the window's old position, which undoes the move and clips the size at the screen edge. Wait for the move to land first.
		DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200)) {
			AXUIElementSetAttributeValue(window.element, kAXSizeAttribute as CFString, sizeValue)
			self.say("Zoomed \(window.title)")
		}
	}

	/// A command menu item. Menu items need an Objective-C target, which this class is not.
	final class MenuChoice: NSObject {
		let title: String
		let run: () -> Void
		var onChoose: (() -> Void)?

		init(_ title: String, run: @escaping () -> Void) {
			self.title = title
			self.run = run
		}

		func item() -> NSMenuItem {
			let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
			item.target = self
			return item
		}

		@objc func choose(_ sender: NSMenuItem) {
			onChoose?()
		}
	}

	// MARK: Front window

	final class FrontWindow: ClickWindow {
		let element: AXUIElement
		/// In global coordinates with the origin at the top left of the primary screen, as mouse events use.
		let frame: CGRect
		let title: String
		/// Read on first use, then kept, so the click menu and its shortcuts search the window once.
		private(set) lazy var texts: [String] = FrontWindow.readTexts(of: element)

		init(element: AXUIElement, frame: CGRect, title: String) {
			self.element = element
			self.frame = frame
			self.title = title
		}

		/// Gives up on a window larger or slower than this; its remaining text is not searched. A Surge XT window in Logic has about 430 elements and takes about 40 ms.
		static let textSearchLimit = (elements: 5000, seconds: 0.3)

		/// The title, description and value of every element in the window, nearest first. Searches breadth first, so the window's own labels are read before a time-out.
		private static func readTexts(of window: AXUIElement) -> [String] {
			let deadline = Date().addingTimeInterval(textSearchLimit.seconds)
			var texts = [String]()
			var queue = [window]
			var index = 0
			while index < queue.count && index < textSearchLimit.elements && Date() < deadline {
				let element = queue[index]
				index += 1
				// Runs on the main thread with the event tap, so one unresponsive element must not hold it long.
				AXUIElementSetMessagingTimeout(element, 0.1)
				for name in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
					var value: CFTypeRef?
					if AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success, let text = value as? String, !text.isEmpty {
						texts.append(text)
					}
				}
				var children: CFTypeRef?
				if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success, let children = children as? [AXUIElement] {
					queue.append(contentsOf: children)
				}
			}
			return texts
		}
	}

	/// The front app's focused window, or its first window. Speaks when there is none.
	private func frontWindowOrSay() -> FrontWindow? {
		if let window = frontWindow() {
			return window
		}
		say("No window.")
		return nil
	}

	func frontWindow() -> FrontWindow? {
		guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
		let appElement = AXUIElementCreateApplication(app.processIdentifier)
		// This runs on the main thread, which also runs the event tap. A busy app must not hold it for the default 6 seconds, or macOS disables the tap.
		AXUIElementSetMessagingTimeout(appElement, 0.5)
		// The focused window comes first: a floating window, such as a Pro Tools plug-in, heads the window list even while the user works in another window.
		// Tooltips are in the list too, so only real windows count.
		var window: AXUIElement?
		if let focused = copyAttribute(appElement, kAXFocusedWindowAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() {
			window = (focused as! AXUIElement)
		} else if let windows = copyAttribute(appElement, kAXWindowsAttribute) as? [AXUIElement] {
			window = windows.first { copyAttribute($0, kAXRoleAttribute) as? String == kAXWindowRole }
		}
		guard let element = window,
			let position = pointAttribute(element, kAXPositionAttribute),
			let size = sizeAttribute(element, kAXSizeAttribute) else {
			return nil
		}
		let title = copyAttribute(element, kAXTitleAttribute) as? String ?? ""
		return FrontWindow(element: element, frame: CGRect(origin: position, size: size), title: title)
	}

	private func copyAttribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
		var value: CFTypeRef?
		guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
		return value
	}

	private func axValue(_ element: AXUIElement, _ name: String) -> AXValue? {
		guard let value = copyAttribute(element, name), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
		return (value as! AXValue)
	}

	private func pointAttribute(_ element: AXUIElement, _ name: String) -> CGPoint? {
		var point = CGPoint.zero
		guard let value = axValue(element, name), AXValueGetValue(value, .cgPoint, &point) else { return nil }
		return point
	}

	private func sizeAttribute(_ element: AXUIElement, _ name: String) -> CGSize? {
		var size = CGSize.zero
		guard let value = axValue(element, name), AXValueGetValue(value, .cgSize, &size) else { return nil }
		return size
	}

	/// Converts a Cocoa screen rectangle (origin at the bottom left of the primary screen) to global coordinates (origin at its top left).
	private func globalRect(_ rect: NSRect, primaryHeight: CGFloat) -> CGRect {
		return CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
	}

	// MARK: Mouse

	func mouseLocation() -> CGPoint {
		return CGEvent(source: nil)?.location ?? .zero
	}

	func moveMouse(to point: CGPoint) {
		postMouse(.mouseMoved, at: point, flags: [])
	}

	/// A left click with `modifiers` held.
	func postClick(at point: CGPoint, modifiers: CGEventFlags) {
		postMouse(.leftMouseDown, at: point, flags: modifiers)
		// Some apps miss a button up that follows the button down at once.
		DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(10)) {
			self.postMouse(.leftMouseUp, at: point, flags: modifiers)
		}
	}

	private func postMouse(_ type: CGEventType, at point: CGPoint, flags: CGEventFlags) {
		guard let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: point, mouseButton: .left) else {
			NSLog("Virtual Extended Keyboard Mouse could not make a mouse event")
			return
		}
		event.flags = flags
		if type == .leftMouseDown || type == .leftMouseUp {
			event.setIntegerValueField(.mouseEventClickState, value: 1)
		}
		event.post(tap: .cghidEventTap)
	}

	/// "x,y" with optional spaces. Fractions are cut off.
	private func parseCoordinates(_ text: String) -> CGPoint? {
		let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
		guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) else { return nil }
		return CGPoint(x: x.rounded(.towardZero), y: y.rounded(.towardZero))
	}

	// MARK: Speech

	/// Speaks through VoiceOver with its `output` Apple event, the same as `Application("VoiceOver").output(...)` in JavaScript for Automation. Does nothing when VoiceOver is not running.
	/// Also used by the Permissions menu, so its answers queue behind any speech in progress.
	func say(_ text: String) {
		speechQueue.async {
			guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.VoiceOver").first != nil else { return }
			let target = Permissions.voiceOverTarget()
			// The first time, macOS asks the user whether this app may control VoiceOver. Wait for the answer here: a send that times out while the prompt is up withdraws the prompt.
			let permission = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true)
			guard permission == noErr else {
				NSLog("Virtual Extended Keyboard Mouse may not control VoiceOver (error %d). Allow it in System Settings > Privacy & Security > Automation.", permission)
				return
			}
			let event = NSAppleEventDescriptor(eventClass: Permissions.fourCharCode("VOAS"), eventID: Permissions.fourCharCode("outp"), targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
			event.setParam(NSAppleEventDescriptor(string: text), forKeyword: keyDirectObject)
			do {
				_ = try event.sendEvent(options: [.waitForReply], timeout: 2)
			} catch {
				NSLog("Virtual Extended Keyboard Mouse could not speak \"\(text)\" through VoiceOver: \(error)")
			}
		}
	}
}
