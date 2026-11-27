//
//  ViewController.swift
//  Virtual Extended Keyboard
//
//  Created by Chi Kim on 11/12/18.
//  Copyright © 2018 Chi Kim. All rights reserved.
//

import Cocoa

class ViewController: NSViewController {
	
	static var eventTap: CFMachPort?
	/// Built once rather than for every key event.
	static let keyLayoutMap = KeyLayout.current.map
	private static let keyboardEnabledKey = "keyboardEnabled"

	/// Whether Fn keys are mapped to the keypad and extended keys. Saved across launches. On by default.
	static var isKeyboardEnabled: Bool {
		get { return UserDefaults.standard.object(forKey: keyboardEnabledKey) as? Bool ?? true }
		set { UserDefaults.standard.set(newValue, forKey: keyboardEnabledKey) }
	}
	
	/// Creates the keyboard tap. It fails while the app lacks Accessibility access, so the app delegate calls it at launch and again once access is granted.
	static func startEventTap() -> Bool {
		if eventTap != nil { return true }
		func myCGEventCallback(proxy : CGEventTapProxy, type : CGEventType, event : CGEvent, refcon : UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
			// macOS disables the tap when the main thread is too slow to answer, for example while it waits on another app. Turn it back on.
			if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
				if let tap = ViewController.eventTap {
					CGEvent.tapEnable(tap: tap, enable: true)
				}
				return Unmanaged.passUnretained(event)
			}
			if (type == .keyDown || type == .keyUp) && MouseCommands.shared.handle(type, event) {
				return nil
			}
			if ViewController.isKeyboardEnabled && event.flags.contains(.maskSecondaryFn) {
				let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
				if let swap = ViewController.keyLayoutMap[keyCode] {
					event.setIntegerValueField(.keyboardEventKeycode, value: swap)
					if !KeyLayout.functionKeys.contains(swap) {
						event.flags.remove(.maskSecondaryFn)
					}
				}
			}
			return Unmanaged.passRetained(event)
		}
		
		let eventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)

		guard let eventTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask(eventMask), callback: myCGEventCallback, userInfo: nil) else {
			NSLog("Virtual Extended Keyboard Mouse could not create its keyboard event tap")
			return false
		}
		ViewController.eventTap = eventTap
		let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
		CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, CFRunLoopMode.commonModes)
		CGEvent.tapEnable(tap: eventTap, enable: true)
		return true
	}
	
	override var representedObject: Any? {
		didSet {
			// Update the view, if already loaded.
		}
	}
	
	
}

