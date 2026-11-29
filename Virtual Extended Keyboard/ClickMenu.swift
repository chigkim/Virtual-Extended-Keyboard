//
//  ClickMenu.swift
//  Virtual Extended Keyboard
//
//  Command+Option+Shift+C lists the saved clicks for the front app and window, and offers New Click… to save a new click at the pointer.
//

import Cocoa

extension MouseCommands {
	/// Lists the clicks for the front window at the top, then the clicks for any window of the front app, then the global clicks, then New Click, Relocate to Pointer and Manage Clicks.
	func showClickMenu() {
		let previousApp = NSWorkspace.shared.frontmostApplication
		let appName = previousApp?.localizedName ?? ""
		let window = frontWindow()
		let pointer = mouseLocation()
		let groups = ClickStore.groups(appName: appName, window: window)
		let clicks = ClickStore.clicks
		var choices = [MenuChoice]()
		func clickItem(_ click: SavedClick) -> NSMenuItem {
			let choice = MenuChoice(click.name) { self.run(click, appName: appName, window: window) }
			choices.append(choice)
			let item = choice.item()
			// Only the click the shortcut would run here shows it. Another click with the same shortcut, for this window or app, comes first.
			if let shortcut = click.shortcut, ClickStore.click(for: shortcut, appName: appName, window: { window }, in: clicks)?.id == click.id {
				shortcut.show(in: item)
			}
			return item
		}
		func submenu(_ title: String, _ clicks: [SavedClick]) -> NSMenuItem {
			let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
			item.submenu = NSMenu(title: title)
			for click in clicks {
				item.submenu?.addItem(clickItem(click))
			}
			return item
		}
		let menu = NSMenu()
		for click in groups.here {
			menu.addItem(clickItem(click))
		}
		if !groups.anyWindow.isEmpty {
			menu.addItem(submenu("Any Window", groups.anyWindow))
		}
		if !groups.global.isEmpty {
			menu.addItem(submenu("Global", groups.global))
		}
		if !menu.items.isEmpty {
			menu.addItem(.separator())
		}
		let new = MenuChoice("New Click…") { self.newClick(app: previousApp, window: window, pointer: pointer) }
		choices.append(new)
		menu.addItem(new.item())
		if let id = lastClickID, let last = ClickStore.clicks.first(where: { $0.id == id }), last.matchesApp(appName), last.matchesWindow(window) {
			let relocate = MenuChoice("Relocate \(last.name) to Pointer…") { self.relocate(last, to: pointer, in: window, returningTo: previousApp) }
			choices.append(relocate)
			menu.addItem(relocate.item())
		}
		let manage = MenuChoice("Manage Clicks…") { ClickManagerWindow.shared.show() }
		choices.append(manage)
		menu.addItem(manage.item())
		popUp(menu, choices: choices, previousApp: previousApp, pointer: pointer)
	}

	/// Opens the New Click dialog filled in with `previousApp`, `window` and the pointer's position in it. They are recorded when the click menu opens, so the menu does not change them.
	func newClick(app previousApp: NSRunningApplication?, window: FrontWindow?, pointer: CGPoint) {
		var click = SavedClick()
		click.app = previousApp?.localizedName ?? ""
		if let window = window {
			click.window = window.title
			click.x = Int(floor(pointer.x - window.frame.minX))
			click.y = Int(floor(pointer.y - window.frame.minY))
		} else {
			click.usesScreenCoordinates = true
			click.x = Int(floor(pointer.x))
			click.y = Int(floor(pointer.y))
		}
		let saved = ClickEditor.run(click, title: "New Click", windowFrame: window?.frame)
		previousApp?.activate(options: [])
		if let saved = saved {
			say("Saved \(saved.name)")
		}
	}

	/// Clicks only when the front app and window are the ones the click is for, so it does not land in another app.
	func run(_ click: SavedClick, appName: String, window: FrontWindow?) {
		guard click.matchesApp(appName) else {
			say("\(click.name) is for \(click.app), not \(appName).")
			return
		}
		guard click.matchesWindow(window) else {
			if let window = window, SavedClick.matches(click.window, isRegex: click.windowIsRegex, window.title) {
				say("\(click.name) is for a window with \(click.windowText), not found in \(window.title).")
			} else {
				say("\(click.name) is for window \(click.windowDescription), not \(window?.title ?? "no window").")
			}
			return
		}
		let offset = CGPoint(x: click.x, y: click.y)
		let point: CGPoint
		if click.usesScreenCoordinates {
			point = offset
		} else {
			guard let window = window else {
				say("No window.")
				return
			}
			point = CGPoint(x: window.frame.minX + offset.x, y: window.frame.minY + offset.y)
			guard window.frame.contains(point) else {
				say("\(click.name) is outside the window, \(window.title)")
				return
			}
		}
		say(click.name)
		lastClickID = click.id
		postClick(at: point, modifiers: click.modifiers)
	}

	/// Asks, then moves `click` to `pointer`, measured the way the click already is: from the top left of the screen or of `window`.
	func relocate(_ click: SavedClick, to pointer: CGPoint, in window: FrontWindow?, returningTo previousApp: NSRunningApplication?) {
		var relocated = click
		if click.usesScreenCoordinates {
			relocated.x = Int(floor(pointer.x))
			relocated.y = Int(floor(pointer.y))
		} else {
			guard let window = window else {
				say("No window.")
				return
			}
			guard window.frame.contains(pointer) else {
				say("The pointer is outside the window, \(window.title)")
				return
			}
			relocated.x = Int(floor(pointer.x - window.frame.minX))
			relocated.y = Int(floor(pointer.y - window.frame.minY))
		}
		let alert = NSAlert()
		alert.messageText = "Relocate \(click.name) from \(click.x),\(click.y) to \(relocated.x),\(relocated.y)?"
		alert.informativeText = click.usesScreenCoordinates ? "Screen coordinates." : "Coordinates in the window \(window?.title ?? "")."
		alert.addButton(withTitle: "Relocate")
		alert.addButton(withTitle: "Cancel")
		let response = runDialog(alert)
		previousApp?.activate(options: [])
		guard response == .alertFirstButtonReturn else { return }
		// The click may have been edited while the dialog was open, so only the position changes.
		guard var current = ClickStore.clicks.first(where: { $0.id == click.id }) else { return }
		current.x = relocated.x
		current.y = relocated.y
		ClickStore.save(current)
		say("Relocated \(click.name)")
	}
}
