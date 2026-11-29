//
//  ClickManagerWindow.swift
//  Virtual Extended Keyboard
//
//  The Manage Clicks window: a tree of every saved click on the left, and an editor for the selected click on the right that saves each change as it is made.
//  The toolbar deletes and exports the selected click or group, imports clicks from a file, and searches the tree.
//

import Cocoa
import UniformTypeIdentifiers

final class ClickManagerWindow: NSObject, NSWindowDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate, NSToolbarDelegate, NSToolbarItemValidation, NSSearchFieldDelegate {
	static let shared = ClickManagerWindow()

	/// A row of the tree: a group, or a saved click.
	private final class Node: NSObject {
		let title: String
		/// The group's path, such as "app:safari/window:downloads". Remembers which groups the user collapsed across rebuilds of the tree.
		let key: String
		let click: SavedClick?
		var children = [Node]()

		/// The node's click, or every click in the group.
		var clicks: [SavedClick] {
			return click.map { [$0] } ?? children.flatMap { $0.clicks }
		}

		init(_ title: String, key: String, click: SavedClick? = nil) {
			self.title = title
			self.key = key
			self.click = click
		}
	}

	private var roots = [Node]()
	private var collapsedKeys = Set<String>()
	private let outline = NSOutlineView()
	private let form = ClickForm()
	private let status = NSTextField(wrappingLabelWithString: "")
	private let editor = NSStackView()
	private let placeholder = NSTextField(labelWithString: "Select a click to edit it.")
	/// The click in the editor, as last saved.
	private var editing: SavedClick?
	/// True while the tree is rebuilt, so the selection changes that causes do not reload the editor.
	private var reloading = false
	private lazy var window: NSWindow = makeWindow()
	/// The app in front when the window opened. It comes back to front when the window closes.
	private var previousApp: NSRunningApplication?
	private let searchItem = NSSearchToolbarItem(itemIdentifier: NSToolbarItem.Identifier("search"))

	private override init() {
		super.init()
		form.onChange = { [weak self] in self?.formChanged() }
		let field = searchItem.searchField
		field.placeholderString = "Search Clicks"
		field.setAccessibilityLabel("Search clicks")
		field.target = self
		field.action = #selector(searchChanged)
		field.delegate = self
		searchItem.label = "Search"
		NotificationCenter.default.addObserver(self, selector: #selector(reload), name: ClickStore.didChange, object: nil)
	}

	func show() {
		if !window.isVisible {
			let front = NSWorkspace.shared.frontmostApplication
			previousApp = front == NSRunningApplication.current ? nil : front
			// Opens with every group collapsed, so the list starts short, except the groups that hold the click selected last time. Without one, the first group is selected.
			func groupKeys(_ nodes: [Node]) -> [String] {
				return nodes.filter { !$0.children.isEmpty }.flatMap { [$0.key] + groupKeys($0.children) }
			}
			collapsedKeys = Set(groupKeys(buildTree(ClickStore.clicks)))
			searchItem.searchField.stringValue = ""
			reload()
			if outline.selectedRow < 0 && outline.numberOfRows > 0 {
				outline.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
			}
			showEditor(for: selectedNode?.click)
		}
		NSApp.activate(ignoringOtherApps: true)
		window.makeKeyAndOrderFront(nil)
		window.makeFirstResponder(outline)
	}

	// MARK: Layout

	private func makeWindow() -> NSWindow {
		let window = ManagerPanel(contentRect: NSRect(x: 0, y: 0, width: 860, height: 440), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
		window.title = "Manage Clicks"
		window.isReleasedWhenClosed = false
		window.delegate = self
		let toolbar = NSToolbar(identifier: "ManageClicks")
		toolbar.delegate = self
		toolbar.displayMode = .iconAndLabel
		toolbar.allowsUserCustomization = false
		window.toolbar = toolbar
		window.toolbarStyle = .unified

		let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("title"))
		column.title = "Saved Clicks"
		outline.addTableColumn(column)
		outline.outlineTableColumn = column
		outline.headerView = nil
		outline.dataSource = self
		outline.delegate = self
		outline.setAccessibilityLabel("Saved clicks")
		let scroll = NSScrollView()
		scroll.documentView = outline
		scroll.hasVerticalScroller = true
		let left = NSStackView(views: [scroll])
		left.orientation = .vertical
		left.alignment = .leading
		left.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 6)
		scroll.widthAnchor.constraint(equalTo: left.widthAnchor, constant: -18).isActive = true
		left.widthAnchor.constraint(greaterThanOrEqualToConstant: 240).isActive = true

		status.textColor = .secondaryLabelColor
		editor.setViews([form.view, status], in: .top)
		editor.orientation = .vertical
		editor.alignment = .leading
		form.view.setContentHuggingPriority(.required, for: .vertical)
		let right = NSStackView()
		right.orientation = .vertical
		right.alignment = .leading
		// Top gravity keeps the fields at their natural height, with the spare space below them.
		right.setViews([editor, placeholder], in: .top)
		right.edgeInsets = NSEdgeInsets(top: 12, left: 6, bottom: 12, right: 12)

		let split = NSSplitView()
		split.isVertical = true
		split.dividerStyle = .thin
		split.addArrangedSubview(left)
		split.addArrangedSubview(right)
		window.contentView = split
		split.setPosition(300, ofDividerAt: 0)
		window.center()
		return window
	}

	/// Escape and Command+W close the window, and Command+F moves to the search field. The app has no menu bar to provide them.
	private final class ManagerPanel: NSWindow {
		override func cancelOperation(_ sender: Any?) {
			performClose(sender)
		}

		override func performKeyEquivalent(with event: NSEvent) -> Bool {
			// Caps Lock adds a flag and uppercases the characters, so both are ignored.
			guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else {
				return super.performKeyEquivalent(with: event)
			}
			switch event.charactersIgnoringModifiers?.lowercased() {
			case "w":
				performClose(nil)
				return true
			case "f":
				makeFirstResponder(ClickManagerWindow.shared.searchItem.searchField)
				return true
			default:
				return super.performKeyEquivalent(with: event)
			}
		}
	}

	// MARK: Tree

	/// Global, then Any App (clicks with a window but no app), then each app with its windows and Any Window.
	private func buildTree(_ clicks: [SavedClick]) -> [Node] {
		func leaf(_ click: SavedClick) -> Node {
			return Node(click.name, key: "click:\(click.id)", click: click)
		}
		/// Groups clicks by a field, ignoring case. The group is titled by its first click's spelling.
		func groups(_ clicks: [SavedClick], by field: (SavedClick) -> String) -> [(title: String, clicks: [SavedClick])] {
			var order = [String]()
			var byKey = [String: (title: String, clicks: [SavedClick])]()
			for click in clicks {
				let key = field(click).lowercased()
				if byKey[key] == nil {
					order.append(key)
					byKey[key] = (field(click), [])
				}
				byKey[key]?.clicks.append(click)
			}
			return order.map { byKey[$0]! }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
		}
		func windowNodes(_ clicks: [SavedClick], parentKey: String) -> [Node] {
			var nodes = [Node]()
			for group in groups(clicks.filter { $0.isForWindow }, by: { $0.windowDescription }) {
				let node = Node(group.title, key: "\(parentKey)/window:\(group.title.lowercased())")
				node.children = group.clicks.map(leaf)
				nodes.append(node)
			}
			let anyWindow = clicks.filter { !$0.isForWindow }
			if !anyWindow.isEmpty {
				let node = Node("Any Window", key: "\(parentKey)/anywindow")
				node.children = anyWindow.map(leaf)
				nodes.append(node)
			}
			return nodes
		}
		var roots = [Node]()
		let global = clicks.filter { $0.app.isEmpty && !$0.isForWindow }
		if !global.isEmpty {
			let node = Node("Global", key: "global")
			node.children = global.map(leaf)
			roots.append(node)
		}
		let anyApp = clicks.filter { $0.app.isEmpty && $0.isForWindow }
		if !anyApp.isEmpty {
			let node = Node("Any App", key: "anyapp")
			node.children = windowNodes(anyApp, parentKey: "anyapp")
			roots.append(node)
		}
		for group in groups(clicks.filter { !$0.app.isEmpty }, by: { $0.app }) {
			let key = "app:\(group.title.lowercased())"
			let node = Node(group.title, key: key)
			node.children = windowNodes(group.clicks, parentKey: key)
			roots.append(node)
		}
		return roots
	}

	// MARK: Search

	private var searchText: String {
		return searchItem.searchField.stringValue.trimmingCharacters(in: .whitespaces)
	}

	/// A click matches if its name contains the search, ignoring case.
	private func matchesSearch(_ click: SavedClick) -> Bool {
		let query = searchText
		return query.isEmpty || click.name.localizedCaseInsensitiveContains(query)
	}

	/// Shows only matching clicks, with their groups expanded. If the selected click no longer shows, the first match is selected.
	@objc private func searchChanged() {
		reload()
		if !searchText.isEmpty && selectedNode == nil, let first = firstClick(in: roots) {
			select(first)
		}
	}

	private func firstClick(in nodes: [Node]) -> Node? {
		for node in nodes {
			if node.click != nil {
				return node
			}
			if let found = firstClick(in: node.children) {
				return found
			}
		}
		return nil
	}

	/// Down Arrow and Return move from the search field to the list.
	func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
		guard control === searchItem.searchField, commandSelector == #selector(NSResponder.moveDown(_:)) || commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
		window.makeFirstResponder(outline)
		return true
	}

	/// Rebuilds the tree from the store, showing only clicks that match the search. Keeps groups collapsed that the user collapsed, except while searching, and keeps the selected click selected.
	@objc private func reload() {
		let selectedKey = selectedNode?.key ?? editing.map { "click:\($0.id)" }
		reloading = true
		defer { reloading = false }
		roots = buildTree(ClickStore.clicks.filter(matchesSearch))
		outline.reloadData()
		let searching = !searchText.isEmpty
		func expand(_ nodes: [Node]) {
			for node in nodes where !node.children.isEmpty {
				if searching || !collapsedKeys.contains(node.key) {
					outline.expandItem(node)
				}
				expand(node.children)
			}
		}
		expand(roots)
		// A change made elsewhere, such as Relocate to Pointer in the click menu, must show in the editor, or the editor's next save would undo it.
		if let editing = editing, let stored = ClickStore.clicks.first(where: { $0.id == editing.id }), stored != editing {
			showEditor(for: stored)
		}
		if let key = selectedKey, let node = find(key, in: roots) {
			select(node)
		}
	}

	private func find(_ key: String, in nodes: [Node]) -> Node? {
		for node in nodes {
			if node.key == key {
				return node
			}
			if let found = find(key, in: node.children) {
				return found
			}
		}
		return nil
	}

	/// Expands the groups that hold `node` and selects it.
	private func select(_ node: Node) {
		var path = [Node]()
		func search(_ nodes: [Node]) -> Bool {
			for candidate in nodes {
				if candidate === node {
					return true
				}
				path.append(candidate)
				if search(candidate.children) {
					return true
				}
				path.removeLast()
			}
			return false
		}
		guard search(roots) else { return }
		for parent in path {
			outline.expandItem(parent)
		}
		let row = outline.row(forItem: node)
		if row >= 0 {
			outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
			outline.scrollRowToVisible(row)
		}
	}

	private var selectedNode: Node? {
		return outline.item(atRow: outline.selectedRow) as? Node
	}

	func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
		return (item as? Node)?.children.count ?? roots.count
	}

	func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
		return (item as? Node)?.children[index] ?? roots[index]
	}

	func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
		return !((item as? Node)?.children.isEmpty ?? true)
	}

	func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
		guard let node = item as? Node else { return nil }
		let id = NSUserInterfaceItemIdentifier("cell")
		let cell = outlineView.makeView(withIdentifier: id, owner: self) as? NSTextField ?? NSTextField(labelWithString: "")
		cell.identifier = id
		cell.lineBreakMode = .byTruncatingTail
		cell.stringValue = node.title
		return cell
	}

	func outlineViewItemDidCollapse(_ notification: Notification) {
		if !reloading, searchText.isEmpty, let node = notification.userInfo?["NSObject"] as? Node {
			collapsedKeys.insert(node.key)
		}
	}

	func outlineViewItemDidExpand(_ notification: Notification) {
		if searchText.isEmpty, let node = notification.userInfo?["NSObject"] as? Node {
			collapsedKeys.remove(node.key)
		}
	}

	func outlineViewSelectionDidChange(_ notification: Notification) {
		guard !reloading else { return }
		showEditor(for: selectedNode?.click)
	}

	// MARK: Editor

	private func showEditor(for click: SavedClick?) {
		editing = click
		editor.isHidden = click == nil
		placeholder.isHidden = click != nil
		status.stringValue = ""
		if let click = click {
			form.load(click)
		}
	}

	/// Saves each valid change at once. An invalid change is shown below the fields and not saved until it is fixed.
	private func formChanged() {
		guard var click = editing else { return }
		if let problem = form.read(into: &click) {
			status.stringValue = "Not saved: \(problem)"
			return
		}
		status.stringValue = ClickStore.duplicate(of: click) == nil ? "" : "Another click has this name for the same application and window."
		editing = click
		ClickStore.save(click)
	}

	// MARK: Toolbar

	private static let toolbarItems: [(id: NSToolbarItem.Identifier, label: String, symbol: String, action: Selector)] = [
		(NSToolbarItem.Identifier("delete"), "Delete", "trash", #selector(deleteClicks)),
		(NSToolbarItem.Identifier("export"), "Export", "square.and.arrow.up", #selector(exportClicks)),
		(NSToolbarItem.Identifier("import"), "Import", "square.and.arrow.down", #selector(importClicks)),
		(NSToolbarItem.Identifier("lastPerformed"), "Select Last Performed", "clock.arrow.circlepath", #selector(selectLastPerformed)),
	]

	func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
		return ClickManagerWindow.toolbarItems.map { $0.id } + [.flexibleSpace, searchItem.itemIdentifier]
	}

	func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
		return toolbarDefaultItemIdentifiers(toolbar)
	}

	func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
		if itemIdentifier == searchItem.itemIdentifier {
			return searchItem
		}
		guard let spec = ClickManagerWindow.toolbarItems.first(where: { $0.id == itemIdentifier }) else { return nil }
		let item = NSToolbarItem(itemIdentifier: itemIdentifier)
		item.label = spec.label
		item.toolTip = spec.label
		item.image = NSImage(systemSymbolName: spec.symbol, accessibilityDescription: spec.label)
		item.target = self
		item.action = spec.action
		return item
	}

	/// Delete and Export need a selected click or group. Select Last Performed needs a saved click performed since the app started.
	func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
		switch item.action {
		case #selector(importClicks):
			return true
		case #selector(selectLastPerformed):
			return lastPerformedID != nil
		default:
			return selectedNode != nil
		}
	}

	/// The click performed last, if it is still saved.
	private var lastPerformedID: UUID? {
		guard let id = MouseCommands.shared.lastClickID, ClickStore.clicks.contains(where: { $0.id == id }) else { return nil }
		return id
	}

	/// Expands the groups that hold the click performed last, and selects it. Clears the search if the search hides it.
	@objc private func selectLastPerformed() {
		guard let id = lastPerformedID else {
			MouseCommands.shared.say("No click has been performed yet.")
			return
		}
		if find("click:\(id)", in: roots) == nil {
			searchItem.searchField.stringValue = ""
			reload()
		}
		guard let node = find("click:\(id)", in: roots) else {
			MouseCommands.shared.say("No click has been performed yet.")
			return
		}
		select(node)
		window.makeFirstResponder(outline)
	}

	/// "the click Here Click", or "the 3 clicks in Safari".
	private func describe(_ node: Node) -> String {
		if node.click != nil {
			return "the click \(node.title)"
		}
		let count = node.clicks.count
		return count == 1 ? "the click in \(node.title)" : "the \(count) clicks in \(node.title)"
	}

	/// Writes the clicks as a JSON array, the same form the app stores them in.
	@objc private func exportClicks() {
		guard let node = selectedNode else { return }
		let panel = NSSavePanel()
		panel.allowedContentTypes = [.json]
		panel.nameFieldStringValue = node.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".json"
		panel.message = "Export \(describe(node))."
		panel.beginSheetModal(for: window) { response in
			guard response == .OK, let url = panel.url else { return }
			let encoder = JSONEncoder()
			encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
			do {
				try encoder.encode(node.clicks).write(to: url, options: .atomic)
			} catch {
				NSLog("Could not export clicks: %@", String(describing: error))
				let alert = NSAlert(error: error)
				alert.beginSheetModal(for: self.window, completionHandler: nil)
			}
		}
	}

	@objc private func deleteClicks() {
		guard let node = selectedNode else { return }
		let ids = Set(node.clicks.map { $0.id })
		let alert = NSAlert()
		alert.messageText = "Delete \(describe(node))?"
		alert.addButton(withTitle: "Delete")
		alert.addButton(withTitle: "Cancel")
		alert.beginSheetModal(for: window) { response in
			guard response == .alertFirstButtonReturn else { return }
			if let editing = self.editing, ids.contains(editing.id) {
				self.editing = nil
			}
			ClickStore.delete(ids)
			self.showEditor(for: self.selectedNode?.click)
			self.window.makeFirstResponder(self.outline)
		}
	}

	/// Reads a file that Export wrote. Asks before replacing saved clicks with the same id, or with the same name for the same app and window.
	@objc private func importClicks() {
		let panel = NSOpenPanel()
		panel.allowedContentTypes = [.json]
		panel.message = "Import clicks exported from Manage Clicks."
		panel.beginSheetModal(for: window) { response in
			guard response == .OK, let url = panel.url else { return }
			let imported: [SavedClick]
			do {
				imported = try JSONDecoder().decode([SavedClick].self, from: Data(contentsOf: url))
			} catch {
				NSLog("Could not import clicks: %@", String(describing: error))
				let alert = NSAlert()
				alert.messageText = "\(url.lastPathComponent) is not a file of exported clicks."
				// The open panel is still closing; the alert waits for it.
				DispatchQueue.main.async { alert.beginSheetModal(for: self.window, completionHandler: nil) }
				return
			}
			let existing = ClickStore.clicks
			let conflicts = existing.filter { old in imported.contains { $0.id == old.id || $0.hasSameNameAndPlace(as: old) } }
			guard !conflicts.isEmpty else {
				self.finishImport(imported, replacing: [])
				return
			}
			let alert = NSAlert()
			alert.messageText = conflicts.count == 1 ? "A saved click, \(conflicts[0].name), is also in the file. Replace it?" : "\(conflicts.count) saved clicks are also in the file. Replace them?"
			alert.informativeText = "Keep Saved imports only the other clicks."
			alert.addButton(withTitle: "Replace")
			alert.addButton(withTitle: "Keep Saved")
			alert.addButton(withTitle: "Cancel")
			DispatchQueue.main.async {
				alert.beginSheetModal(for: self.window) { choice in
					switch choice {
					case .alertFirstButtonReturn:
						self.finishImport(imported, replacing: Set(conflicts.map { $0.id }))
					case .alertSecondButtonReturn:
						self.finishImport(imported.filter { new in !conflicts.contains { $0.id == new.id || $0.hasSameNameAndPlace(as: new) } }, replacing: [])
					default:
						break
					}
				}
			}
		}
	}

	/// Saves the clicks and selects the first one, so the user can see where they went.
	private func finishImport(_ clicks: [SavedClick], replacing ids: Set<UUID>) {
		guard !clicks.isEmpty else { return }
		if let editing = editing, ids.contains(editing.id) {
			self.editing = nil
		}
		ClickStore.add(clicks, replacing: ids)
		let first = clicks.min { $0.name.localizedStandardCompare($1.name) == .orderedAscending }!
		if let node = find("click:\(first.id)", in: roots) {
			select(node)
		}
		window.makeFirstResponder(outline)
	}

	func windowWillClose(_ notification: Notification) {
		form.stopRecording()
		previousApp?.activate(options: [])
		previousApp = nil
	}
}
