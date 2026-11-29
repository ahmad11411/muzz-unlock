# INSTALL — build on Windows, install into LiveContainer

No Mac. No WSL. No Xcode. No Theos. The tweak is headerless pure C, so a
portable LLVM bundle is all it needs.

## 1. Build

The LLVM bundle is already downloading to `toolchain/llvm.tar.xz`. Extract it
once:

```bash
cd C:/Users/Ahmad/Desktop/claude/Muzz
python - <<'PY'
import tarfile, os
os.makedirs("toolchain/llvm", exist_ok=True)
with tarfile.open("toolchain/llvm.tar.xz") as t:
    t.extractall("toolchain")
print(os.listdir("toolchain"))
PY
# rename the extracted top dir to toolchain/llvm
mv toolchain/clang+llvm-* toolchain/llvm
```

Then:

```bash
bash scripts/build-windows.sh
ls -lh out/MuzzUnlock.dylib
```

That's it — `clang -target arm64-apple-ios15.0` for the object, `ld64.lld
-dylib -undefined dynamic_lookup` for the link. Nothing to link against, every
ObjC symbol resolves at runtime.

## 2. Get it onto the phone

AirDrop, iCloud Drive, Files app over USB, or serve it and open in Safari:

```bash
cd out && python -m http.server 8080
# on the iPhone: http://<pc-lan-ip>:8080/MuzzUnlock.dylib
```

## 3. Load it in LiveContainer

1. Long-press **Muzz** in LiveContainer → **Tweaks** (or Settings → the app →
   Tweak folder).
2. Copy `MuzzUnlock.dylib` in.
3. **Reinstall / re-sign the app** if LiveContainer offers it — LiveContainer
   has to sign the injected library with your profile, and adding a file to an
   already-signed container can make the load fail.
4. Force-quit LiveContainer completely (app switcher swipe-up).
5. Launch Muzz.

You should see `[MuzzUnlock] loaded` and `swept N classes, M hooks` in the
device console (LiveContainer → Settings → Logs, or `idevicesyslog` if you
have it). If M is 0, the app's counters are pure Swift and out of reach — say
so and I'll go the response-rewriting route instead.

## 4. What you'll notice

- No limited-likes modal, no paywall screens.
- The app stops refusing to send a like based on its cached counter.
- After a 12-hour window resets, you get every like the server actually grants,
  instead of the client eating some of them.

When the server truly says stop, the like silently reverts instead of popping
the upsell. That's their database, not the patch.

## 5. Undo

Delete the dylib from the tweak folder and relaunch.
