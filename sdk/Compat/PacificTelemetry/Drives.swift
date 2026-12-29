// The health of drives, as the drives themselves report it. UDisks asks them and needs no administrator rights for it.
import CPacific
import Foundation

public struct DriveHealth: Sendable, Identifiable {
	public enum Verdict: Int, Sendable { case unknown, good, watch, failing }
	public struct Reading: Sendable { public let name: String, value: String, verdict: Verdict, note: String? }
	public var id: String { device }
	public var device = "", model = "", kind = "", size: UInt64 = 0, solid = true, removable = false, mounted: [String] = []
	/// How much of its planned life is left, in percent.
	public var lifeLeft: Double?
	public var spare: Double?, temperature: Double?, written: UInt64?, read: UInt64?
	public var hours: Double?, starts: Int?, unsafeStops: Int?, mediaErrors: Int?, badSectors: Int?, cableErrors: Int?, warnings: [String] = []
	public var checked: Date?, test: String?, failing = false
	public init() {}

	public var verdict: Verdict {
		if failing || !warnings.isEmpty || (spare ?? 100) <= 10 { return .failing }
		if (lifeLeft ?? 100) <= 10 || (mediaErrors ?? 0) > 0 || (badSectors ?? 0) > 0 || (temperature ?? 0) >= 70 { return .watch }
		return lifeLeft == nil && temperature == nil && hours == nil ? .unknown : .good
	}
	/// In words, and why.
	public var summary: String {
		switch verdict {
		case .failing: return warnings.first ?? (failing ? "The drive says that it is failing. Copy your files now." : "The drive has almost no spare cells left.")
		case .watch: return (lifeLeft ?? 100) <= 10 ? "Most of its planned life is used." : (temperature ?? 0) >= 70 ? "It is very hot." : "It has found damaged places. Keep a backup."
		case .good: return "No problems found."
		case .unknown: return "This drive doesn't report its health."
		}
	}
	init(_ lines: [(String, String)]) {
		func first(_ k: String) -> String? { lines.first { $0.0 == k }?.1 }
		func number(_ k: String) -> Double? { first(k).flatMap { Double($0) } }
		device = first("Device") ?? ""; model = [first("Vendor") ?? "", first("Model") ?? ""].filter { !$0.isEmpty }.joined(separator: " "); kind = first("Kind") ?? first("ConnectionBus") ?? ""
		size = number("Size").map { UInt64($0) } ?? 0; solid = number("RotationRate") == 0; removable = first("Removable") == "1"; mounted = lines.filter { $0.0 == "Mounted" }.map(\.1)
		temperature = number("SmartTemperature").flatMap { $0 > 0 ? $0 - 273.15 : nil } // UDisks counts in kelvin
		hours = number("SmartPowerOnHours") ?? number("SmartPowerOnSeconds").map { $0 / 3600 }
		checked = number("SmartUpdated").flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }; test = first("SmartSelftestStatus"); failing = first("SmartFailing") == "1"
		badSectors = number("SmartNumBadSectors").flatMap { $0 >= 0 ? Int($0) : nil }
		warnings = (first("SmartCriticalWarning") ?? "").split(separator: ",").map { ["spare": "The drive has almost no spare cells left.", "temperature": "It is too hot or too cold.", "degraded": "The drive has become unreliable.", "readonly": "The drive only lets itself be read.", "volatile_mem": "The drive's safety supply has failed."][String($0).trimmingCharacters(in: .whitespaces)] ?? String($0) }
		// NVMe drives name their values.
		lifeLeft = number("percent_used").map { max(0, 100 - $0) }; spare = number("avail_spare")
		written = number("total_data_written").map { UInt64($0) }; read = number("total_data_read").map { UInt64($0) }
		starts = number("power_cycles").map { Int($0) }; unsafeStops = number("unsafe_shutdowns").map { Int($0) }; mediaErrors = number("media_errors").map { Int($0) }
		// SATA drives have numbered attributes: id, value now, worst value, limit, value with a unit, the unit, name
		for (_, v) in lines where v.contains(" ") {
			let w = v.split(separator: " ")
			guard w.count >= 7, let id = Int(w[0]), let now = Double(w[1]), let limit = Double(w[3]), let pretty = Double(w[4]) else { continue }
			if limit > 0, now <= limit { failing = true }
			switch (id, String(w[6])) {
			case (177, _), (173, _), (202, _), (231, _), (233, _): if solid, lifeLeft == nil { lifeLeft = now }
			case (12, _): starts = Int(pretty)
			case (199, _): cableErrors = Int(pretty)
			case (187, _): mediaErrors = Int(pretty)
			case (235, _) where model.contains("Samsung"): break
			case (241, "total-lbas-written"): written = Self.written(pretty)
			default: break
			}
		}
	}
	/// libatasmart takes this counter for units of 65,536 sectors and gives the result in thousandths of a megabyte. Samsung
	/// counts single sectors of 512 bytes, so this goes back to the counter first.
	static func written(_ pretty: Double) -> UInt64 { UInt64(pretty * 1e6 / 65536) }

	public static func all() -> [DriveHealth] {
		guard let p = pk_drives() else { return [] }
		defer { pk_free(p) }
		return parse(String(cString: p))
	}
	/// The text has a name and a value in each line, with a tab between them, and an empty line between two drives.
	public static func parse(_ text: String) -> [DriveHealth] {
		text.components(separatedBy: "\n\n").compactMap { block in
			let lines = block.split(separator: "\n").compactMap { l -> (String, String)? in l.firstIndex(of: "\t").map { (String(l[..<$0]), String(l[l.index(after: $0)...])) } }
			return lines.isEmpty ? nil : DriveHealth(lines)
		}.sorted { $0.device < $1.device }
	}
}
