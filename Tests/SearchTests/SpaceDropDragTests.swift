import AppKit
import SwiftUI
import XCTest
@testable import Search

/// The real gesture (#1881): a tab carried down the column onto another
/// space's button lights it, and let go there is that space's tab. Hosted as
/// RowCarryTests is, in a borderless window far off every screen.
@MainActor
final class SpaceDropDragTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePreferences: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        TabDrag.testPointer = nil
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers { browser.closeAll() }
        restorePreferences?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(250))
        try await super.tearDown()
    }

    func testATabLetGoOnAnotherSpacesButtonMovesThere() async throws {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.usesSpaces, prefs.spaceButtons, prefs.usesTabGroups, prefs.splitView,
                        prefs.listsPins, prefs.roomyTabs, prefs.sideHides)
        restorePreferences = {
            (prefs.sidebar, prefs.usesSpaces, prefs.spaceButtons, prefs.usesTabGroups, prefs.splitView,
             prefs.listsPins, prefs.roomyTabs, prefs.sideHides) = previous
        }
        prefs.sidebar = true
        prefs.sideHides = false
        prefs.usesSpaces = true
        prefs.spaceButtons = true
        prefs.usesTabGroups = false
        prefs.splitView = true
        prefs.listsPins = false
        prefs.roomyTabs = false

        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.folded = false
        let home = browser.spaceID
        browser.addSpace(named: "Other")
        let other = try XCTUnwrap(browser.spaces.last?.id)
        XCTAssertNotEqual(home, other)
        browser.switchSpace(to: home)
        for word in ["one", "two", "three"] {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(word)")!, title: word)
        }
        let t = browser.tabs
        browser.select(t[2])

        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: prefs.sideWidth, height: 400),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SideBar(browser: browser, prefs: prefs))
        window.orderFrontRegardless()
        XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) }, "never on a screen")
        windows.append(window)
        browser.window = window
        try await settle()

        // The other space's button, where it is drawn.
        let frames = SpaceDrop.shared.frames(in: browser)
        XCTAssertEqual(Set(frames.map(\.space)), [home, other], "a marker behind each button")
        let button = try XCTUnwrap(frames.first { $0.space == other }?.frame)
        XCTAssertGreaterThan(button.width, 10)
        let target = window.convertFromScreen(NSRect(origin: NSPoint(x: button.midX, y: button.midY), size: .zero)).origin

        // "one", carried down the column and across to the button.
        let start = NSPoint(x: 70, y: window.frame.height - Metrics.strip - 14)
        try await send(.leftMouseDown, at: start, in: window)
        let steps = 30
        for n in 1...steps {
            let share = CGFloat(n) / CGFloat(steps)
            let point = NSPoint(x: start.x + (target.x - start.x) * share, y: start.y + (target.y - start.y) * share)
            try await send(.leftMouseDragged, at: point, in: window)
        }
        try await send(.leftMouseDragged, at: target, in: window)
        XCTAssertEqual(SpaceDrop.shared.over, SpaceDrop.Over(browserID: ObjectIdentifier(browser), space: other),
                       "held over it, the button is lit")
        try await send(.leftMouseUp, at: target, in: window)
        try await settle()

        XCTAssertNil(SpaceDrop.shared.over, "let go, nothing is lit")
        XCTAssertEqual(browser.spaceID, home, "the space on screen stays")
        XCTAssertFalse(browser.tabs.contains { $0.id == t[0].id }, "the tab has left this space")
        XCTAssertEqual(browser.tabs.map(\.id), [t[1], t[2]].map(\.id), "the others as they were")
        browser.switchSpace(to: other)
        try await settle()
        XCTAssertTrue(browser.tabs.contains { $0.id == t[0].id }, "and is the other space's")
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(400))
    }

    private func send(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) async throws {
        TabDrag.testPointer = window.convertToScreen(NSRect(origin: point, size: .zero)).origin
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        ))
        window.sendEvent(event)
        try await Task.sleep(for: .milliseconds(30))
    }
}
