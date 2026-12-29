/* Pacific Browser's local file policy, shared by its chooser and Chromium client.
 * Keep separate from the normal file privileges of other PacificWeb apps. */
#pragma once
#include <glib.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

static inline gboolean browser_files(void) {
	return g_strcmp0(g_getenv("PACIFIC_APP_ID"), "org.pacific.WebBrowser") == 0;
}

static inline gboolean below_home(const char *path, const char *home) {
	size_t n = strlen(home);
	return n > 1 && !strncmp(path, home, n) && (path[n] == '/' || !path[n]) && !strstr(path + n, "/.");
}

/* Check the unmodified path and its actual target. For Save, only the final
 * name may be missing. A dangling symlink is never an unused file name. */
static inline gboolean below_root(const char *home, const char *path, gboolean folder, gboolean create) {
	if (!path || !home || !g_path_is_absolute(path) || strpbrk(path, "\r\n") || !below_home(path, home))
		return FALSE;
	g_autofree char *base = realpath(home, NULL);
	if (!base)
		return FALSE;
	g_autofree char *real = realpath(path, NULL);
	struct stat st;
	if (real) {
		if (!below_home(real, base) || stat(real, &st))
			return FALSE;
		return folder ? S_ISDIR(st.st_mode) : S_ISREG(st.st_mode);
	}
	if (!create || errno != ENOENT || !lstat(path, &st) || errno != ENOENT)
		return FALSE;
	g_autofree char *parent = g_path_get_dirname(path);
	g_autofree char *dir = realpath(parent, NULL);
	return dir && below_home(dir, base) && !stat(dir, &st) && S_ISDIR(st.st_mode);
}

static inline gboolean user_file(const char *path, gboolean folder, gboolean create) {
	return below_root(g_get_home_dir(), path, folder, create);
}

/* Only a reply to an interactive panel may name a Native document or removable volume.
 * The browser's navigation and unattended downloads keep the original home policy. */
static inline gboolean panel_file(const char *path, gboolean folder, gboolean create) {
	if (user_file(path, folder, create))
		return TRUE;
	if (g_strcmp0(g_getenv("PACIFIC_NATIVE_PANEL"), "1") == 0) {
		const char *places[] = {"Desktop", "Documents", "Downloads", "Pictures", "Music", "Videos", "Screenshots", NULL};
		for (int i = 0; places[i]; i++) {
			g_autofree char *root = g_build_filename(g_get_home_dir(), ".local/share/pacific-native", places[i], NULL);
			if (below_root(root, path, folder, create)) {
				g_autofree char *actual = realpath(root, NULL);
				return g_strcmp0(root, actual) == 0;
			}
		}
	}
	g_autofree char *media = g_build_filename("/run/media", g_get_user_name(), NULL);
	if (!path || !below_home(path, media) || path[strlen(media)] != '/')
		return FALSE;
	const char *volume = path + strlen(media) + 1;
	g_autofree char *root = g_strndup(path, volume - path + strcspn(volume, "/"));
	g_autofree char *actual = realpath(root, NULL);
	return g_strcmp0(root, actual) == 0 && below_root(root, path, folder, create);
}
