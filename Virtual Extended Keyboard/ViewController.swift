//
//  ViewController.swift
//  Virtual Extended Keyboard
//
//  Created by Chi Kim on 11/12/18.
//  Copyright © 2018 Chi Kim. All rights reserved.
//

import Cocoa

class ViewController: NSViewController {
	
	override func viewDidLoad() {
		super.viewDidLoad()
		func myCGEventCallback(proxy : CGEventTapProxy, type : CGEventType, event : CGEvent, refcon : UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
			if event.flags.contains(.maskSecondaryFn) {
				let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
				// Check if fn + space is pressed (keyCode 49 for space)
				if keyCode == 49 {
					let flags = event.flags // Get current event flags
					var modifiersString = ""
					if flags.contains(.maskCommand) { modifiersString += "Command " }
					if flags.contains(.maskOption) { modifiersString += "Option " }
					if flags.contains(.maskShift) { modifiersString += "Shift " }
					if flags.contains(.maskControl) { modifiersString += "Control " }

					debugPrint("fn + space detected\(modifiersString.isEmpty ? "" : " with modifiers: \(modifiersString.trimmingCharacters(in: .whitespaces))")")

					// Get current mouse position
					let mouseLocation = NSEvent.mouseLocation

					// Create left mouse down event with flags
					guard let mouseDownEvent = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: mouseLocation, mouseButton: .left) else {
						debugPrint("Error: Could not create mouse down event. Modifiers: \(modifiersString.isEmpty ? "None" : modifiersString.trimmingCharacters(in: .whitespaces))")
						return nil // Consume the event as per corrected instruction
					}
					mouseDownEvent.flags = flags // Set the flags
					debugPrint("Mouse down event created successfully\(modifiersString.isEmpty ? "" : " with modifiers: \(modifiersString.trimmingCharacters(in: .whitespaces))")")

					// Post left mouse down event
					mouseDownEvent.post(tap: .cgSessionEventTap)
					debugPrint("Left mouse down event posted")

					// Create left mouse up event with flags
					guard let mouseUpEvent = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: mouseLocation, mouseButton: .left) else {
						debugPrint("Error: Could not create mouse up event. Modifiers: \(modifiersString.isEmpty ? "None" : modifiersString.trimmingCharacters(in: .whitespaces))")
						// Note: mouseDown was already posted. This state is not ideal, but we'll consume the original fn+space.
						return nil // Consume the event
					}
					mouseUpEvent.flags = flags // Set the flags
					debugPrint("Mouse up event created successfully\(modifiersString.isEmpty ? "" : " with modifiers: \(modifiersString.trimmingCharacters(in: .whitespaces))")")

					// Post left mouse up event
					mouseUpEvent.post(tap: .cgSessionEventTap)
					debugPrint("Left mouse up event posted")

					// Consume the event
					return nil
				}
				var map = [50:53, 18:122, 19:120, 20:99, 21:118, 12:96, 13:97, 14:98, 15:100, 0:101, 1:109, 2:103, 3:111, 6:106, 7:64, 8:79, 9:80, 38:83, 40:84, 37:85, 32:86, 34:87, 31:88, 26:89, 28:91, 25:92, 46:82, 43:67, 44:75, 41:81, 27:78, 24:69, 47:65, 36:76, 39:71]
				let functionKeys = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 106, 64, 79, 80]
				// f13:105, f14:107, f15:113
				var swap = keyCode
				if let findSwap = map[Int(keyCode)] {
					swap = Int64(findSwap)
				}
				if swap != keyCode {
					debugPrint("Swapping with \(keyCode)")
					event.setIntegerValueField(.keyboardEventKeycode, value: swap)
					if !functionKeys.contains(Int(swap)) {
						event.flags.remove(.maskSecondaryFn)
					}
				}
			}
			return Unmanaged.passRetained(event)
		}
		
		let eventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)

		guard let eventTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask(eventMask), callback: myCGEventCallback, userInfo: nil) else {
			debugPrint("Failed to create event tap")
			exit(1)
		}
		let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
		CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, CFRunLoopMode.commonModes)
		CGEvent.tapEnable(tap: eventTap, enable: true)
		//CFRunLoopRun()
	}
	
	override var representedObject: Any? {
		didSet {
			// Update the view, if already loaded.
		}
	}
	
	
}

