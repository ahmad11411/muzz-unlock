# Muzz — what I found, and what's buildable

Target: `com.muzmatch.muzmatch` v8.97.0, decrypted IPA, arm64 Swift/Realm app.
Full evidence log: [NOTES.md](NOTES.md). Install steps: [INSTALL.md](INSTALL.md).

## Short version

Your likes, boosts and compliments are **counted on Muzz's server**, not in the
app. Their own binary contains the strings `NO_MORE_LIKES`, `NO_MORE_SWIPES`,
`OUT-OF-LIKES` and `quotaExceeded`, and the endpoints `/consumables/balance`,
`/user/limited-likes/purchase`, `/consumable/boost/consume`. The app keeps a
copy of the balance in Realm (`RealmLikesBalance`) and UserDefaults
(`com_muzz_remaining_likes`) purely for display and for deciding when to block
you locally.

So: no dylib can create likes that don't exist on their side. Anything that
claims otherwise is selling you a placebo.

## What the patch actually wins you

`MuzzUnlock.dylib` does four things:

1. **Kills the client-side gate.** Any `remainingLikes` / `likesBalance`
   integer getter returns 9999, any `canLike` / `hasLikes` BOOL returns YES,
   any "at limit" check returns NO. This is the part with real value — the
   client caches its counter and will refuse to send a like while the cache
   says zero, even after the server's 12-hour window has already reset. Those
   are likes you were owed and never got. Now they go through.
2. **Pins the UserDefaults counters** (`com_muzz_remaining_likes` and friends).
3. **Suppresses upsell/paywall view controllers** — never presented.
4. **Self-targets.** It sweeps every registered class at launch and hooks by
   selector pattern, so it survives Muzz renaming things between versions.

Result: you get every like the server is actually willing to give you, with no
client-side friction and no paywall interruptions. The 61st like in a window
still gets refused, because their database says so.

## The one legitimate route to more

`/rewardedvideo` is in the build — an ad-for-credits path. If your account
surfaces it in the UI, that's real likes granted by the same server, and the
only honest way to exceed the cap on one account. Check Discover/Menu for it.

## Files

```
Makefile                       builds MuzzUnlock.dylib (Theos)
.github/workflows/build.yml    builds it on a macOS runner — no Mac/WSL needed
INSTALL.md                     GitHub build → LiveContainer install
NOTES.md                       the evidence: error codes, endpoints, symbols
tweak/MuzzUnlock.m             the tweak
tweak/Makefile                 side tools (dumper + pinning bypass)
tweak/MZDumper.m               runtime class/method dump → POSTs to your PC
tweak/PinningBypass.m          SecTrust/SSL interpose, for mitmproxy
recon/                         IPA extraction helpers
```
