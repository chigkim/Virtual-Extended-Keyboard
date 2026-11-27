//
//  AutoUpdateManager.swift
//  Virtual Extended Keyboard
//
//  Updates through Sparkle, the same way as VOCR: the appcast is SUFeedURL in Info.plist, and beta releases are offered only with Download Beta Release on. It is on by default in beta versions.
//

import Cocoa
import Sparkle
import UserNotifications

final class AutoUpdateManager: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate, UNUserNotificationCenterDelegate {
	static let shared = AutoUpdateManager()
	static let preReleaseKey = "preRelease"

	private(set) var updaterController: SPUStandardUpdaterController!
	private let notificationIdentifier = "VirtualExtendedKeyboardUpdateCheck"

	var supportsGentleScheduledUpdateReminders: Bool {
		return true
	}

	/// Saved across launches once the user changes it. Until then it is on in beta versions, so beta testers are offered the next beta, and off otherwise.
	var preRelease: Bool {
		get {
			guard UserDefaults.standard.object(forKey: AutoUpdateManager.preReleaseKey) != nil else {
				let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
				return version.contains("beta")
			}
			return UserDefaults.standard.bool(forKey: AutoUpdateManager.preReleaseKey)
		}
		set { UserDefaults.standard.set(newValue, forKey: AutoUpdateManager.preReleaseKey) }
	}

	var updater: SPUUpdater {
		return updaterController.updater
	}

	private override init() {
		super.init()
		UNUserNotificationCenter.current().delegate = self
		updaterController = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
		if updater.automaticallyChecksForUpdates {
			updater.checkForUpdatesInBackground()
		}
	}

	func checkForUpdates() {
		updaterController.checkForUpdates(nil)
	}

	func allowedChannels(for updater: SPUUpdater) -> Set<String> {
		return preRelease ? ["beta"] : []
	}

	func updater(_ updater: SPUUpdater, willScheduleUpdateCheckAfterDelay delay: TimeInterval) {
		UNUserNotificationCenter.current().requestAuthorization(options: [.badge, .alert, .sound]) { granted, error in
			if let error = error {
				NSLog("Could not ask to show update notifications: %@", String(describing: error))
			}
		}
	}

	/// The app has no Dock icon, so it shows one while Sparkle's window is up. A scheduled check also posts a notification and badges the Dock icon.
	func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
		NSApp.setActivationPolicy(.regular)
		if !state.userInitiated {
			NSApp.dockTile.badgeLabel = "1"
			let content = UNMutableNotificationContent()
			content.title = "A new update is available"
			content.body = "Version \(update.displayVersionString) is now available"
			content.sound = UNNotificationSound.default
			let request = UNNotificationRequest(identifier: notificationIdentifier, content: content, trigger: nil)
			UNUserNotificationCenter.current().add(request)
		}
	}

	func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
		NSApp.dockTile.badgeLabel = ""
		UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [notificationIdentifier])
	}

	func standardUserDriverWillFinishUpdateSession() {
		NSApp.setActivationPolicy(.accessory)
	}

	func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
		if response.notification.request.identifier == notificationIdentifier && response.actionIdentifier == UNNotificationDefaultActionIdentifier {
			updaterController.checkForUpdates(nil)
		}
		completionHandler()
	}
}
