// MintAI OAuth fork • GPL-3.0. Reject incomplete and non-rotating refresh replies.
#ifndef MA_OAUTH_REFRESH_H
#define MA_OAUTH_REFRESH_H
#include <stddef.h>
#include <string.h>
static inline int MAOAuthReplacementValid(const void *bytes, size_t length,
                                          const void *old, size_t old_length) {
    if (!bytes || !length || !old || !old_length) return 0;
    const unsigned char *p = (const unsigned char *)bytes;
    // Opaque bearer credentials from this provider must be printable, non-space ASCII.
    for (size_t i = 0; i < length; ++i)
        if (p[i] < 0x21 || p[i] > 0x7e) return 0;
    return length != old_length || memcmp(bytes, old, length) != 0;
}
#endif
