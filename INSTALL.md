# INSTALL — getting the dylib into LiveContainer

You have no Mac and no WSL on this box, so build on GitHub's macOS runners.

## 1. Build

```bash
cd C:/Users/Ahmad/Desktop/claude/Muzz
git init -b main
git add .
git commit -m "muzz unlock"
# create an empty repo on github.com first, then:
git remote add origin https://github.com/<you>/muzz-unlock.git
git push -u origin main
```

Actions runs `macos-14`, installs Theos, builds, and uploads
`muzz-dylibs` as an artifact. Grab `MuzzUnlock.dylib` from the run page.

If you ever get a Mac or install WSL2 (`wsl --install`, reboot):

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/theos/theos/master/bin/install-theos)"
export THEOS=~/theos
cd /mnt/c/Users/Ahmad/Desktop/claude/Muzz && make
# → out/MuzzUnlock.dylib
```

## 2. Get it onto the phone

Any of: AirDrop, `python -m http.server` on the PC and Safari download,
iCloud Drive, or Files.app over USB.

## 3. Drop it in LiveContainer

1. Open **LiveContainer**.
2. Long-press the **Muzz** app icon → **Tweaks** (older builds: Settings →
   per-app settings → Tweak folder).
3. Copy `MuzzUnlock.dylib` into that folder.
4. Force-quit LiveContainer from the app switcher. **Full kill** — the tweak
   loader only runs on cold start.
5. Launch Muzz. In Console you'd see `[MuzzUnlock] swept N classes`.

If the app crashes on launch, the tweak folder is wrong or the dylib is
arm64e-mismatched — rebuild with `ARCHS = arm64 arm64e`.

## 4. What to expect

Immediately visible:
- The limited-likes / upsell modal stops interrupting you.
- No paywall screens.

After your 12-hour server window resets, you should get **more working likes
than before**, because the client stops refusing to send them based on its
stale cached counter. That's the real gain.

What you will still see: once the server genuinely registers 60 likes in the
window, the swipe comes back `NO_MORE_LIKES` and you get the upsell — which
the tweak now suppresses, so it'll look like the like silently reverts. That is
the server, not the patch.

## 5. Undo

Delete the dylib from the tweak folder. Nothing else is touched.
