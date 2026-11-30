import AppKit
import SwiftUI

/// A tab carried onto another space's button moves there when it is let go,
/// as Move to Space in its right-click menu does (#1881). Each button lays a
/// passive marker behind itself, as a page does for a split (SplitDropZone):
/// the tab's own drag asks what is under the hand, and no second drag session
/// is made. No setting: it only does something for a tab let go on a button.
struct SpaceDropZone: NSViewRepresentable {
    let browser: Browser
    let space: UUID

    func makeNSView(context: Context) -> Marker {
        let view = Marker()
        view.browser = browser
        view.space = space
        SpaceDrop.shared.register(view)
        return view
    }

    func updateNSView(_ view: Marker, context: Context) {
        view.browser = browser
        view.space = space
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Marker, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    static func dismantleNSView(_ view: Marker, coordinator: ()) {
        SpaceDrop.shared.unregister(view)
    }

    final class Marker: NSView {
        weak var browser: Browser?
        var space: UUID?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

@MainActor
final class SpaceDrop: ObservableObject {
    static let shared = SpaceDrop()

    struct Over: Equatable {
        let browserID: ObjectIdentifier
        let space: UUID
    }

    /// The button a carried tab is held over, lit while it is (SpaceButton).
    @Published private(set) var over: Over?

    private final class WeakMarker {
        weak var view: SpaceDropZone.Marker?
        init(_ view: SpaceDropZone.Marker) { self.view = view }
    }

    private var markers: [ObjectIdentifier: WeakMarker] = [:]

    private init() {}

    func register(_ view: SpaceDropZone.Marker) {
        markers[ObjectIdentifier(view)] = WeakMarker(view)
    }

    func unregister(_ view: SpaceDropZone.Marker) {
        markers[ObjectIdentifier(view)] = nil
    }

    /// The space whose button is at `point` (screen points) among `frames`,
    /// when a tab can go there: not the one on screen, which it is in already.
    nonisolated static func space(at point: NSPoint, among frames: [(space: UUID, frame: NSRect)], current: UUID) -> UUID? {
        frames.first { $0.space != current && $0.frame.contains(point) }?.space
    }

    /// What Move to Space would take, of the tab carried: the tab itself, or
    /// every picked tab when it is one of several picked. Nothing for a tab
    /// that has no Move to Space: the Bench, a pin kept in every space, an
    /// extension's page, anything in a private window.
    static func moving(_ tab: Tab, in browser: Browser) -> [Tab] {
        guard browser.prefs.usesSpaces, !browser.privateWindow else { return [] }
        let movable: (Tab) -> Bool = { tab in
            !tab.bench && !tab.everywhere && tab.address.flatMap({ Browser.extensionHost(of: $0) }) == nil
        }
        let picked = browser.pickedTabs
        if picked.count > 1, picked.contains(where: { $0.id == tab.id }) {
            return picked.allSatisfy(movable) ? picked : []
        }
        return movable(tab) ? [tab] : []
    }

    /// Called as the carried tab moves: true while it is over the button of
    /// a space it could go to, which is then lit.
    func update(browser: Browser, tab: Tab, at point: NSPoint) -> Bool {
        let space = SpaceDrop.moving(tab, in: browser).isEmpty ? nil : space(browser: browser, at: point)
        let now = space.map { Over(browserID: ObjectIdentifier(browser), space: $0) }
        if over != now {
            over = now
            if now != nil { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        }
        return now != nil
    }

    /// The tab was let go: the space it was let go on, if any. Asked again
    /// where the hand is now, not where it last was.
    func finish(browser: Browser, tab: Tab, at point: NSPoint) -> UUID? {
        defer { clear() }
        guard !SpaceDrop.moving(tab, in: browser).isEmpty else { return nil }
        return space(browser: browser, at: point)
    }

    func clear() {
        if over != nil { over = nil }
    }

    private func space(browser: Browser, at point: NSPoint) -> UUID? {
        SpaceDrop.space(at: point, among: frames(in: browser), current: browser.spaceID)
    }

    /// Where each space's button is drawn in the browser's window, in screen
    /// points.
    func frames(in browser: Browser) -> [(space: UUID, frame: NSRect)] {
        guard let window = browser.window else { return [] }
        markers = markers.filter { $0.value.view != nil }
        return markers.values.compactMap(\.view).compactMap { view in
            guard view.browser === browser, view.window === window, !view.isHiddenOrHasHiddenAncestor,
                  let space = view.space, browser.spaces.contains(where: { $0.id == space }) else { return nil }
            return (space, window.convertToScreen(view.convert(view.bounds, to: nil)))
        }
    }
}
