# INSTALL

`MuzzUnlock.dylib` is built and sitting in the project root.

```
Muzz/MuzzUnlock.dylib        51 KB, arm64, iOS 15.0+, no linked libraries
Muzz/out/MuzzUnlock.dylib    same file
```

## Verified

```
ok   mach-o 64-bit, arm64
ok   filetype = MH_DYLIB
ok   LC_BUILD_VERSION platform=iOS minos=15.0
ok   no linked libraries (pure dynamic_lookup)
PASS
```

Built locally with clang 23.1.6 (portable LLVM, `-target arm64-apple-ios15.0`)
and linked with `ld64.lld -undefined dynamic_lookup`, so it needs nothing from
Apple's SDK. Rebuild any time: `bash scripts/build-windows.sh`.

## Get it on the phone

Fastest: serve it and open in Safari.

```bash
cd C:/Users/Ahmad/Desktop/claude/Muzz
python -m http.server 8080 --bind 0.0.0.0
# find your LAN IP
ipconfig | grep -A4 "Wireless LAN" | grep IPv4
# on the iPhone: http://<that-ip>:8080/MuzzUnlock.dylib
```

Or AirDrop / iCloud Drive / Files over USB.

## Put it in LiveContainer

1. Open **LiveContainer**.
2. Long-press **Muzz** → **Tweaks** (older builds: Settings → app → Tweak folder).
3. Copy `MuzzUnlock.dylib` in.
4. If LiveContainer offers to **re-sign / reinstall** the app after adding a
   tweak, do it — the injected library has to be signed with your profile.
5. **Full kill** LiveContainer (swipe it out of the app switcher).
6. Launch Muzz.

## Read the log — this is the important part

The tweak writes to the guest app's Documents:

```
<LiveContainer app data>/Documents/muzzunlock.log
```

Open it from LiveContainer's file browser (app → data folder), or pull it off
the device.

What you're hoping to see:

```
[MuzzUnlock] loaded
[MuzzUnlock] defaults hooks installed
[MuzzUnlock] presentation gate installed
[MuzzUnlock] int  -[SomeClass remainingLikesCount]
[MuzzUnlock] int  -[SomeClass likesRemaining]
[MuzzUnlock] swept 6132 classes, 4 hooks
[MuzzUnlock] diag done: 7 candidates
```

- **`hooks > 0`** → it's live. The client no longer blocks you on a stale
  counter, and paywalls stop appearing.
- **`hooks = 0` but `diag` lines** → the counter is Swift-only. Send me the
  `DIAG` lines and I'll target the exact class in the next build.
- **`diag done: 0 candidates`** → the counter lives in Realm/UserDefaults
  only; the defaults hooks still work, and I'd go after the network response
  instead.

## What it does and doesn't do

Does: removes the client's own refusal to send a like, pins the cached
counters, suppresses every upsell/paywall screen.

Doesn't: create likes on Muzz's server. When your 12-hour window is genuinely
spent, the swipe returns `NO_MORE_LIKES` and silently reverts instead of
popping a paywall. That's their database.

## Undo

Delete the dylib from the tweak folder, relaunch.

## CI fallback

`codemagic.yaml` builds the same dylib on a Mac mini M2 — already wired to
`github.com/ahmad11411/muzz-unlock` and proven working (30 s build). Use it if
you ever rebuild from a machine without the local LLVM bundle.
