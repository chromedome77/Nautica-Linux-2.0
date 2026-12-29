// Four pictures that the engine's own tasks draw.
import SwiftUI
import AppKit

struct Scenes: View {
	@EnvironmentObject private var bench: Bench
	private static let words = ["Architecture": ("Architectural rendering", "Drawn with Vulkan: 96 lamps, a sun with soft shadows, a polished floor that reflects, and marble made by a formula."), "Particles": ("Particle simulation", "60,000 lights circle around two heavy centres that pull at all of them."),
	                            "Photo": ("Photographic processing", "Left what a camera sees, with one colour for each pixel. Right after development, noise reduction, sharpening and colours."), "Desktop": ("Desktop compositing", "Windows with shadows, round corners, blur behind glass, and an alphabet of our own.")]
	var body: some View {
		ScrollView {
			LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], spacing: 20) {
				ForEach(bench.scenes, id: \.self) { url in
					let about = Self.words[url.deletingPathExtension().lastPathComponent] ?? ("", "")
					VStack(alignment: .leading, spacing: 6) {
						if let image = NSImage(contentsOf: url) { Image(nsImage: image).resizable().aspectRatio(16 / 9, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 10)) }
						Text(about.0).font(.headline)
						Text(about.1).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
					}
					.contextMenu { Button("Open") { NSWorkspace.shared.open(url) } }
				}
			}
			.padding(24)
			if bench.scenes.isEmpty { ProgressView("Drawing…").padding(40).frame(maxWidth: .infinity) }
		}
		.onAppear { bench.draw() }
	}
}
