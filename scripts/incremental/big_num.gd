class_name BigNum
extends RefCounted

## IEEE-754 double-precision (float) formatter and O(1) geometric cost solver
## for Incremental Demolition numbers up to ~1e308.

const SUFFIXES: PackedStringArray = [
	"", "K", "M", "B", "T",
	"Qa", "Qi", "Sx", "Sp", "Oc", "No",
	"Dc", "Ud", "Dd", "Td", "Qad", "Qid", "Sxd", "Spd", "Ocd", "Nod",
	"Vg", "Uvg", "Dvg", "Tvg", "Qavg", "Qivg", "Sxvg", "Spvg", "Ocvg", "Novg",
	"Tg"
]


static func fmt(v: float) -> String:
	if is_nan(v):
		return "0"
	if is_inf(v):
		return "INF"
	var neg: bool = v < 0.0
	var av: float = absf(v)
	if av < 1000.0:
		var iv: int = int(floor(av + 0.0001))
		return ("-%d" % iv) if neg else ("%d" % iv)

	var exp3: int = int(floor(log(av) / log(1000.0)))
	if exp3 < 0:
		exp3 = 0
	var scaled: float = av / pow(1000.0, float(exp3))
	if scaled >= 999.95:
		scaled /= 1000.0
		exp3 += 1

	var prefix: String = "-" if neg else ""
	if exp3 < SUFFIXES.size():
		var suf: String = SUFFIXES[exp3]
		if scaled < 10.0:
			return "%s%.2f%s" % [prefix, scaled, suf]
		elif scaled < 100.0:
			return "%s%.1f%s" % [prefix, scaled, suf]
		else:
			return "%s%.0f%s" % [prefix, scaled, suf]

	var exp10: int = int(floor(log(av) / log(10.0)))
	var mant: float = av / pow(10.0, float(exp10))
	return "%s%.2fe%d" % [prefix, mant, exp10]


static func fmt_rate(v: float) -> String:
	if is_nan(v) or v <= 0.001:
		return "+0/s"
	if v < 10.0:
		return "+%.1f/s" % v
	if v < 1000.0:
		return "+%.0f/s" % v
	return "+%s/s" % fmt(v)


static func fmt_duration(sec: float) -> String:
	var s: int = maxi(0, int(floor(sec)))
	if s < 60:
		return "%ds" % s
	var m: int = s / 60
	var rem_s: int = s % 60
	if m < 60:
		return "%dm %02ds" % [m, rem_s]
	var h: int = m / 60
	var rem_m: int = m % 60
	return "%dh %02dm" % [h, rem_m]


static func cost_of_n(base_cost: float, growth: float, owned: int, count: int) -> float:
	if count <= 0:
		return 0.0
	var b: float = maxf(0.0, base_cost)
	if absf(growth - 1.0) < 1e-6:
		return b * float(count)
	var first: float = b * pow(growth, float(maxi(0, owned)))
	if count == 1:
		return first
	var total: float = first * (pow(growth, float(count)) - 1.0) / (growth - 1.0)
	return total


static func max_affordable(
	base_cost: float,
	growth: float,
	owned: int,
	currency: float,
	max_cap: int = 100000
) -> int:
	if currency <= 0.0 or max_cap <= 0:
		return 0
	var b: float = maxf(1e-9, base_cost)
	if absf(growth - 1.0) < 1e-6:
		return mini(max_cap, int(floor(currency / b)))
	var first: float = b * pow(growth, float(maxi(0, owned)))
	if currency + 1e-6 < first:
		return 0
	var ratio: float = (currency * (growth - 1.0)) / first + 1.0
	if ratio <= 1.0:
		return 0
	var n: int = int(floor(log(ratio) / log(growth)))
	n = clampi(n, 0, max_cap)
	while n > 0 and cost_of_n(b, growth, owned, n) > currency * 1.0000001:
		n -= 1
	while n < max_cap and cost_of_n(b, growth, owned, n + 1) <= currency * 1.0000001:
		n += 1
	return n
