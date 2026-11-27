//
//  ClickEditor.swift
//  Virtual Extended Keyboard
//
//  The fields of a saved click, and the New Click dialog that shows them.
//

import Cocoa

/// The fields of a saved click. Used by the New Click dialog and by the editor in the Manage Clicks window.
final class ClickForm: NSObject, NSTextFieldDelegate {
	let name = ClickForm.field("Click Name")
	private let app = ClickForm.field("Application name contains")
	private let appIsRegex = NSButton(checkboxWithTitle: "Application is a regular expression", target: nil, action: nil)
	private let window = ClickForm.field("Window name contains")
	private let windowIsRegex = NSButton(checkboxWithTitle: "Window is a regular expression", target: nil, action: nil)
	private let usesScreenCoordinates = NSButton(checkboxWithTitle: "Use screen coordinates", target: nil, action: nil)
	private let x = ClickForm.field("X")
	private let y = ClickForm.field("Y")
	private let command = NSButton(checkboxWithTitle: "Command", target: nil, action: nil)
	private let option = NSButton(checkboxWithTitle: "Option", target: nil, action: nil)
	private let control = NSButton(checkboxWithTitle: "Control", target: nil, action: nil)
	private let shift = NSButton(checkboxWithTitle: "Shift", target: nil, action: nil)
	private var checkboxes: [NSButton] { return [appIsRegex, windowIsRegex, usesScreenCoordinates, command, option, control, shift] }

	/// The window the click was made in. Turning screen coordinates on or off converts X and Y with it.
	var windowFrame: CGRect?
	/// Called after each change the user makes.
	var onChange: (() -> Void)?
	private(set) lazy var view: NSView = makeView()

	override init() {
		super.init()
		for field in [name, app, window, x, y] {
			field.delegate = self
		}
		for checkbox in checkboxes {
			checkbox.target = self
			checkbox.action = #selector(checkboxChanged(_:))
		}
	}

	private static func field(_ label: String) -> NSTextField {
		let field = NSTextField(string: "")
		field.setAccessibilityLabel(label)
		field.widthAnchor.constraint(greaterThanOrEqualToConstant: 240).isActive = true
		return field
	}

	private static func label(_ text: String) -> NSTextField {
		let label = NSTextField(labelWithString: text)
		// The fields carry the same text as their accessibility label, so VoiceOver need not read the label on its own.
		label.setAccessibilityElement(false)
		return label
	}

	private func makeView() -> NSView {
		let modifiers = NSStackView(views: [command, option, control, shift])
		let empty = { NSGridCell.emptyContentView }
		let grid = NSGridView(views: [
			[ClickForm.label("Click Name:"), name],
			[ClickForm.label("Application name contains:"), app],
			[empty(), appIsRegex],
			[ClickForm.label("Window name contains:"), window],
			[empty(), windowIsRegex],
			[empty(), usesScreenCoordinates],
			[ClickForm.label("X:"), x],
			[ClickForm.label("Y:"), y],
			[ClickForm.label("Modifiers:"), modifiers],
		])
		grid.column(at: 0).xPlacement = .trailing
		grid.rowAlignment = .firstBaseline
		grid.frame.size = grid.fittingSize
		return grid
	}

	func load(_ click: SavedClick) {
		name.stringValue = click.name
		app.stringValue = click.app
		appIsRegex.state = click.appIsRegex ? .on : .off
		window.stringValue = click.window
		windowIsRegex.state = click.windowIsRegex ? .on : .off
		usesScreenCoordinates.state = click.usesScreenCoordinates ? .on : .off
		x.stringValue = String(click.x)
		y.stringValue = String(click.y)
		command.state = click.command ? .on : .off
		option.state = click.option ? .on : .off
		control.state = click.control ? .on : .off
		shift.state = click.shift ? .on : .off
	}

	/// Copies the fields into `click`. Returns what is wrong, if anything; then `click` must not be saved.
	func read(into click: inout SavedClick) -> String? {
		let trim = { (field: NSTextField) in field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
		click.name = trim(name)
		click.app = trim(app)
		click.appIsRegex = appIsRegex.state == .on
		click.window = trim(window)
		click.windowIsRegex = windowIsRegex.state == .on
		click.usesScreenCoordinates = usesScreenCoordinates.state == .on
		click.command = command.state == .on
		click.option = option.state == .on
		click.control = control.state == .on
		click.shift = shift.state == .on
		if click.name.isEmpty {
			return "Enter a click name."
		}
		if click.appIsRegex && (try? NSRegularExpression(pattern: click.app)) == nil {
			return "Application is not a valid regular expression."
		}
		if click.windowIsRegex && (try? NSRegularExpression(pattern: click.window)) == nil {
			return "Window is not a valid regular expression."
		}
		guard let x = Int(trim(x)), let y = Int(trim(y)) else {
			return "X and Y must be whole numbers."
		}
		click.x = x
		click.y = y
		return nil
	}

	func controlTextDidChange(_ notification: Notification) {
		onChange?()
	}

	@objc private func checkboxChanged(_ sender: NSButton) {
		if sender === usesScreenCoordinates {
			convertCoordinates()
		}
		onChange?()
	}

	/// Keeps X and Y pointing at the same spot when the user switches between window and screen coordinates.
	private func convertCoordinates() {
		guard let frame = windowFrame, let oldX = Int(x.stringValue), let oldY = Int(y.stringValue) else { return }
		let sign = usesScreenCoordinates.state == .on ? 1 : -1
		x.stringValue = String(oldX + sign * Int(frame.minX))
		y.stringValue = String(oldY + sign * Int(frame.minY))
	}
}

/// The New Click dialog, with Save and Cancel.
enum ClickEditor {
	/// Shows the dialog until the user saves valid values or cancels. Returns the saved click, or nil after Cancel.
	static func run(_ click: SavedClick, title: String, windowFrame: CGRect? = nil) -> SavedClick? {
		let form = ClickForm()
		form.windowFrame = windowFrame
		form.load(click)
		var click = click
		var problem: String?
		while true {
			let alert = NSAlert()
			alert.messageText = problem ?? title
			alert.informativeText = "Leave Application and Window blank for a click that works everywhere. X and Y start where the pointer is, in points from the top left of the window, or of the main screen with screen coordinates. Checking or unchecking Use screen coordinates fills them in for the same spot."
			alert.addButton(withTitle: "Save")
			alert.addButton(withTitle: "Cancel")
			alert.accessoryView = form.view
			alert.window.initialFirstResponder = form.name
			if let problem = problem {
				MouseCommands.shared.say(problem)
			}
			guard MouseCommands.shared.runDialog(alert) == .alertFirstButtonReturn else { return nil }
			problem = form.read(into: &click)
			if problem != nil {
				continue
			}
			if let duplicate = ClickStore.duplicate(of: click) {
				guard confirmReplace(duplicate) else { continue }
				ClickStore.delete(duplicate.id)
			}
			ClickStore.save(click)
			return click
		}
	}

	private static func confirmReplace(_ duplicate: SavedClick) -> Bool {
		let alert = NSAlert()
		alert.messageText = "A click named \(duplicate.name) already exists for this application and window. Replace it?"
		alert.addButton(withTitle: "Replace")
		alert.addButton(withTitle: "Cancel")
		return MouseCommands.shared.runDialog(alert) == .alertFirstButtonReturn
	}
}
