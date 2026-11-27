//
//  Permissions.swift
//  Virtual Extended Keyboard
//
//  The macOS privacy permissions the app needs: Accessibility for the keyboard tap and the window commands, and Automation of VoiceOver for speech.
//

import Cocoa

/// Whether macOS lets this app control VoiceOver with Apple events.
enum VoiceOverControl: Equatable, CustomStringConvertible {
	case granted, denied, notAskedYet
	case unknown(OSStatus)

	init(_ status: OSStatus) {
		switch status {
		case noErr: self = .granted
		case OSStatus(errAEEventNotPermitted): self = .denied
		case OSStatus(errAEEventWouldRequireUserConsent): self = .notAskedYet
		default: self = .unknown(status)
		}
	}

	var description: String {
		switch self {
		case .granted: return "granted"
		case .denied: return "denied"
		case .notAskedYet: return "not asked yet"
		case .unknown(OSStatus(procNotFound)): return "unknown, VoiceOver is not running"
		case .unknown(let status): return "unknown, error \(status)"
		}
	}
}

enum Permissions {
	static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
		let option = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as NSString
		return AXIsProcessTrustedWithOptions([option: prompt] as CFDictionary)
	}

	/// Checks without asking the user, so it is safe to call while building the menu.
	static func voiceOverControl() -> VoiceOverControl {
		return VoiceOverControl(AEDeterminePermissionToAutomateTarget(voiceOverTarget().aeDesc, typeWildCard, typeWildCard, false))
	}

	/// Shows the macOS consent dialog if the user has not answered yet. The check blocks until the user answers, so it runs on a background queue; `completion` runs on the main queue.
	/// Asks about the speech event, a real event of VoiceOver's scripting dictionary, rather than wildcards.
	static func requestVoiceOverControl(completion: @escaping (VoiceOverControl) -> Void) {
		DispatchQueue.global(qos: .userInitiated).async {
			let status = AEDeterminePermissionToAutomateTarget(voiceOverTarget().aeDesc, fourCharCode("VOAS"), fourCharCode("outp"), true)
			DispatchQueue.main.async { completion(VoiceOverControl(status)) }
		}
	}

	/// The running VoiceOver by process ID, or its bundle ID when it is not running, in which case checks fail with procNotFound.
	static func voiceOverTarget() -> NSAppleEventDescriptor {
		guard let voiceOver = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.VoiceOver").first else {
			return NSAppleEventDescriptor(bundleIdentifier: "com.apple.VoiceOver")
		}
		return NSAppleEventDescriptor(processIdentifier: voiceOver.processIdentifier)
	}

	/// Clears this app's recorded answer for a privacy service, named as `tccutil` names it ("Accessibility", "AppleEvents" or "All"), so macOS asks again. There is no public API for this; `tccutil` resets an unsandboxed app's own entries without administrator rights.
	static func reset(_ service: String) throws {
		guard let bundleID = Bundle.main.bundleIdentifier else { throw PermissionError("the app has no bundle identifier") }
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
		process.arguments = ["reset", service, bundleID]
		let output = Pipe()
		process.standardOutput = output
		process.standardError = output
		try process.run()
		let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
		process.waitUntilExit()
		guard process.terminationStatus == 0 else { throw PermissionError("tccutil reset \(service) exited with \(process.terminationStatus): \(text)") }
	}

	static func fourCharCode(_ code: String) -> FourCharCode {
		return code.utf8.reduce(0) { ($0 << 8) | FourCharCode($1) }
	}
}

struct PermissionError: Error, CustomStringConvertible {
	let description: String
	init(_ description: String) { self.description = description }
}
