import SwiftUI
import AppKit
import Foundation
import CoreGraphics

struct AttachmentStrip: View {
    let files: [Attachment]
    var remove: ((UUID) -> Void)? = nil

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(files) { file in
                    AttachmentCard(file: file, remove: remove)
                }
            }
        }.frame(height: 62)
    }
}

private struct AttachmentCard: View {
    let file: Attachment
    let remove: ((UUID) -> Void)?
    @State private var preview: NSImage?
    @State private var showing = false

    private var format: String { (file.name as NSString).pathExtension.uppercased() }
    private var icon: (String, Color) {
        switch file.kind {
        case .image: return ("photo", .blue)
        case .audio: return ("waveform", .purple)
        case .skill, .mention: return ("paperclip", .blue)
        case .file:
            switch format {
            case "PDF": return ("doc.richtext", .red)
            case "CSV", "XLS", "XLSX", "ODS": return ("tablecells", .green)
            case "PPT", "PPTX", "KEY": return ("rectangle.stack", .orange)
            default: return ("doc.text", .blue)
            }
        }
    }
    private var details: String {
        if file.path != nil && file.bytes == nil { return "File unavailable" }
        let kind = format.isEmpty || format.count > 8 ? String(describing: file.kind).capitalized : format
        let size = file.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        var parts = [kind]
        if let size { parts.append(size) }
        if file.kind == .file && file.path != nil { parts.append("Local") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 4) {
            Button { showing = true } label: {
                HStack(spacing: 10) {
                    if let preview {
                        Image(nsImage: preview).resizable().scaledToFill()
                            .frame(width: 42, height: 42).clipped().cornerRadius(7)
                    } else {
                        Image(systemName: icon.0).font(.system(size: 22)).foregroundStyle(icon.1)
                            .frame(width: 42, height: 42).background(icon.1.opacity(0.12)).cornerRadius(7)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: file.name).font(.system(size: 13, weight: .semibold))
                            .lineLimit(1).truncationMode(.middle)
                        Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }.frame(width: 148, alignment: .leading)
                }
            }.buttonStyle(.plain)
             .help(Text(verbatim: file.path ?? file.name))
             .popover(isPresented: $showing, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    if let preview {
                        Image(nsImage: preview).resizable().scaledToFit().frame(width: 330, height: 210)
                    }
                    Text(verbatim: file.name).font(.headline).lineLimit(3)
                    Text(details).foregroundStyle(.secondary)
                    if let path = file.path {
                        Text(verbatim: path).font(.callout).lineLimit(5).fixedSize(horizontal: false, vertical: true)
                    }
                    if file.kind == .file && file.path != nil {
                        Text("Shared by local path. Codex needs read access to this file.").font(.caption)
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }.frame(width: 330, alignment: .leading).padding(16)
             }
            if let remove {
                Button { remove(file.id) } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 16))
                        .foregroundStyle(.secondary).frame(width: 26, height: 32)
                }.buttonStyle(.plain).help(Text(verbatim: "Remove " + file.name))
            }
        }.padding(7).background(Color.gray.opacity(0.12)).cornerRadius(11)
         .onAppear { loadPreview() }
    }

    // Keep only a small preview per visible card. Decode one picture at a time off the UI thread.
    private static let thumbnails = DispatchQueue(label: "pacific.codex.thumbnails", qos: .userInitiated)
    private func loadPreview() {
        guard file.kind == .image, file.bytes != nil, preview == nil else { return }
        let source = file
        Self.thumbnails.async {
            let image: NSImage?
            if let data = source.inlineImage { image = NSImage(data: data) }
            else if let path = source.path { image = NSImage(contentsOfFile: path) }
            else { return }
            guard let bitmap = image?.representations.first as? NSBitmapImageRep, let pixels = bitmap.cgImage else { return }
            let scale = min(1, 660.0 / Double(max(pixels.width, pixels.height)))
            guard let small = pixels._sized(max(1, Int(Double(pixels.width) * scale)),
                                            max(1, Int(Double(pixels.height) * scale))) else { return }
            DispatchQueue.main.async { preview = NSImage(cgImage: small, size: .zero) }
        }
    }
}
