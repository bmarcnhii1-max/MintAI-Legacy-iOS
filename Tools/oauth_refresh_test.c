#include <assert.h>
#include <stddef.h>
#include "../Classes/Providers/MAOAuthRefresh.h"
int main(void) {
    const char old[] = "old-refresh-token";
    const char valid[] = "new-refresh-token";
    assert(MAOAuthReplacementValid(valid, sizeof(valid)-1, old, sizeof(old)-1));
    assert(!MAOAuthReplacementValid(NULL, 1, old, sizeof(old)-1));
    assert(!MAOAuthReplacementValid("", 0, old, sizeof(old)-1));
    assert(!MAOAuthReplacementValid(old, sizeof(old)-1, old, sizeof(old)-1));
    assert(!MAOAuthReplacementValid("new token", 9, old, sizeof(old)-1));
    assert(!MAOAuthReplacementValid("new\n", 4, old, sizeof(old)-1));
    assert(!MAOAuthReplacementValid("new\0token", 9, old, sizeof(old)-1));
    assert(!MAOAuthReplacementValid("new\177", 4, old, sizeof(old)-1));
    assert(!MAOAuthReplacementValid("new\377", 4, old, sizeof(old)-1));
    assert(!MAOAuthReplacementValid(valid, sizeof(valid)-1, NULL, 0));
    return 0;
}
