#include "pacificweb.h"
#include <assert.h>
#include <glib.h>
#include <stdio.h>
#include <string.h>

static void expect(pw_page *page, int mobile) {
    pw_page_set(page,"identity",mobile);
    pw_page_html(page, "<body><script>document.body.textContent='Loaded by JavaScript';"
        "document.title=document.body.textContent+(navigator.userAgent.includes('iPhone')?' phone':' desktop')</script>", "https://example.org/");
    gint64 end = g_get_monotonic_time() + 10000000;
    while (g_get_monotonic_time() < end) {
        g_main_context_iteration(NULL, FALSE);
        char *title = pw_page_text(page, "title");
        int ok = title && !strcmp(title, mobile ? "Loaded by JavaScript phone" : "Loaded by JavaScript desktop");
        pw_free(title);
        if (ok) return;
        g_usleep(1000);
    }
    assert(!"missing script output or wrong user agent");
}
int main(void) {
    assert(pw_start(NULL));
    pw_identity(1,"Mozilla/5.0 (iPhone) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1","");
    pw_page *p=pw_page_new(NULL,NULL,NULL);
    expect(p,0);expect(p,1);expect(p,0);
    pw_page_free(p);
    pw_stop();
    puts("JavaScript rendered the document and switched desktop → iPhone → desktop");
}
