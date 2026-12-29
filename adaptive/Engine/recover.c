/* pacific-adaptive-recover: takes back what the engine changed and could not take back itself. It is a program of its own, and
 * small, so that it works when the engine doesn't. systemd starts it at each login and after the engine ended, however it ended.
 *
 * Every open change is a file in the folder "open", which the engine writes before it changes anything:
 *     affinity
 *     FROM     which processors the programs could use before, 256 hex digits, the highest processor first
 *     TO       and which they can use now
 *     NUMBER   programs that had TO already. They are left alone. */
#define _GNU_SOURCE
#include <ctype.h>
#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <time.h>
#include <unistd.h>
#include "engine.h"

static bool mask(FILE *f, uint64_t m[PAE_WORDS]) {
	char line[300];
	if (!fgets(line, sizeof line, f) || strspn(line, "0123456789abcdef") != PAE_WORDS * 16)
		return false;
	bool any = false;
	for (int w = 0; w < PAE_WORDS; w++) {
		char part[17] = {0};
		memcpy(part, line + (PAE_WORDS - 1 - w) * 16, 16);
		any |= !!(m[w] = strtoull(part, NULL, 16));
	}
	return any;
}
int main(int count, char **words) {
	char folder[3000], path[4000], done[4000];
	const char *own = getenv("PACIFIC_ADAPTIVE_HOME"), *home = getenv("HOME");
	if (own && *own == '/')
		snprintf(folder, sizeof folder, "%s", own);
	else if (home && *home == '/')
		snprintf(folder, sizeof folder, "%s/.local/state/pacific-adaptive", home);
	else
		return 1;
	snprintf(path, sizeof path, "%s/open", folder);
	DIR *d = opendir(path);
	if (!d)
		return 0; /* nothing was ever changed */
	int failed = 0;
	for (struct dirent *e; (e = readdir(d));) {
		if (!isalnum((unsigned char)*e->d_name) || strstr(e->d_name, ".new"))
			continue;
		snprintf(path, sizeof path, "%s/open/%s", folder, e->d_name);
		FILE *f = fopen(path, "re");
		char kind[32] = "";
		uint64_t from[PAE_WORDS], to[PAE_WORDS];
		int before[512], known = 0, threads = 0;
		bool good = f && fgets(kind, sizeof kind, f) && !strcmp(kind, "affinity\n") && mask(f, from) && mask(f, to);
		while (good && known < 512 && fscanf(f, "%d", &before[known]) == 1)
			known++;
		if (f)
			fclose(f);
		if (good) {
			DIR *all = opendir("/proc");
			for (struct dirent *p; all && (p = readdir(all));) {
				int pid = atoi(p->d_name);
				bool leave = pid <= 0 || !pae_is_mine(pid);
				for (int i = 0; !leave && i < known; i++)
					leave = before[i] == pid;
				int n = leave ? 0 : pae_affinity_set(pid, to, from);
				threads += n > 0 ? n : 0;
			}
			if (all)
				closedir(all);
		}
		if (!good) { /* kept for a look, and out of the way */
			snprintf(done, sizeof done, "%s/unreadable-%s", folder, e->d_name);
			failed |= rename(path, done) != 0;
		} else if (unlink(path))
			failed = 1;
		char line[512];
		snprintf(line, sizeof line, "{\"time\":%ld,\"what\":\"%s\",\"id\":\"%.60s\",\"by\":\"recovery\",\"threads\":%d}\n", (long)time(NULL), good ? "undone" : "unreadable", e->d_name, threads);
		snprintf(done, sizeof done, "%s/journal.jsonl", folder);
		pae_append(done, line);
		printf("%s: %s, %d threads\n", e->d_name, good ? "taken back" : "can't be read", threads);
	}
	closedir(d);
	return failed;
}
