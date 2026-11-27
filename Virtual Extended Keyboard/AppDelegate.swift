//
//  AppDelegate.swift
//  Virtual Extended Keyboard
//
//  Created by Chi Kim on 11/12/18.
//  Copyright © 2018 Chi Kim. All rights reserved.
//

import AVFoundation
import Cocoa

@NSApplicationMain
class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
	
	let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
	private let loginItem = LoginItem()
	private var accessibilityTimer: Timer?
	/// Speaks when VoiceOver cannot, such as after the user refused VoiceOver control. Kept so speech is not cut off when it would be released.
	private let systemVoice = AVSpeechSynthesizer()
	
	func applicationDidFinishLaunching(_ aNotification: Notification) {
		// Without Accessibility access the keyboard tap cannot be created. Keep running and start it once the user turns access on, so the Permissions menu stays available.
		if !(Permissions.isAccessibilityTrusted(prompt: true) && ViewController.startEventTap()) {
			waitForAccessibility()
		}
		
		loginItem.enableOnFirstLaunch()
		_ = AutoUpdateManager.shared
		
		let menu = NSMenu()
		menu.addItem(withTitle: "Enable Keyboard", action: #selector(AppDelegate.toggleKeyboard(_:)), keyEquivalent: "")
		menu.addItem(withTitle: "Enable Mouse", action: #selector(AppDelegate.toggleMouse(_:)), keyEquivalent: "")
		menu.addItem(.separator())
		menu.addItem(withTitle: "Launch on Login", action: #selector(AppDelegate.toggleLaunch(_:)), keyEquivalent: "")
		menu.addItem(withTitle: "Manage Clicks…", action: #selector(AppDelegate.manageClicks(_:)), keyEquivalent: "")
		let permissions = NSMenuItem(title: "Permissions", action: nil, keyEquivalent: "")
		permissions.submenu = NSMenu(title: "Permissions")
		menu.addItem(permissions)
		let updates = NSMenuItem(title: "Updates", action: nil, keyEquivalent: "")
		updates.submenu = NSMenu(title: "Updates")
		updates.submenu?.addItem(withTitle: "Check for Updates", action: #selector(AppDelegate.checkForUpdates(_:)), keyEquivalent: "")
		updates.submenu?.addItem(withTitle: "Automatically Check for Updates", action: #selector(AppDelegate.toggleAutomaticChecks(_:)), keyEquivalent: "")
		updates.submenu?.addItem(withTitle: "Automatically Install Updates", action: #selector(AppDelegate.toggleAutomaticInstalls(_:)), keyEquivalent: "")
		updates.submenu?.addItem(withTitle: "Download Beta Release", action: #selector(AppDelegate.togglePreRelease(_:)), keyEquivalent: "")
		menu.addItem(updates)
		menu.delegate = self
		menu.addItem(withTitle: "Quit", action: #selector(AppDelegate.quit(_:)), keyEquivalent: "")
		statusItem.menu = menu
		
		if let button = statusItem.button {
			button.image = NSImage(named: "Virtual-Extended-Keyboard-StatusBar-Icon")
			button.image?.accessibilityDescription = "Virtual Extended Keyboard Mouse"
			button.toolTip = "Virtual Extended Keyboard Mouse"
			button.action = #selector(AppDelegate.click(_:))
		}
		NSApplication.shared.windows[1].close()
		NSApplication.shared.hide(self)
		NSApplication.shared.deactivate()
	}
	
	@objc func toggleKeyboard(_ sender: Any?) {
		ViewController.isKeyboardEnabled = !ViewController.isKeyboardEnabled
	}
	
	@objc func toggleMouse(_ sender: Any?) {
		MouseCommands.shared.isEnabled = !MouseCommands.shared.isEnabled
	}
	
	// MARK: Updates
	
	@objc func checkForUpdates(_ sender: Any?) {
		AutoUpdateManager.shared.checkForUpdates()
	}
	
	@objc func toggleAutomaticChecks(_ sender: Any?) {
		let updater = AutoUpdateManager.shared.updater
		updater.automaticallyChecksForUpdates = !updater.automaticallyChecksForUpdates
	}
	
	@objc func toggleAutomaticInstalls(_ sender: Any?) {
		let updater = AutoUpdateManager.shared.updater
		updater.automaticallyDownloadsUpdates = !updater.automaticallyDownloadsUpdates
	}
	
	@objc func togglePreRelease(_ sender: Any?) {
		AutoUpdateManager.shared.preRelease = !AutoUpdateManager.shared.preRelease
	}
	
	@objc func manageClicks(_ sender: Any?) {
		ClickManagerWindow.shared.show()
	}
	
	@objc func click(_ sender: Any?) {
		debugPrint("ok")
	}
	
	/// Launch on Login is read from the agent file each time the menu opens, because the user can also remove the file.
	func menuNeedsUpdate(_ menu: NSMenu) {
		menu.item(withTitle: "Launch on Login")?.state = loginItem.isEnabled ? .on : .off
		menu.item(withTitle: "Enable Keyboard")?.state = ViewController.isKeyboardEnabled ? .on : .off
		menu.item(withTitle: "Enable Mouse")?.state = MouseCommands.shared.isEnabled ? .on : .off
		if let updates = menu.item(withTitle: "Updates")?.submenu {
			let manager = AutoUpdateManager.shared
			updates.item(withTitle: "Automatically Check for Updates")?.state = manager.updater.automaticallyChecksForUpdates ? .on : .off
			updates.item(withTitle: "Automatically Install Updates")?.state = manager.updater.automaticallyDownloadsUpdates ? .on : .off
			updates.item(withTitle: "Download Beta Release")?.state = manager.preRelease ? .on : .off
		}
		if let submenu = menu.item(withTitle: "Permissions")?.submenu {
			fillPermissionsMenu(submenu)
		}
	}
	
	// MARK: Permissions
	
	/// Shows each permission as a dimmed line when it is in effect, and as a command to get it when it is not. The status is read each time the menu opens.
	private func fillPermissionsMenu(_ submenu: NSMenu) {
		submenu.removeAllItems()
		if Permissions.isAccessibilityTrusted() {
			submenu.addItem(disabledItem("Accessibility access granted"))
		} else {
			submenu.addItem(NSMenuItem(title: "Grant Accessibility Access…", action: #selector(grantAccessibility), keyEquivalent: ""))
		}
		if Permissions.voiceOverControl() == .granted {
			submenu.addItem(disabledItem("VoiceOver control allowed"))
		} else {
			submenu.addItem(NSMenuItem(title: "Allow Control of VoiceOver…", action: #selector(allowVoiceOverControl), keyEquivalent: ""))
		}
		submenu.addItem(.separator())
		submenu.addItem(NSMenuItem(title: "Reset All Permissions…", action: #selector(resetAllPermissions), keyEquivalent: ""))
		for item in submenu.items where item.action != nil { item.target = self }
	}
	
	private func disabledItem(_ title: String) -> NSMenuItem {
		let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
		item.isEnabled = false
		return item
	}
	
	/// Checks every 2 seconds until the user turns on Accessibility access, then starts the keyboard tap.
	private func waitForAccessibility() {
		accessibilityTimer?.invalidate()
		accessibilityTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
			guard Permissions.isAccessibilityTrusted(), ViewController.startEventTap() else { return }
			timer.invalidate()
			self?.accessibilityTimer = nil
			MouseCommands.shared.say("Virtual Extended Keyboard Mouse has accessibility access.")
		}
	}
	
	/// The menu offers this only while access is off, so any entry the app has is off or left from an earlier signature, which shows as allowed but does not work. Resetting it makes macOS add a fresh entry that the user turns on.
	@objc private func grantAccessibility() {
		reset("Accessibility")
		_ = Permissions.isAccessibilityTrusted(prompt: true)
		if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
			NSWorkspace.shared.open(url)
		}
		waitForAccessibility()
	}
	
	/// macOS returns a recorded Don't Allow without showing the dialog again, so a refusal is reset first.
	@objc private func allowVoiceOverControl() {
		if Permissions.voiceOverControl() == .denied { reset("AppleEvents") }
		Permissions.requestVoiceOverControl { result in
			NSLog("VoiceOver control after asking: %@", result.description)
			let text = "VoiceOver control \(result)."
			if result == .granted {
				MouseCommands.shared.say(text)
			} else {
				self.systemVoice.speak(AVSpeechUtterance(string: text))
			}
		}
	}
	
	/// Clears every privacy answer macOS has for the app, then relaunches it: a running process keeps its Accessibility access until it quits, and the new copy asks again.
	@objc private func resetAllPermissions() {
		NSApp.activate(ignoringOtherApps: true)
		let alert = NSAlert()
		alert.messageText = "Reset all permissions for Virtual Extended Keyboard Mouse?"
		alert.informativeText = "Virtual Extended Keyboard Mouse will relaunch and ask for Accessibility access, which you turn on in System Settings. It asks for permission to control VoiceOver the next time it speaks."
		alert.addButton(withTitle: "Reset and Relaunch")
		alert.addButton(withTitle: "Cancel")
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		do {
			try Permissions.reset("All")
		} catch {
			NSLog("Could not reset the permissions: %@", String(describing: error))
			systemVoice.speak(AVSpeechUtterance(string: "Could not reset the permissions."))
			return
		}
		let configuration = NSWorkspace.OpenConfiguration()
		configuration.createsNewApplicationInstance = true
		NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
			DispatchQueue.main.async {
				// Two copies would both handle the keyboard, so this one quits once the new one is up. If the relaunch failed, it keeps running.
				if let error = error {
					NSLog("Could not relaunch after resetting the permissions: %@", String(describing: error))
				} else {
					NSApp.terminate(nil)
				}
			}
		}
	}
	
	/// A failed reset is logged and the request goes ahead: macOS then shows the old answer, which the user can still change in System Settings.
	private func reset(_ service: String) {
		do {
			try Permissions.reset(service)
		} catch {
			NSLog("Could not reset the %@ permission: %@", service, String(describing: error))
		}
	}
	
	@objc func quit(_ sender: AnyObject?) {
		NSApplication.shared.terminate(self)
	}
	
	@objc func toggleLaunch(_ sender: AnyObject?) {
		if !loginItem.setEnabled(!loginItem.isEnabled) {
			MouseCommands.shared.say("Could not change Launch on Login.")
		}
	}
	
	
}

