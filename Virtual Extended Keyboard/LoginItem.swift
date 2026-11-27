//
//  LoginItem.swift
//  Virtual Extended Keyboard
//
//  Launch on Login: a launch agent in ~/Library/LaunchAgents that runs the app when the user logs in. The agent file is the setting.
//

import Foundation

/// The agent names the executable of the copy that turned it on, not a fixed /Applications path, so it works wherever that copy is installed.
/// It is turned on once, on the first launch from an Applications folder. A copy run from Downloads, a disk image or a build folder is not registered, because the agent would run that copy.
final class LoginItem {
	static let label = "com.chikim.Virtual-Extended-Keyboard"
	/// Set once Launch on Login has been turned on by a first launch. The name is from earlier versions, which set it the same way, so users who turned the setting off keep it off.
	private static let offeredKey = "launchedBefore"

	private let agentURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(LoginItem.label).plist")

	var isEnabled: Bool { return FileManager.default.fileExists(atPath: agentURL.path) }

	func enableOnFirstLaunch() {
		let defaults = UserDefaults.standard
		guard LoginItem.isInApplicationsFolder else { return }
		guard !defaults.bool(forKey: LoginItem.offeredKey) else {
			updateMovedAgent()
			return
		}
		defaults.set(true, forKey: LoginItem.offeredKey)
		NSLog("First launch from Applications, turning on Launch on Login")
		setEnabled(true)
	}

	/// An agent left by a copy with another path, such as the app before it was renamed Virtual Extended Keyboard Mouse, would run a missing or old copy at login. The installed copy takes it over.
	private func updateMovedAgent() {
		guard let data = try? Data(contentsOf: agentURL),
			let agent = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
			let program = agent["Program"] as? String,
			let current = Bundle.main.executablePath,
			program != current else { return }
		NSLog("Launch on Login ran %@, changing it to this copy", program)
		do {
			try writeAgent()
		} catch {
			NSLog("Could not update Launch on Login: %@", String(describing: error))
		}
	}

	private static var isInApplicationsFolder: Bool {
		let folder = Bundle.main.bundleURL.deletingLastPathComponent().standardizedFileURL.path
		let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").standardizedFileURL.path
		return folder == "/Applications" || folder == home
	}

	/// Turning it on writes the agent for this copy; turning it off removes the file. Returns false when the file could not be changed.
	@discardableResult
	func setEnabled(_ enabled: Bool) -> Bool {
		guard enabled != isEnabled else { return true }
		do {
			if enabled {
				try writeAgent()
			} else {
				try FileManager.default.removeItem(at: agentURL)
			}
			return true
		} catch {
			NSLog("Could not turn Launch on Login %@: %@", enabled ? "on" : "off", String(describing: error))
			return false
		}
	}

	private func writeAgent() throws {
		guard let program = Bundle.main.executablePath else { throw CocoaError(.fileNoSuchFile) }
		let agent: [String: Any] = [
			"Label": LoginItem.label,
			"Program": program,
			"RunAtLoad": true,
			// Only in a graphical login session, and not restarted when the user quits the app.
			"LimitLoadToSessionType": "Aqua",
			"KeepAlive": false,
		]
		let data = try PropertyListSerialization.data(fromPropertyList: agent, format: .xml, options: 0)
		try FileManager.default.createDirectory(at: agentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
		try data.write(to: agentURL, options: .atomic)
	}
}
