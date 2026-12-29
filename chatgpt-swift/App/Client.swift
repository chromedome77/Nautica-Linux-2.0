import SwiftUI
import PacificWeb
import Glibc

@main struct Client {
    @MainActor static func main() {
        if let home = getenv("HOME") { setenv("CFFIXED_USER_HOME",home,1) }
        setenv("PACIFIC_APP_NAME",Product.name,1)
        setenv("PACIFIC_APP_ID",Product.identifier,1)
        unsetenv("PACIFICWEB_SWITCHES")
        if getenv("LIBGL_ALWAYS_SOFTWARE") != nil { setenv("PACIFICWEB_SWITCHES","disable-gpu",1) }
        let app = Conversation()
        NSApp.delegate = app
        withExtendedLifetime(app) { NSApp.run() }
    }
}
@MainActor final class Surface: NSView {
    override var isFlipped: Bool { true }
    override func layout() {
        for child in subviews {
            let rect = child is PacificWebView ? NSRect(x:0,y:58,width:bounds.width,height:max(1,bounds.height-58)) : bounds
            if child.frame != rect { child.frame = rect }
        }
    }
}
struct ToolbarView: View {
    @ObservedObject var client: Conversation
    var body: some View {
        VStack(spacing:0) {
            if !client.blocked {
            HStack(spacing:10) {
                Button("Back") { client.page?.goBack() }.disabled(!client.back)
                Button("Reload") { client.refresh() }
                Spacer()
                Text(client.site).font(.headline).lineLimit(1)
                Spacer()
                Button("Browser") { client.browser() }
                Primary("New chat") { client.visit(service) }
            }.padding(.horizontal,16).frame(height:57)
            Divider()
            }
            Spacer()
            if let reason = client.issue {
                Text(Product.name).font(.system(size:28,weight:.bold))
                Text(reason).padding(16)
                if client.blocked {
                    Text("Open app permissions in System Settings, then reopen ChatGPT.")
                    Text("Choose Internet only and enable Page sandbox.").foregroundStyle(.secondary).padding(8)
                    Primary("Open in Browser") { client.browser() }
                } else {
                    Text("Browser opens the service in your default web browser.").foregroundStyle(.secondary)
                }
            }
            Spacer()
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

@MainActor final class Conversation: NSObject, NSApplicationDelegate, PacificWebViewDelegate, ObservableObject {
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:min(1030,(NSScreen.main?.visibleFrame.width ?? 1100)-55),height:min(720,(NSScreen.main?.visibleFrame.height ?? 820)-70)),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
    let surface = Surface(frame:.zero)
    var page: PacificWebView?
    @Published var site = service.host!
    @Published var issue: String?
    @Published var back = false
    var blocked: Bool { issue != nil && page == nil }
    func applicationDidFinishLaunching(_ n: Notification) {
        let host = NSHostingView(rootView:ToolbarView(client:self))
        surface.addSubview(host)
        window.contentView = surface
        window.contentMinSize = NSSize(width:600,height:410)
        window.title = Product.name
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let m = NSMenu(title:title)
            bar.addItem(withTitle:title,action:nil,keyEquivalent:"").submenu = m
            return m
        }
        let app = menu(Product.name)
        app.item("About "+Product.name) { about() }
        app.item("Quit "+Product.name,"q") { NSApp.terminate(nil) }
        let file = menu("Chat")
        file.item("New chat","n") { self.visit(service) }
        file.item("Reload","r") { self.refresh() }
        file.item("Back","[") { self.page?.goBack() }
        file.item("Forward","]") { self.page?.goForward() }
        file.item("Open service in browser") { self.browser() }
        file.item("Close","w") { self.window.performClose(nil) }
        let edit = menu("Edit")
        for (label,key,action) in [("Undo","z",PacificWebView.Edit.undo),("Cut","x",.cut),("Copy","c",.copy),("Paste","v",.paste),("Select All","a",.selectAll)] {
            edit.item(label,key) { self.page?.edit(action) }
        }
        NSApp.mainMenu = bar
        window.makeKeyAndOrderFront(nil)
        typealias Restricted = @convention(c) () -> Int32
        guard let symbol = dlsym(nil, "tern_restricted_v1"), unsafeBitCast(symbol,to:Restricted.self)() == 1 else {
            issue = "The private WebKit library is missing. Reinstall ChatGPT Swift."
            return
        }
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath:"/usr/bin/unshare")
        probe.arguments = ["--user","/usr/bin/true"]
        probe.standardError = FileHandle.nullDevice
        do { try probe.run(); probe.waitUntilExit() } catch { issue = "Couldn’t check the WebKit sandbox."; return }
        guard probe.terminationStatus == 0 else {
            issue = "WebKit needs permission to isolate web pages."
            return
        }
        visit(service)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func browser() {
        if !NSWorkspace.shared.open(service) {
            let message = NSAlert()
            message.messageText = "Open chatgpt.com in your browser."
            message.informativeText = "This app couldn’t open your default browser."
            _ = message.runModal()
        }
    }
    func refresh() {
        if issue != nil { visit(service) } else { page?.reload() }
    }
    func visit(_ url: URL) {
        guard url.scheme == "https",url.host != nil,url.user == nil,url.password == nil else { return }
        if page == nil {
            guard issue == nil else { return }
            let view = PacificWebView(frame:NSRect(x:0,y:58,width:surface.bounds.width,height:max(1,surface.bounds.height-58)),options:WebOptions(),url:url)
            view.delegate = self
            page = view
        } else { page?.load(url) }
        issue = nil
        if let page,page.superview == nil { surface.addSubview(page); surface.needsLayout = true }
        page?.focus()
    }
    func webViewDidChange(_ view: PacificWebView) {
        if let url = view.url,url.scheme=="https",let host = url.host,site != host { site = host }
        if back != view.canGoBack { back = view.canGoBack }
    }
    func webView(_ view: PacificWebView, didFail url: URL?, with error: WebError) {
        if error.code == -3 { return }
        if error.code == -20 {
            let message = NSAlert()
            message.messageText = "This action is unavailable in the Swift client."
            message.informativeText = "Use Browser for file transfers. Only HTTPS links are supported here."
            _ = message.runModal()
            return
        }
        view.removeFromSuperview()
        issue = error.isCertificate ? "The certificate could not be verified." : "The page could not load. Check the connection and reload."
    }
    func webViewDidCrash(_ view: PacificWebView,text:String) { view.removeFromSuperview(); issue = "The page closed unexpectedly. Reload to try again." }
    func webView(_ view: PacificWebView,open url:URL,in place:WebPlace) { visit(url) }
    func webView(_ view: PacificWebView,distrusts url:URL?,text:String,answer:@escaping (Bool)->Void) { answer(false) }
    func webView(_ view: PacificWebView,mayUse what:WebPermission,site:String,answer:@escaping (Bool)->Void) { answer(false) }
    func webView(_ view: PacificWebView,signInTo host:String,realm:String,answer:@escaping ((name:String,password:String)?)->Void) { answer(nil) }
}
extension NSMenu {
    @MainActor func item(_ name:String,_ key:String="",_ action:@escaping ()->Void) {
        addItem(withTitle:name,action:Selector { action() },keyEquivalent:key)
    }
}
