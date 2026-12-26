import AppKit
import SwiftUI

/// Window-scoped commands, including when the native timeline owns focus.
/// Never intercept text editing, another window, a sheet, or system shortcuts.
struct EditorKeyboardCommands: NSViewRepresentable {
    var handle: (UInt16, NSEvent.ModifierFlags) -> Bool
    func makeNSView(context: Context) -> CommandView { CommandView() }
    func updateNSView(_ view: CommandView, context: Context) { view.handle = handle }
    static func dismantleNSView(_ view: CommandView, coordinator: ()) { view.stop() }

    final class CommandView: NSView {
        var handle: ((UInt16, NSEvent.ModifierFlags) -> Bool)?
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, window.isKeyWindow,
                      event.window === window, window.attachedSheet == nil else { return event }
                if let text = window.firstResponder as? NSTextView, text.isEditable { return event }
                if window.firstResponder is NSTextField { return event }
                let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                    .subtracting([.capsLock, .numericPad, .function])
                return self.handle?(event.keyCode, modifiers) == true ? nil : event
            }
        }
        func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    }
}
