// Published results of other computers. None of them was measured with PacificBench: each list has a unit of its own, and only numbers of one list may be compared.
import Foundation

enum Family { case pc, mac, laptop }
struct Other: Identifiable { let name: String, value: Double, family: Family, runs: Int?; var id: String { name } }

struct Comparison: Identifiable {
	let what: String, source: String, unit: String, note: String, links: [(String, String)], entries: [Other]
	var id: String { what + source }
	/// The entry for a chip with this name, as this computer calls it.
	func mine(_ name: String) -> Other? { name.isEmpty ? nil : entries.first { name.hasSuffix($0.name) } }
}

private func list(_ all: [(String, Double, Family, Int?)]) -> [Other] { all.map { Other(name: $0.0, value: $0.1, family: $0.2, runs: $0.3) }.sorted { $0.value > $1.value } }
private let blender = "The middle result of all that people sent to Blender Open Data with Blender 4.5, read on 24 December 2026. It counts how much of three 3D scenes a computer renders in a minute. Each graphics card uses its own best interface: OptiX, HIP, oneAPI or Metal."
private let press = "Geekbench 6 results that articles reported, partly single runs before a chip was sold, so a few percent mean little. Geekbench 7 counts differently and is left out."
private let open = [("Blender Open Data", "https://opendata.blender.org")]
private let articles = [("MacRumors, M5", "https://www.macrumors.com/2025/10/17/m5-chip-macbook-pro-geekbench-benchmark/"), ("MacRumors, M5 Max", "https://www.macrumors.com/2026/03/05/m5-max-geekbench-benchmarks/"),
                        ("Wccftech, M5 Max", "https://wccftech.com/m5-max-18-core-cpu-first-benchmark-comparison-against-m4-max-and-m3-ultra/"), ("Wccftech, 265KF", "https://wccftech.com/intel-core-ultra-7-265kf-arrow-lake-cpu-benchmarks-leak-fastest-single-core-performance/")]

let comparisons: [Comparison] = [
	Comparison(what: "One Core", source: "Geekbench 6", unit: "points", note: press, links: articles, entries: list([
		("Apple M5 Max", 4268, .mac, nil), ("Apple M5", 4263, .mac, nil), ("Apple M4 Max", 3914, .mac, nil), ("Apple M4 Pro", 3871, .mac, nil), ("Apple M4", 3784, .mac, nil),
		("AMD Ryzen 9 9950X3D", 3399, .pc, nil), ("AMD Ryzen 9 9950X", 3359, .pc, nil), ("AMD Ryzen 5 9600X", 3284, .pc, nil), ("Apple M3 Ultra", 3247, .mac, nil),
		("Intel Core Ultra 7 265KF", 3219, .pc, nil), ("Intel Core i9-14900K", 3088, .pc, nil), ("Intel Core i7-14700K", 2945, .pc, nil)])),
	Comparison(what: "All Cores", source: "Blender", unit: "samples per minute", note: blender, links: open, entries: list([
		("Apple M3 Ultra", 716.4, .mac, 27), ("AMD Ryzen 9 9950X3D", 663.1, .pc, 1325), ("AMD Ryzen 9 9950X", 625.4, .pc, 624), ("Apple M5 Max", 606.5, .mac, 8), ("Intel Core Ultra 9 285K", 562.0, .pc, 280),
		("Apple M5 Pro", 535.2, .mac, 7), ("Intel Core i9-14900K", 507.5, .pc, 275), ("Intel Core Ultra 7 265K", 478.0, .pc, 279), ("Intel Core Ultra 7 265KF", 475.9, .pc, 70), ("Apple M4 Max", 470.1, .mac, 134),
		("Apple M4 Pro", 343.6, .mac, 171), ("AMD Ryzen 7 9800X3D", 333.9, .pc, 1084), ("AMD Ryzen AI 9 HX 370", 300.2, .laptop, 76), ("Intel Core i7-12700K", 285.9, .pc, 120), ("Apple M5", 274.9, .mac, 51),
		("AMD Ryzen 7 7800X3D", 264.0, .pc, 362), ("AMD Ryzen 5 9600X", 262.7, .pc, 325), ("Apple M4", 223.5, .mac, 258), ("AMD Ryzen 5 5600X", 151.2, .pc, 244), ("Apple M3", 125.6, .mac, 50),
		("Intel Core Ultra 7 258V", 123.8, .laptop, 35), ("Apple M2", 112.1, .mac, 65), ("Apple M1", 95.4, .mac, 105)])),
	Comparison(what: "All Cores", source: "Geekbench 6", unit: "points", note: press, links: articles, entries: list([
		("Apple M5 Max", 29233, .mac, nil), ("Apple M3 Ultra", 27726, .mac, nil), ("Apple M4 Max", 25702, .mac, nil), ("Apple M4 Pro", 22490, .mac, nil), ("Intel Core i9-14900K", 20881, .pc, nil),
		("AMD Ryzen 9 9950X", 20550, .pc, nil), ("Intel Core Ultra 7 265KF", 19433, .pc, nil), ("Intel Core i7-14700K", 19269, .pc, nil), ("Apple M5", 17862, .mac, nil), ("Apple M4", 14731, .mac, nil),
		("AMD Ryzen 5 9600X", 14594, .pc, nil), ("Apple M3", 12020, .mac, nil), ("Apple M2", 9709, .mac, nil), ("Apple M1", 8342, .mac, nil)])),
	Comparison(what: "Graphics", source: "Blender", unit: "samples per minute", note: blender, links: open, entries: list([
		("GeForce RTX 5090", 14966.1, .pc, 1556), ("GeForce RTX 4090", 11061.5, .pc, 527), ("GeForce RTX 5080", 9140.0, .pc, 1448), ("GeForce RTX 4080 SUPER", 8419.2, .pc, 239), ("GeForce RTX 5090 Laptop GPU", 7880.1, .laptop, 156),
		("GeForce RTX 5070 Ti", 7589.0, .pc, 1416), ("Apple M3 Ultra, 80 cores", 7431.2, .mac, 7), ("Apple M5 Max, 40 cores", 7065.0, .mac, 6), ("GeForce RTX 5080 Laptop GPU", 6517.4, .laptop, 250), ("GeForce RTX 5070", 6173.5, .pc, 914),
		("Apple M4 Max, 40 cores", 5266.9, .mac, 124), ("GeForce RTX 3080", 4529.2, .pc, 579), ("Radeon RX 7900 XTX", 4328.7, .pc, 223), ("GeForce RTX 5060 Ti", 4309.3, .pc, 655), ("Radeon RX 9070 XT", 3279.2, .pc, 676),
		("GeForce RTX 4060", 3181.9, .pc, 439), ("Apple M4 Pro, 20 cores", 2569.1, .mac, 124), ("Intel Arc B580", 2373.1, .pc, 124), ("Apple M5, 10 cores", 1734.2, .mac, 33), ("Apple M4, 10 cores", 1080.6, .mac, 176),
		("Apple M1 Max, 32 cores", 955.5, .mac, 50), ("Apple M3, 10 cores", 914.6, .mac, 19), ("Apple M2, 10 cores", 353.4, .mac, 12), ("Apple M1, 8 cores", 260.4, .mac, 27)])),
	Comparison(what: "Graphics", source: "Geekbench 6", unit: "points, OpenCL", note: press + " These are results with OpenCL. Apple's chips reach more with Metal, which can't be compared with OpenCL.",
	           links: [("Wccftech, RTX 5090", "https://wccftech.com/nvidia-geforce-rtx-5090-37-percent-faster-rtx-4090-vulkan-16-percent-faster-opencl-tests/"), ("Wccftech, RTX 5070 Ti", "https://wccftech.com/nvidia-geforce-rtx-5070-ti-opencl-performance-leak-faster-than-4080-super-on-par-5080/"), ("Tom's Hardware, M5 Max", "https://www.tomshardware.com/pc-components/cpus/apples-18-core-m5-max-destroys-96-core-ryzen-threadripper-pro-9995wx-in-geekbench-gpu-performance-is-much-less-impressive")], entries: list([
		("GeForce RTX 5090", 367740, .pc, nil), ("GeForce RTX 4090", 317365, .pc, nil), ("GeForce RTX 5080", 259152, .pc, nil), ("GeForce RTX 5070 Ti", 248739, .pc, nil), ("GeForce RTX 4080 SUPER", 247567, .pc, nil),
		("GeForce RTX 4080", 239844, .pc, nil), ("GeForce RTX 4070 Ti SUPER", 223106, .pc, nil), ("Radeon RX 7900 XTX", 211584, .pc, nil), ("Apple M3 Ultra", 147719, .mac, nil), ("Apple M5 Max", 145412, .mac, nil)])),
]
