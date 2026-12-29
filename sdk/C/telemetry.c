/* telemetry.c - what telemetry.h promises. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <gio/gio.h>
#include <linux/inet_diag.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <linux/sock_diag.h>
#include <linux/tcp.h>
#include <netinet/in.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#include "telemetry.h"
#define API __attribute__((visibility("default")))

/* ---------------------------------------------------------------- graphics cards */
/* The part of nvml.h that is used here. Its layout is fixed for each function's version. */
typedef void *Card;
typedef struct { unsigned gpu, memory; } Rates;
typedef struct { unsigned version; unsigned long long total, reserved, free, used; } Memory;
typedef struct { unsigned pid; unsigned long long used; unsigned instance, compute; } Running;
typedef struct { unsigned pid; unsigned long long when; unsigned busy, memory, encoder, decoder; } Sample;
static struct {
	int (*init)(void), (*count)(unsigned *), (*card)(unsigned, Card *), (*name)(Card, char *, unsigned), (*driver)(char *, unsigned), (*rates)(Card, Rates *), (*memory)(Card, Memory *),
		(*temperature)(Card, int, unsigned *), (*power)(Card, unsigned *), (*limit)(Card, unsigned *), (*clock)(Card, int, unsigned *), (*fan)(Card, unsigned *),
		(*encoder)(Card, unsigned *, unsigned *), (*decoder)(Card, unsigned *, unsigned *), (*drawing)(Card, unsigned *, Running *), (*computing)(Card, unsigned *, Running *),
		(*samples)(Card, Sample *, unsigned *, unsigned long long);
} nv;

static bool nvidia(void) {
	static int state; /* 1 ready, -1 not here */
	if (state)
		return state > 0;
	state = -1;
	void *lib = access("/proc/driver/nvidia/version", R_OK) ? NULL : dlopen("libnvidia-ml.so.1", RTLD_NOW | RTLD_LOCAL);
	if (!lib)
		return false;
#define FIND(field, symbol) *(void **)&nv.field = dlsym(lib, symbol)
	FIND(init, "nvmlInit_v2"); FIND(count, "nvmlDeviceGetCount_v2"); FIND(card, "nvmlDeviceGetHandleByIndex_v2"); FIND(name, "nvmlDeviceGetName");
	FIND(driver, "nvmlSystemGetDriverVersion"); FIND(rates, "nvmlDeviceGetUtilizationRates"); FIND(memory, "nvmlDeviceGetMemoryInfo_v2");
	FIND(temperature, "nvmlDeviceGetTemperature"); FIND(power, "nvmlDeviceGetPowerUsage"); FIND(limit, "nvmlDeviceGetEnforcedPowerLimit");
	FIND(clock, "nvmlDeviceGetClockInfo"); FIND(fan, "nvmlDeviceGetFanSpeed"); FIND(encoder, "nvmlDeviceGetEncoderUtilization");
	FIND(decoder, "nvmlDeviceGetDecoderUtilization"); FIND(drawing, "nvmlDeviceGetGraphicsRunningProcesses_v3"); FIND(computing, "nvmlDeviceGetComputeRunningProcesses_v3");
	FIND(samples, "nvmlDeviceGetProcessUtilization");
	if (nv.init && nv.count && nv.card && !nv.init())
		state = 1;
	return state > 0;
}
static double number(int (*get)(Card, unsigned *), Card card, double scale) { unsigned v = 0; return get && !get(card, &v) ? v * scale : -1; }
static double average(int (*get)(Card, unsigned *, unsigned *), Card card) { unsigned v = 0, period = 0; return get && !get(card, &v, &period) ? v : -1; }

API int32_t pk_gpus(pk_gpu *cards, int32_t most) {
	unsigned count = 0;
	if (!nvidia() || nv.count(&count))
		return 0;
	int32_t found = 0;
	for (unsigned n = 0; n < count && found < most; n++) {
		Card card;
		if (nv.card(n, &card))
			continue;
		pk_gpu *g = cards + found++;
		*g = (pk_gpu){ .busy = -1, .memory_busy = -1, .memory_used = -1, .memory_total = -1, .temperature = -1, .clock = -1, .memory_clock = -1 };
		if (nv.name) nv.name(card, g->name, sizeof g->name);
		if (nv.driver) nv.driver(g->driver, sizeof g->driver);
		Rates r;
		if (nv.rates && !nv.rates(card, &r))
			g->busy = r.gpu, g->memory_busy = r.memory;
		Memory m = { .version = sizeof(Memory) | 2u << 24 };
		if (nv.memory && !nv.memory(card, &m))
			g->memory_used = (double)m.used, g->memory_total = (double)m.total;
		unsigned v;
		if (nv.temperature && !nv.temperature(card, 0, &v)) g->temperature = v;
		if (nv.clock && !nv.clock(card, 0, &v)) g->clock = v;
		if (nv.clock && !nv.clock(card, 2, &v)) g->memory_clock = v;
		g->power = number(nv.power, card, .001), g->power_limit = number(nv.limit, card, .001), g->fan = number(nv.fan, card, 1);
		g->encoder = average(nv.encoder, card), g->decoder = average(nv.decoder, card);
	}
	return found;
}

static int32_t place(pk_gpu_process *found, int32_t *count, int32_t most, unsigned pid, int32_t card) {
	for (int32_t n = 0; n < *count; n++)
		if (found[n].pid == (int32_t)pid)
			return n;
	if (*count == most)
		return -1;
	found[*count] = (pk_gpu_process){ (int32_t)pid, card, -1, -1 };
	return (*count)++;
}
API int32_t pk_gpu_processes(int32_t index, uint64_t *since, pk_gpu_process *found, int32_t most) {
	Card card;
	if (!nvidia() || nv.card((unsigned)index, &card))
		return 0;
	int32_t count = 0;
	int (*lists[2])(Card, unsigned *, Running *) = { nv.drawing, nv.computing };
	for (int kind = 0; kind < 2; kind++) {
		Running running[256];
		unsigned n = G_N_ELEMENTS(running);
		if (!lists[kind] || lists[kind](card, &n, running))
			continue;
		for (unsigned i = 0; i < n; i++) {
			int32_t at = place(found, &count, most, running[i].pid, index);
			if (at >= 0 && running[i].used != ~0ull)
				found[at].memory = MAX(found[at].memory, (double)running[i].used); /* one in both lists is the same memory */
		}
	}
	Sample samples[1024];
	unsigned n = G_N_ELEMENTS(samples);
	if (nv.samples && !nv.samples(card, samples, &n, *since))
		for (unsigned i = 0; i < n; i++) {
			if (samples[i].when <= *since || samples[i].busy > 100)
				continue;
			int32_t at = place(found, &count, most, samples[i].pid, index);
			if (at >= 0)
				found[at].busy = MAX(0, found[at].busy) + samples[i].busy; /* the driver gives one mean for each program */
		}
	for (unsigned i = 0; i < n && i < G_N_ELEMENTS(samples); i++)
		*since = MAX(*since, samples[i].when);
	return count;
}

/* ---------------------------------------------------------------- connections */
API int32_t pk_connections(pk_connection *found, int32_t most) {
	int file = socket(AF_NETLINK, SOCK_DGRAM | SOCK_CLOEXEC, NETLINK_SOCK_DIAG);
	if (file < 0)
		return 0;
	setsockopt(file, SOL_SOCKET, SO_RCVTIMEO, &(struct timeval){ .tv_usec = 500000 }, sizeof(struct timeval));
	int32_t count = 0;
	g_autofree char *answer = g_malloc(1 << 18);
	for (int family = 0; family < 2; family++) {
		struct { struct nlmsghdr head; struct inet_diag_req_v2 ask; } request = {
			{ .nlmsg_len = sizeof request, .nlmsg_type = SOCK_DIAG_BY_FAMILY, .nlmsg_flags = NLM_F_REQUEST | NLM_F_DUMP },
			{ .sdiag_family = family ? AF_INET6 : AF_INET, .sdiag_protocol = IPPROTO_TCP, .idiag_ext = 1 << (INET_DIAG_INFO - 1), .idiag_states = ~(1u << 10) /* all but listening */ } };
		if (send(file, &request, sizeof request, 0) < 0)
			break;
		for (bool more = true; more;) {
			ssize_t length = recv(file, answer, 1 << 18, 0);
			if (length <= 0)
				break;
			for (struct nlmsghdr *m = (struct nlmsghdr *)answer; NLMSG_OK(m, length); m = NLMSG_NEXT(m, length)) {
				if (m->nlmsg_type == NLMSG_DONE || m->nlmsg_type == NLMSG_ERROR) {
					more = false;
					break;
				}
				struct inet_diag_msg *s = NLMSG_DATA(m);
				int rest = (int)(m->nlmsg_len - NLMSG_LENGTH(sizeof *s));
				for (struct rtattr *a = (struct rtattr *)(s + 1); RTA_OK(a, rest); a = RTA_NEXT(a, rest)) {
					if (a->rta_type != INET_DIAG_INFO || !s->idiag_inode || count == most)
						continue;
					struct tcp_info info = { 0 }; /* an older kernel gives a shorter one */
					memcpy(&info, RTA_DATA(a), MIN(sizeof info, RTA_PAYLOAD(a)));
					found[count++] = (pk_connection){ s->idiag_inode, info.tcpi_bytes_acked, info.tcpi_bytes_received, info.tcpi_segs_out, info.tcpi_segs_in };
				}
			}
		}
	}
	close(file);
	return count;
}

/* ---------------------------------------------------------------- services */
static void put(GString *out, const char *name, const char *value) {
	g_string_append_printf(out, "%s\t", name);
	for (const char *c = value; *c; c++)
		g_string_append_c(out, *c == '\n' || *c == '\t' ? ' ' : *c);
	g_string_append_c(out, '\n');
}
static double amount(GVariant *v) {
	switch (g_variant_classify(v)) {
	case G_VARIANT_CLASS_BYTE: return g_variant_get_byte(v);
	case G_VARIANT_CLASS_BOOLEAN: return g_variant_get_boolean(v);
	case G_VARIANT_CLASS_INT32: return g_variant_get_int32(v);
	case G_VARIANT_CLASS_UINT16: return g_variant_get_uint16(v);
	case G_VARIANT_CLASS_UINT32: return g_variant_get_uint32(v);
	case G_VARIANT_CLASS_INT64: return (double)g_variant_get_int64(v);
	case G_VARIANT_CLASS_UINT64: return (double)g_variant_get_uint64(v);
	case G_VARIANT_CLASS_DOUBLE: return g_variant_get_double(v);
	default: return 0;
	}
}
static void copy(GString *out, GVariant *from, const char *const *names) { /* a{sv}: those that are there, under the same names */
	for (; *names; names++) {
		g_autoptr(GVariant) v = g_variant_lookup_value(from, *names, NULL);
		if (!v)
			continue;
		char digits[G_ASCII_DTOSTR_BUF_SIZE];
		if (g_variant_is_of_type(v, G_VARIANT_TYPE_STRING))
			put(out, *names, g_variant_get_string(v, NULL));
		else if (g_variant_is_of_type(v, G_VARIANT_TYPE_STRING_ARRAY)) {
			g_autofree const char **all = g_variant_get_strv(v, NULL);
			g_autofree char *line = g_strjoinv(", ", (char **)all);
			put(out, *names, line);
		} else if (g_variant_is_of_type(v, G_VARIANT_TYPE("aq"))) {
			gsize count = 0;
			const uint16_t *all = g_variant_get_fixed_array(v, &count, sizeof *all);
			for (gsize n = 0; n < count; n++)
				if (all[n])
					put(out, *names, g_ascii_dtostr(digits, sizeof digits, all[n]));
		} else
			put(out, *names, g_ascii_dtostr(digits, sizeof digits, amount(v)));
	}
}
static GVariant *call(GDBusConnection *bus, const char *to, const char *path, const char *interface, const char *method, GVariant *with, const char *type) {
	return g_dbus_connection_call_sync(bus, to, path, interface, method, with, G_VARIANT_TYPE(type), G_DBUS_CALL_FLAGS_NONE, 5000, NULL, NULL);
}
#define UD "org.freedesktop.UDisks2"
API char *pk_drives(void) {
	GString *out = g_string_new(NULL);
	g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, NULL);
	g_autoptr(GVariant) all = bus ? call(bus, UD, "/org/freedesktop/UDisks2", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects", NULL, "(a{oa{sa{sv}}})") : NULL;
	if (!all)
		return g_string_free(out, FALSE);
	g_autoptr(GVariant) objects = g_variant_get_child_value(all, 0);
	GVariantIter each;
	const char *path;
	GVariant *parts;
	g_variant_iter_init(&each, objects);
	while (g_variant_iter_loop(&each, "{&o@a{sa{sv}}}", &path, &parts)) {
		g_autoptr(GVariant) drive = g_variant_lookup_value(parts, UD ".Drive", NULL), nvme = g_variant_lookup_value(parts, UD ".NVMe.Controller", NULL), ata = g_variant_lookup_value(parts, UD ".Drive.Ata", NULL);
		if (!drive)
			continue;
		copy(out, drive, (const char *[]){ "Vendor", "Model", "Size", "RotationRate", "ConnectionBus", "Removable", NULL });
		GVariantIter blocks;
		const char *name;
		GVariant *inner;
		g_variant_iter_init(&blocks, objects);
		while (g_variant_iter_loop(&blocks, "{&o@a{sa{sv}}}", &name, &inner)) {
			g_autoptr(GVariant) block = g_variant_lookup_value(inner, UD ".Block", NULL), part = g_variant_lookup_value(inner, UD ".Partition", NULL), files = g_variant_lookup_value(inner, UD ".Filesystem", NULL);
			const char *owner = "";
			if (!block || !g_variant_lookup(block, "Drive", "&o", &owner) || strcmp(owner, path))
				continue;
			if (!part)
				put(out, "Device", strrchr(name, '/') + 1);
			g_autoptr(GVariant) mounted = files ? g_variant_lookup_value(files, "MountPoints", G_VARIANT_TYPE_BYTESTRING_ARRAY) : NULL;
			g_autofree const char **points = mounted ? g_variant_get_bytestring_array(mounted, NULL) : NULL;
			for (const char **p = points; p && *p; p++)
				put(out, "Mounted", *p);
		}
		GVariant *nothing = g_variant_new_parsed("(@a{sv} {},)");
		if (nvme) {
			put(out, "Kind", "NVMe");
			copy(out, nvme, (const char *[]){ "SmartCriticalWarning", "SmartPowerOnHours", "SmartTemperature", "SmartUpdated", "SmartSelftestStatus", "State", NULL });
			g_autoptr(GVariant) answer = call(bus, UD, path, UD ".NVMe.Controller", "SmartGetAttributes", nothing, "(a{sv})");
			g_autoptr(GVariant) smart = answer ? g_variant_get_child_value(answer, 0) : NULL;
			if (smart)
				copy(out, smart, (const char *[]){ "avail_spare", "spare_thresh", "percent_used", "total_data_read", "total_data_written", "power_cycles", "unsafe_shutdowns", "media_errors",
					"num_err_log_entries", "temp_sensors", "wctemp", "cctemp", "warning_temp_time", "critical_temp_time", NULL });
		} else if (ata) {
			put(out, "Kind", "SATA");
			copy(out, ata, (const char *[]){ "SmartSupported", "SmartEnabled", "SmartFailing", "SmartTemperature", "SmartPowerOnSeconds", "SmartNumBadSectors", "SmartNumAttributesFailing", "SmartUpdated", "SmartSelftestStatus", NULL });
			g_autoptr(GVariant) answer = call(bus, UD, path, UD ".Drive.Ata", "SmartGetAttributes", nothing, "(a(ysqiiixia{sv}))");
			GVariantIter *list = NULL;
			if (answer)
				g_variant_get(answer, "(a(ysqiiixia{sv}))", &list);
			guchar id;
			const char *label;
			guint16 flags;
			int value, worst, least, unit;
			gint64 pretty;
			while (list && g_variant_iter_loop(list, "(y&sqiiixia{sv})", &id, &label, &flags, &value, &worst, &least, &pretty, &unit, NULL)) {
				g_autofree char *line = g_strdup_printf("%d %d %d %d %" G_GINT64_FORMAT " %d %s", id, value, worst, least, pretty, unit, label);
				put(out, "attribute", line);
			}
			g_clear_pointer(&list, g_variant_iter_free);
		} else
			g_variant_unref(g_variant_ref_sink(nothing));
		g_string_append_c(out, '\n');
	}
	return g_string_free(out, FALSE);
}

API char *pk_keeps_awake(void) {
	GString *out = g_string_new(NULL);
	g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, NULL);
	g_autoptr(GVariant) all = bus ? call(bus, "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "ListInhibitors", NULL, "(a(ssssuu))") : NULL;
	GVariantIter *list = NULL;
	if (all)
		g_variant_get(all, "(a(ssssuu))", &list);
	const char *what, *who, *why, *mode;
	unsigned uid, pid;
	while (list && g_variant_iter_loop(list, "(&s&s&s&suu)", &what, &who, &why, &mode, &uid, &pid)) {
		if (strcmp(mode, "block") || (!strstr(what, "sleep") && !strstr(what, "idle")))
			continue; /* "delay" only asks for a moment before it happens */
		g_autofree char *number = g_strdup_printf("%u", pid);
		put(out, "pid", number), put(out, "who", who), put(out, "why", why);
		g_string_append_c(out, '\n');
	}
	g_clear_pointer(&list, g_variant_iter_free);
	return g_string_free(out, FALSE);
}
