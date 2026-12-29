import SwiftUI
import PacificWeb

struct Article: Decodable, Sendable {
    struct Block: Decodable, Sendable { let text: String, heading: Bool, href: URL? }
    let title: String, url: URL, blocks: [Block]
}

@MainActor final class Reader {
    private(set) var article: Article?
    private var process: Process?
    private var generation = 0
    private(set) var active = false
    var busy: Bool { active && article == nil }
    var scale: CGFloat = 1

    func stop() {
        generation &+= 1
        active = false
        article = nil
        if let process, process.isRunning { process.terminate() }
        process = nil
    }

    func load(_ address: URL, page: PacificWebView?, done: @escaping (Article?) -> Void) {
        stop()
        active = true
        let token = generation
        guard let page else { extract(address, html: nil, done: done); return }
        // Keep the live document, its scroll position and any signed-in content in this tab.
        page.run("""
            (() => {
              const root = document.querySelector('article') || document.querySelector('main') || document.body;
              if (!root) return null;
              const copy = root.cloneNode(true);
              copy.querySelectorAll('script,style,noscript,template,svg,nav,form').forEach(e => e.remove());
              return ((document.querySelector('title')?.outerHTML || '') + copy.outerHTML).slice(0, 1048576);
            })()
            """) { [weak self] value, _ in
            guard let self, self.generation == token else { return }
            guard let html = value as? String, html.utf8.count <= 2097152 else { done(nil); return }
            self.extract(address, html: html, done: done)
        }
    }

    private func extract(_ address: URL, html: String?, done: @escaping (Article?) -> Void) {
        let job = Process(), input = Pipe(), output = Pipe()
        guard let exe = try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe") else { done(nil); return }
        job.executableURL = URL(fileURLWithPath: exe).deletingLastPathComponent().appendingPathComponent("tern-reader")
        if html != nil { job.arguments = ["--snapshot"] }
        job.standardInput = input
        job.standardOutput = output
        job.standardError = FileHandle.nullDevice
        do { try job.run() } catch { done(nil); return }
        process = job
        let data = Data((address.absoluteString + (html.map { "\n" + $0 } ?? "")).utf8)
        Task.detached { [weak self] in
            try? input.fileHandleForWriting.write(contentsOf: data)
            try? input.fileHandleForWriting.close()
            let bytes = output.fileHandleForReading.readDataToEndOfFile()
            job.waitUntilExit()
            let result = job.terminationStatus == 0 ? try? JSONDecoder().decode(Article.self, from: bytes) : nil
            await MainActor.run { [weak self] in
                guard let self, self.process === job else { return }
                self.process = nil
                self.article = result
                done(result)
            }
        }
    }
}

@MainActor struct Reading: View {
    unowned let browser: Browser
    let article: Article
    var body: some View {
        let scale = browser.current.reader.scale
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                Label("Reader  ·  " + (article.url.host ?? ""), systemImage: "doc.text").foregroundStyle(.secondary)
                Text(verbatim: article.title).font(.system(size: 28 * scale, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                if article.blocks.isEmpty { Text("No article text found. Exit Reader to use the full page.") }
                ForEach(article.blocks.indices, id: \.self) { i in
                    let block = article.blocks[i]
                    if let url = block.href {
                        Button(action: { browser.visit(url) }) {
                            Text(verbatim: block.text).font(.system(size: 16 * scale)).foregroundColor(.blue)
                                .fixedSize(horizontal: false, vertical: true)
                        }.buttonStyle(.plain).help(url.absoluteString)
                    } else if !(block.heading && block.text == article.title) {
                        Text(verbatim: block.text).font(.system(size: (block.heading ? 20 : 16) * scale,
                                                       weight: block.heading ? .semibold : .regular))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.frame(maxWidth: 690, alignment: .leading).padding(32).frame(maxWidth: .infinity)
        }.id(article.url.absoluteString)
    }
}
