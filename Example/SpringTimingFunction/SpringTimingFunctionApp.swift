import AppKit

class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow?

    func applicationDidFinishLaunching(_: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        let r = NSRect(x: 0, y: 0, width: 600, height: 700)
        window = .init(contentRect: r, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window?.isReleasedWhenClosed = false
        window?.title = "Spring Timing Function Demo"
        window?.center()
        window?.contentView = SpringDemoView(frame: r)
        window?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        true
    }
}
