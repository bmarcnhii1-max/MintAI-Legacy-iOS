# Yoko Companion 0.3 — stock SDK diagnostic
Separate native app using the unmodified precompiled Yoko SDK v1.4.0-stable. No Chromium build, SDK core modifications, account login, external callbacks, credential processing or shared MintAI storage.

Install the correct IPA as a **user application**: ARMv7 iOS 6+ for iPhone 4s, ARM64 iOS 7+ for iPhone 5s. Ad-hoc signing and native dylib installation require a compatible installer (for example on a jailbroken device). Do not install rootful or as /Applications. The companion has its own bundle identifier. Existing MintAI stays installed.

Tests:
1. Packaged local HTML. A successful load request is not a rendering proof; visually inspect the page.
2. Fixed https://example.com/ with interaction disabled. The SDK's finishedURL is a post-load visible URL report, not a trusted TLS/committed origin. Never enter an account. No general browsing field or arbitrary URL import.
3. Loopback callback: binds an ephemeral port to 127.0.0.1, generates a dummy random 32-hex nonce, opens /start/<nonce>, checks the matching /done/<nonce> after HTTP 302, and closes listener. 15-second deadline. Not OAuth. No password, real token, external provider or network service. Native PASS means the matching synthetic request reached this local listener.

The stock engine may persist profile and log diagnostics in the companion's container. The guard checks expected container layout, not actual sandbox enforcement. It has no navigation veto, strong TLS status, or independent renderer isolation; this is explicitly not a trusted account browser. Network page interaction remains disabled and there is no SDK script injection or processing of page messages.

## Build
Use Python 3.11+, Linux clang11.1 iOS cross-compiler, linker, lipo and ldid, iOS SDK 6.1 and SDK 7.1. If needed, run the pinned dependency bootstrap locally (downloads SDKs and compiler, not Chromium). The SDK ZIP must be obtained separately from the official upstream release. No generated packages or SDK binaries are tracked in this repository:
```
export YC_TOOLS=/path/to/theos/linux/iphone/bin
export YC_IOS6=/path/to/iPhoneOS6.1.sdk
export YC_IOS7=/path/to/iPhoneOS7.1.sdk
export YC_SDK_ZIP=/path/to/Yoko-v1.4.0-stable-sdk.zip
python3 build.py /path/to/fresh-output
```
Verifies official ZIP SHA256 and all SDK component hashes; tests C policies and actual two-hop loopback protocol on host; cross-compiles both targets; thins and ad-hoc signs verified stock SDK slices and host; tests IPA ZIP integrity, checks architectures/signature/entitlements. Physical iOS runs remain to be tested. Complete host sources, recipe, license and SDK notices included. Check corresponding-source obligations before redistribution.
