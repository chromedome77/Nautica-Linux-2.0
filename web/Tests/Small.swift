// The smallest program with a web page, as in docs/PacificWeb.md. It prints what its page is called.
import PacificWeb

@main struct Small {
	static func main() {
		setenv("PACIFIC_APP_ID", "local.pacific.Small", 1); setenv("PACIFIC_APP_NAME", "Small", 1)
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
		let browser = PacificWebView()
		browser.load(URL(string: CommandLine.arguments.dropFirst().first ?? "https://example.com")!)
		window.title = "Small"
		window.contentView = browser
		window.makeKeyAndOrderFront(nil)
		NSApplication.shared.run()
	}
}
