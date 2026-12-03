import AppKit
import SwiftUI

/// Moves the window's close, minimise and zoom buttons inside the sidebar, level with its own buttons.
/// macOS puts them back when the window changes size or leaves full screen, so this follows along.
struct WindowButtons: NSViewRepresentable {
    /// The sidebar's top row.
    static let rowHeight: CGFloat = 48
    /// From the window's left edge to the close button.
    static let leading: CGFloat = Theme.gap + 14

    func makeNSView(context: Context) -> NSView { Placer() }
    func updateNSView(_ view: NSView, context: Context) { (view as? Placer)?.place() }

    /// `NSView.hitTest` is nil so it never takes clicks.
    final class Placer: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                         NSWindow.didExitFullScreenNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didDeminiaturizeNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(changed), name: name, object: window)
            }
            changed()
        }

        override func layout() {
            super.layout()
            place()
        }

        @objc private func changed() {
            place()
            DispatchQueue.main.async { [weak self] in self?.place() }
        }

        func place() {
            guard let window, !window.styleMask.contains(.fullScreen),
                  let close = window.standardWindowButton(.closeButton),
                  let minimise = window.standardWindowButton(.miniaturizeButton),
                  let zoom = window.standardWindowButton(.zoomButton),
                  let bar = close.superview, let container = bar.superview, let frameView = container.superview else { return }
            let height = Theme.gap + WindowButtons.rowHeight
            let top = frameView.bounds.height - height
            if container.frame.height != height || container.frame.minY != top {
                container.frame = NSRect(x: 0, y: top, width: frameView.bounds.width, height: height)
            }
            let y = (WindowButtons.rowHeight - close.frame.height) / 2
            let step = max(close.frame.width + 6, minimise.frame.minX - close.frame.minX)
            for (index, button) in [close, minimise, zoom].enumerated() {
                let origin = NSPoint(x: WindowButtons.leading + CGFloat(index) * step, y: y)
                if button.frame.origin != origin { button.setFrameOrigin(origin) }
            }
        }
    }
}
