#include <assert.h>
#include <stdio.h>
#include <pacificweb.h>
extern int tern_restricted_v1(void);

int main(void) {
    assert(tern_restricted_v1() == 1);
    assert(pw_can_navigate("https://www.google.com/search?q=C%2B%2B"));
    assert(pw_can_navigate("https://accounts.google.com/"));
    assert(!pw_can_navigate("http://example.org/"));
    assert(!pw_can_navigate("https://name:password@example.org/"));
    assert(!pw_can_navigate("file:///tmp/sample.html"));
    assert(!pw_can_navigate("javascript:alert(1)"));
    assert(!pw_can_navigate("data:text/html,Hi"));
    assert(!pw_can_navigate("chrome://settings"));
    assert(!pw_can_navigate("https://example.org\nelsewhere.test"));
    puts(pw_engine());
    puts("Engine navigation policy passed");
}
