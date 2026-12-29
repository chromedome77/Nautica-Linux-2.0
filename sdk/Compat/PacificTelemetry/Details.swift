// More about one program, read when somebody asks.
import CPacific
import Foundation

public struct ProcessDetails: Sendable {
	public struct Open: Sendable { public let number: Int, name: String; public var kind: String { name.hasPrefix("socket:") ? "Socket" : name.hasPrefix("pipe:") ? "Pipe" : name.hasPrefix("anon_inode:") ? "Event" : name.hasPrefix("/dev/") ? "Device" : name.hasPrefix("/memfd:") ? "Memory" : "File" } }
	public var group = 0, session = 0, nice = 0, resident: UInt64 = 0, shared: UInt64 = 0, own: UInt64 = 0, swapped: UInt64 = 0, virtual: UInt64 = 0
	/// Its memory, with a fair part of what it shares with others. Only known for the person's own programs.
	public var proportional: UInt64?
	public var faults: UInt64 = 0, pageIns: UInt64 = 0, switches: UInt64 = 0, started = Date(), open: [Open]?, folder: String?
	public init?(_ pid: Int32) {
		let f = Files(), base = "/proc/\(pid)/"
		guard pid > 0, f.open(base + "stat"), let end = f.last(41) else { return nil }
		let w = String(decoding: f.bytes[(end + 2)...], as: UTF8.self).split(separator: " ")
		guard w.count > 20 else { return nil }
		group = Int(w[2]) ?? 0; session = Int(w[3]) ?? 0; faults = UInt64(w[7]) ?? 0; pageIns = UInt64(w[9]) ?? 0; nice = Int(w[16]) ?? 0
		var now = timespec(); clock_gettime(CLOCK_BOOTTIME, &now)
		started = Date(timeIntervalSinceNow: (Double(w[19]) ?? 0) / Double(sysconf(Int32(_SC_CLK_TCK))) - Double(now.tv_sec))
		if f.open(base + "status") {
			func kb(_ s: StaticString) -> UInt64 { (f.value(s) ?? 0) * 1024 }
			resident = kb("VmRSS:"); own = kb("RssAnon:"); shared = kb("RssFile:") + kb("RssShmem:"); swapped = kb("VmSwap:"); virtual = kb("VmSize:")
		}
		for t in numbered(base + "task") where f.open(base + "task/\(t)/status") { switches += (f.value("voluntary_ctxt_switches:") ?? 0) + (f.value("nonvoluntary_ctxt_switches:") ?? 0) }
		if f.open(base + "smaps_rollup") { proportional = f.value("Pss:").map { $0 * 1024 } }
		folder = link(base + "cwd")
		if access(base + "fd", R_OK | X_OK) == 0 { open = numbered(base + "fd").sorted().compactMap { n in link(base + "fd/\(n)").map { Open(number: Int(n), name: $0) } } }
	}
	/// When a program began, in seconds after the computer. Two programs with the same number differ in this.
	public static func began(_ pid: Int32) -> Double? {
		let f = Files()
		guard f.open("/proc/\(pid)/stat"), let end = f.last(41) else { return nil }
		let w = String(decoding: f.bytes[(end + 2)...], as: UTF8.self).split(separator: " ")
		return w.count > 19 ? Double(w[19]).map { $0 / Double(sysconf(Int32(_SC_CLK_TCK))) } : nil
	}
}
