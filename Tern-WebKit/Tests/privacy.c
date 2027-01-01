#include "pacificweb.h"
#include <assert.h>
#include <glib.h>
#include <stdio.h>
#include <string.h>

extern void tern_extension(const char *, const char *, const char *, const char *, bool);
extern void tern_extensions_end(void);

static void visit(pw_page *page, const char *set, const char *expected) {
    g_autofree char *html = g_strdup_printf(
        "<body><script>addEventListener('load',async()=>{try {"
        "const previous = localStorage.getItem('test') || 'empty';"
        "const cookie = document.cookie || 'empty';"
        "localStorage.setItem('test','%s'); document.cookie='visit=%s; Secure';"
        "const hints = navigator.userAgentData;"
        "const win = navigator.userAgent.includes('Windows NT 10.0');"
        "const platform = hints ? (await hints.getHighEntropyValues(['platformVersion'])).platformVersion : '';"
        "document.title=[previous,cookie,document.body.dataset.test||'none',"
        "win && navigator.platform==='Win32' && hints.platform==='Windows' && platform==='13.0.0' ? 'win11' : "
        "(!win && navigator.platform!=='Win32' && platform!=='13.0.0' ? 'default' : 'mixed')].join('/');"
        "}catch(e){document.title='error '+e}})</script>", set, set);
    pw_page_html(page, html, "https://example.org/");
    gint64 end = g_get_monotonic_time() + 10000000;
    while (g_get_monotonic_time() < end) {
        g_main_context_iteration(NULL, FALSE);
        char *title = pw_page_text(page, "title");
        int ok = title && !strcmp(title, expected);
        pw_free(title);
        if (ok) return;
        g_usleep(1000);
    }
    fprintf(stderr, "Wanted %s, got %s\n", expected, pw_page_text(page, "title"));
    assert(0);
}

int main(int argc, char **argv) {
    assert(argc == 3);
    pw_options options = {.size = sizeof options, .folder = argv[1]};
    assert(pw_start(&options));
    g_autofree char *script = NULL;
    assert(g_file_get_contents(argv[2], &script, NULL, NULL));
    pw_identity(2, "Mozilla/5.0 (Windows NT 10.0; Win64; x64)", script);
    tern_extension("example.marker", "example.org", "document.body.dataset.test = 'enabled'", "", false);
    pw_page *normal = pw_page_new(NULL, NULL, NULL);
    visit(normal, "regular", "empty/empty/enabled/default");
    pw_page_options opts = {.size = sizeof opts, .space = pw_space_new(NULL), .identity = 2};
    pw_page *first = pw_page_new(&opts, NULL, NULL);
    tern_extensions_end();
    visit(first, "private", "empty/empty/none/win11");
    opts.identity = 0;
    pw_page *second = pw_page_new(&opts, NULL, NULL);
    visit(second, "shared", "private/visit=private/none/default");
    pw_page_free(first);
    pw_page_free(second);
    pw_space_free(opts.space);
    opts.space = pw_space_new(NULL);
    first = pw_page_new(&opts, NULL, NULL);
    visit(first, "fresh", "empty/empty/none/default");
    pw_page_set(normal, "identity", 2);
    visit(normal, "windows", "regular/visit=regular/enabled/win11");
    pw_page_set(normal, "identity", 0);
    visit(normal, "back", "windows/visit=windows/enabled/default");
    pw_page_free(first);
    pw_space_free(opts.space);
    pw_page_free(normal);
    pw_stop();
    puts("Private cookie and storage lifetime, extension isolation and Windows identity transitions passed");
}
