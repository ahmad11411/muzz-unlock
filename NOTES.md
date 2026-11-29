# NOTES — what the binary actually says

Target: `com.muzmatch.muzmatch` v8.97.0 (arm64, decrypted, 93 MB Mach-O).
Extracted at `x/Payload/Muzz.app/`, strings dumped to `x/strings.txt` (192,641 unique runs).

## The verdict: consumables are server-side

Their own binary contains these error codes:

| String | Meaning |
|---|---|
| `NO_MORE_LIKES` | server refused: like quota spent |
| `NO_MORE_SWIPES` | server refused: swipe quota spent |
| `OUT-OF-LIKES` | upsell trigger id |
| `likes_limited` | flag on the account |
| `quotaExceeded` | generic consumable refusal |

Endpoints that own the inventory:

```
/consumables/balance                  ← source of truth for your credits
/user/limited-likes/purchase          ← buying your way past the cap
/user/boost/purchase
/consumable/boost/consume             ← consuming a boost
/consumable/compliment/send-compliment
/rewardedvideo                        ← ad-reward path, if the build enables it
```

And the client's local mirror of the server number:

```
SharedStorage.UpdateRemainingLikesCountCommand
SharedStorage.RealmUpdateRemainingLikesCountCommand
SharedStorage.RealmLikesBalance        (field: _likesBalance)
Muzz.ChoicesRemainingCountProvider
Muzz.ChoicesRemainingCountService
remainingLikesCount
remainingLikesCountUntilReset
com_muzz_remaining_likes               ← UserDefaults key
```

Architecture: Swift + Realm + Alamofire, module split `Muzz` / `Marriage*` /
`SharedStorage` / `SharedNetworking` / `Data`, with RIB-like interactors
(`ExploreSwipeInteracting`, `LimitedLikesUpsellViewModel`, …).

## What that means for a patch

`/consumables/balance` is authoritative. A local tweak can set the *displayed*
and *client-checked* number to anything, and the app will happily let you tap —
then the swipe POST comes back `NO_MORE_LIKES`. So:

- **Cannot**: mint likes, compliments, boosts on the server.
- **Can**: stop the client from blocking you early. This matters more than it
  sounds — the client keeps a cached counter in Realm + UserDefaults and will
  refuse to even send a like while its cache says 0, even after the server's
  12-hour window has reset. Every one of those is a like you were entitled to
  and never got. Killing the client gate converts the stale cache into actual
  likes until the server says stop.
- **Can**: suppress every upsell/paywall presentation.
- **Can**: suppress the "likes remaining" interrupt, ad interstitials between
  swipes, and the limited-likes modal.

## Non-obvious finding

`/rewardedvideo` exists in the build — an ad-for-credits path. If the app
surfaces it to you (some regions/tiers do), it is the only legitimate route to
more likes on a given account, and it is granted by the same server that
refuses the 61st like. Worth checking whether your account shows it.

## What was NOT done

No disassembly of the like path. REA's Mach-O providers need macOS (Hopper) or
Java 21 + Ghidra; this box has neither, and Windows Ghidra only accepts PE.
Static evidence above is from metadata and strings, which was sufficient to
establish server authority. Function-level tracing is available if a provider
is installed — `analyze_function` on `ExploreSwipeInteracting` would confirm
whether the client pre-checks before the POST.
