// What is measured, and what the numbers mean.
import SwiftUI

struct About: View {
	static let groups: [(String, String)] = [
		("Single-Core and Multi-Core", "Prime numbers, compression, sorting, text, checksums, finding ways, small tasks shared by all cores, ray tracing, image convolution, gravity, matrices, heat and Fourier transforms."),
		("OpenCL", "Checksums, ray tracing, Gaussian blur, particles, matrices, heat, Fourier transforms and free convolution. Transfers are shown, but don’t count."),
		("Vulkan", "Particles, matrices, heat and Gaussian blur with Vulkan 1.3."),
		("Photography", "RAW development, sharpening, noise reduction, colour transformation, HDR merging and lens correction."),
		("Videography", "Frame scaling, motion estimation, colour grading, and encoding and decoding with a small codec of our own."),
		("3D & Animation", "Mesh subdivision, tessellation, cutting solids out of solids, geometry, skeletons, inverse kinematics, colliding balls and cloth."),
		("2D Desktop", "Letters, transparency, blur, scrolling, window resizing and compositing, drawn by one fast core."),
		("Gaming", "Pictures of 2560 × 1440 pixels: 96 lamps, soft shadows, reflections, the whole scene, texture sampling and 20,000 draw calls."),
		("Memory", "Reading, writing and copying with all cores, the time until memory and caches answer, and allocation."),
		("Storage", "Large and random reading and writing, listing files and a cache of thumbnails. Each run writes about 3 GB into files of its own in ~/.cache/PacificBench, and deletes them."),
		("UI Latency", "The time from drawing a picture of this window until it is on the screen, as the desktop reports it. Dropped are the refreshes of the screen that showed no new picture, although the window draws as often as it can.")]
	static let method: [(String, String)] = [
		("Our own tasks", "Every task is written for PacificBench in C++, OpenCL and Vulkan, with the same data on every computer. No other benchmark is inside. The app itself is written in Swift."),
		("The score", "1,000 points are what one fast core of an Intel Core Ultra 7 265KF does. Twice the points mean twice the speed. A score is the geometric mean of its tasks, so none counts more than another. OpenCL and Vulkan use this scale too, but Vulkan has only four of OpenCL’s eight tasks. So don’t compare these two scores: the line under Vulkan says how both do in the tasks they share. Gaming, memory and storage have no single core to compare with, so there 10,000 points are the whole reference computer, with a GeForce RTX 5080 and a Samsung 980."),
		("How it measures", "Each task runs three times, and the best counts, because other programs can only make a task slower."),
		("Are the answers right?", "Every core must give the same answer each time, and the graphics card must agree with the processor. A result with a wrong answer is marked. The engine also has 53 checks against known or simpler answers: bench check."),
		("Other computers", "The lists under Compare are published results for the same chips, from Blender Open Data and from articles about Geekbench 6. They were not measured with this app.")]
	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 18) {
				ForEach(Self.method, id: \.0) { p in VStack(alignment: .leading, spacing: 5) { Text(p.0).font(.headline); Text(p.1).fixedSize(horizontal: false, vertical: true) } }
				Text("What is measured").font(.headline)
				ForEach(Self.groups, id: \.0) { g in
					HStack(alignment: .firstTextBaseline, spacing: 14) { Text(g.0).fontWeight(.medium).frame(width: 190, alignment: .leading); Text(g.1).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
				}
			}
			.padding(24).frame(maxWidth: 760, alignment: .leading)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}
