# Family MacBook Air Manager: Feasibility and Plan

Research and build plan for [REQUIREMENTS.md](REQUIREMENTS.md).

Decisions so far:
- The kids stay signed in to their Apple Accounts on the Mac (Messages, FaceTime, Photos).
- v1 is managed from the admin's account on the Air. Control from an iPhone comes later.
- The app is written on a separate dev machine and installed on the Air from GitHub. No paid Apple Developer account.

## 1. Verdict

It's feasible as a **native macOS app (Swift/SwiftUI) plus a root background daemon** on the Air. A web app can't do this, because enforcement needs root on the machine being managed. Apple's Screen Time API (FamilyControls/ManagedSettings/DeviceActivity) isn't usable from a native macOS app: Apple documents it for iOS, iPadOS and Mac Catalyst, and developers report authorization failing even on Catalyst. So the app builds on long-standing macOS admin mechanisms instead.

| Goal | Feasible? | How |
|---|---|---|
| Block login outside allowed hours | Yes, spike first | Open Directory account policy with time-of-day/day-of-week conditions (`pwpolicy setaccountpolicies`). Fallback: the daemon disables and re-enables the account on schedule |
| End sessions when time runs out | Yes | The daemon warns through an in-session agent (15/5/1 min), then logs the user out |
| Mac downtime separate from the Watch | Yes | Apple Screen Time keeps bedtime only (shared with the Watch). The app adds Mac-only locked windows on top. No conflict, since bedtime falls inside the Mac's locked time anyway |
| Chrome policies from the admin account | Yes | Per-user **mandatory** managed preferences for `com.google.Chrome` (see §2) |
| Close the "switch to the school profile" loophole | Outside hours: yes. Inside hours: depends on a spike | Outside allowed hours the whole Mac account is locked, so there's nothing to switch to. Inside allowed hours, our URL rules can reach the school profile only if Chrome merges them with the district's lists. Replacing the district's lists isn't acceptable (§2) |
| YouTube blocked, but school videos allowed | Mostly | Block browsing, allow `/embed` (assignment embeds), approve individual teacher videos from the admin app. Auto-allowing teacher links needs a small Chrome extension (later phase) |
| Hide or block apps per user | Yes | Apps in `/Applications`: an ACL that denies execute to a `kids` group. Sealed system apps (Safari, Terminal): terminated in kid sessions |
| No Terminal, no switching accounts | Yes | The admin app talks to the daemon over XPC |

## 2. Chrome: the school profile and YouTube

### Why the school profile ignored the earlier blocklist

The earlier test, which added blocked sites to Chrome's defaults, blocked them only in the personal profile. The likely cause is the policy **level**, not where the policy came from:

- Chrome decides conflicts by level first: **mandatory beats recommended** from any source. Source order (platform > cloud machine > OS user > cloud user) only settles conflicts between policies of the same level.
- Settings written with `defaults write com.google.Chrome …` (or into `/Library/Preferences/com.google.Chrome.plist`) are read as **recommended**. Mandatory policy has to come from `/Library/Managed Preferences/<user>/com.google.Chrome.plist` or a configuration profile.
- The district pushes **mandatory** cloud user policy to the school profile, so any district `URLBlocklist`/`URLAllowlist` beat our recommended value. The personal profile had no competing policy (Family Link's site approvals are a separate supervision mechanism, not Chrome policy), so the recommended value applied there.
- A second trap: `URLAllowlist` entries are exceptions to `URLBlocklist`. If the district allowlists `youtube.com`, our blocklist entry doesn't stop it unless we also set our own `URLAllowlist`.
- **The big catch: list policies replace, they don't merge.** By default, a list policy such as `URLBlocklist`, `URLAllowlist` or `ExtensionInstallForcelist` takes its whole value from the highest source. A mandatory platform `URLBlocklist` would therefore **wipe out the district's blocklist** in the school profile, losing their protections. The district probably blocks `chrome://policy` through that list, which is why the page isn't reachable, so the replacement would even unblock it. It would also wipe out any monitoring extensions the district force-installs. We must not do this blindly.
- **Merging is the way out, if it works here.** The machine-level policy `PolicyListMultipleSourceMergeList` (and `PolicyDictionaryMultipleSourceMergeList` for `ExtensionSettings`) asks Chrome to combine the lists from every source instead of picking one. Google documents limits on merging cloud user policy (affiliation, `CloudUserPolicyMerge`), so whether the district's list and ours actually combine in the school profile is the key unknown. Phase 0 tests it.
- District precedence switches (`CloudPolicyOverridesPlatformPolicy` etc.) need the browser enrolled with the district and the profile affiliated, which a family Mac isn't. The spike covers that too.

### Checking without `chrome://policy` in the school profile

The page is blocked there, so:

- **By behavior:** pick a site the district blocks (D) and a harmless test site that only we block (T). In the school profile:
  - D blocked and T blocked: our list merged with theirs. 
  - D allowed and T blocked: we replaced the district list. **Revert immediately.**
  - D blocked and T allowed: our policy lost.
- **The canary:** if `chrome://policy` suddenly opens in the school profile, our list replaced the district's.
- **From the personal profile:** `chrome://policy` there still shows the platform policies (ours) and the merge settings, which confirms our side arrived as Platform / Mandatory.

### YouTube: blocked in general, reachable for school

Goal: no free browsing of YouTube, but videos embedded in assignments and links shared by teachers still work. Chrome's URL filters match by path and query, which makes most of this possible with policy alone, once merging is proven.

| Case | Rule |
|---|---|
| Browsing youtube.com | `URLBlocklist`: `youtube.com`, `m.youtube.com` |
| Embedded videos (Classroom, Docs/Slides, Edpuzzle, teacher sites) | `URLAllowlist`: `youtube.com/embed`, `youtube-nocookie.com` (embeds load from `/embed/…`, not `/watch`) |
| A specific teacher-linked video | v1: the kid asks, and the admin app's "Approve video" action adds `youtube.com/watch?v=<id>` to that kid's allowlist (a query-matched rule) |
| Teacher links automatically (later) | A small force-installed extension using `declarativeNetRequest`: block top-level `youtube.com/watch` unless the navigation's initiator is an allowed school domain (`classroom.google.com`, `docs.google.com`, …), and watch in-page navigation so a kid can't wander from an allowed video to related ones. It needs `ExtensionInstallForcelist` merging to work |
| Always | `ForceYouTubeRestrict` (Strict). It's a single value, not a list, so a mandatory platform setting wins without clobbering anything on the district side |

**If merging doesn't work:** leave the school profile's list policies alone. The YouTube rules then apply only in the personal profile, where Family Link already decides. For the school profile, rely on whole-account lockout outside allowed hours plus `ForceYouTubeRestrict`, and accept that limitation.

## 3. Architecture

```
Admin's session                 System (root)                     Kid's session
┌──────────────────┐  XPC   ┌──────────────────────────┐  XPC  ┌──────────────────┐
│ FamilyMac.app    │──────▶ │ familymacd (LaunchDaemon) │◀────▶ │ FamilyMac Agent  │
│ SwiftUI settings │        │ - config store (JSON)     │       │ (LaunchAgent)    │
└──────────────────┘        │ - scheduler               │       │ - countdown/warn │
                            │ - enforcers (§4)          │       │ - graceful logout│
                            └──────────────────────────┘       └──────────────────┘
```

- **Daemon:** installed as a launchd plist in `/Library/LaunchDaemons` by `install.sh` (§6 explains why not `SMAppService`). Config lives at `/Library/Application Support/FamilyMac/config.json` (root-owned, 0600). It's the single source of truth, and the daemon re-applies the desired state on boot, at login, at every schedule boundary, and every few minutes to repair drift.
- **XPC authorization:** the daemon checks the caller's audit token. The caller must be our app (its code-signing identifier, at its path in `/Applications`), and only callers running as an `admin` user are served. The app is for the admin only; other adults' accounts are neither managed nor restricted (R11).
- **Kid agent:** a launchd plist in `/Library/LaunchAgents`, loaded in every session; it exits right away in non-kid sessions. It shows "10 minutes left", asks loginwindow to log out gracefully, and reports app launches. It isn't trusted for enforcement: if a kid kills it, the daemon still enforces.
- **Pure core module** (`FamilyMacCore`, a Swift package): schedule evaluation, policy diffing and config validation, with no I/O and full unit tests. Enforcers are thin adapters that shell out to `pwpolicy`, `dscl`, `chmod +a`, `launchctl` and so on.

## 4. Enforcers

1. **Login hours.** Write an account policy per kid using `policyAttributeCurrentTimeOfDay` / `policyAttributeCurrentDayOfWeek`, so the OS itself refuses login outside the allowed windows, even if our daemon is dead. *Spike first:* confirm current macOS honors these at loginwindow. Fallback: `pwpolicy -u <kid> -disableuser|-enableuser` on schedule.
   - Remove the kids' accounts from FileVault unlock (`fdesetup remove`), so only parents can unlock at boot. Otherwise a FileVault unlock might bypass the loginwindow check.
2. **Session end.** At the window end: agent warnings, then a graceful logout, then `launchctl bootout gui/<uid>` after a grace period. This also covers sessions left in the background by fast user switching.
3. **Chrome.** Write the **mandatory** file `/Library/Managed Preferences/<kid>/com.google.Chrome.plist` (never `defaults write`, which is recommended only). It holds the policies already in use (`RestrictSigninToPattern`, profile limits), plus `BrowserGuestModeEnabled=false`, `IncognitoModeAvailability=1`, `BrowserAddPersonEnabled=false` and `ForceYouTubeRestrict`.
   - Add the URL lists (YouTube rules, approved videos) only if the merge spike passes, together with a machine-level `PolicyListMultipleSourceMergeList` in `/Library/Managed Preferences/com.google.Chrome.plist`. The enforcer refuses to write list policies while the merge check is marked failed.
   - *Spike:* check whether macOS clears hand-written managed preferences on reboot. If it does, the daemon re-applies them at login, before Chrome launches.
   - Family Link keeps owning the personal profile's site approvals.
4. **Apps.** Put the kids in a local `kids` group. For each blocked `/Applications/*.app`, add the ACL `group:kids deny execute`. For SIP-protected apps (Safari, Terminal), the daemon or agent terminates the process in kid sessions, and the agent shows a message. Re-check after app updates, because an updater may replace the bundle and its ACL.
5. **Apple Screen Time** (set by hand, not by the app). Downtime is bedtime only, shared with the Watch, and Communication Limits stay on. Document this in the README.

## 5. Phases

0. **Spikes.** Throwaway shell scripts, written on the dev machine and run on the Air as admin, or in the VM where possible. The Chrome test needs the real school accounts, so it runs on the Air.
   1. **Chrome merge test, on one kid, first:** write the machine-level `PolicyListMultipleSourceMergeList: [URLBlocklist, URLAllowlist]` and a per-user mandatory `URLBlocklist: [T]`, run `sudo mcxrefresh -n <kid>`, then run the D/T behavior test and the `chrome://policy` canary in the school profile. Also check `youtube.com/embed/<id>` against a blocked `youtube.com`, and a query-matched `watch?v=<id>` allow rule. Remove the test files right afterward, so the district's lists are never replaced for longer than the test.
   2. Time-of-day account policy at loginwindow.
   3. Whether managed preferences survive a reboot.
   4. The app ACL.
   5. Logging out a background session.

   Each spike's result decides that enforcer's design.
1. **Core and daemon, no UI:** config schema, schedule engine with tests, and the daemon with the login-hours and session-end enforcers, driven by a JSON file.
2. **Admin app:** SwiftUI screens per kid (weekly schedule grid, "grant +30 min / lock now", Chrome policy editor with "Approve video", app picker from `/Applications`), plus a status view (who's logged in, time left, last enforcement errors).
3. **Kid agent:** countdown, warnings, a "blocked app" notice, and graceful logout.
4. **Chrome and app enforcers** wired into the UI.
5. **Hardening:** tamper checks (daemon heartbeat, config checksum), an event log, clock-change handling (`NSSystemClockDidChange`), and DST and time zone handling.
6. **Later:** iPhone control (CloudKit or a small companion app), time-extension requests from the kids, and the YouTube teacher-link extension.

## 6. Development and deployment

The app is written on a separate dev machine and runs on the MacBook Air. That shapes how it's built, tested and installed.

- **Split by what can run where.** `FamilyMacCore` and the SwiftUI views build and unit-test on the dev machine. Enforcers change real accounts and policies, so they run only on the Air or in a test VM, never on the dev machine. They sit behind a protocol, and the dev machine uses a dry-run implementation that logs the commands it would run.
- **Rehearse before the real Air.** Use a macOS VM (Apple's Virtualization framework through UTM or Tart) with fake parent and kid accounts. Lockouts, FileVault changes and logouts get rehearsed there first, where a mistake costs a VM snapshot, not a kid's account. If running VMs isn't allowed on the dev machine, rehearse on the Air with a throwaway test account.
- **No paid Apple Developer account needed; install from GitHub.** Gatekeeper only checks files that carry the quarantine flag. Browsers set that flag; `curl` and `git` don't. Apple silicon requires every binary to be signed, but an ad-hoc signature (`codesign -s -`) is enough.
  - **GitHub Actions** (macOS runner) builds on each version tag, ad-hoc signs the build, and publishes a GitHub Release zip with its SHA-256 checksum. The repo is public and the build holds no secrets, so that's fine.
  - **`scripts/install.sh`** (run on the Air as admin, with `sudo`) downloads a pinned release tag with `curl` and verifies the checksum. It then copies the app to `/Applications`, installs the daemon and agent as launchd plists (`/Library/LaunchDaemons`, `/Library/LaunchAgents`), and loads them. To update, re-run it with a newer tag. Read the script before the first run rather than piping it straight into `sudo bash`.
  - **Alternative:** `git clone` and build on the Air with `xcodebuild`. This also needs no account, but it needs Xcode on the Air.
- **What a paid account ($99/yr) would add, none of it needed for v1:** double-click installs from a browser download (no "Open Anyway" in System Settings), a team ID for `SMAppService` and caller checks, and the entitlements this plan already rules out (Network Extension content filters; Endpoint Security also needs Apple's separate approval).
- **Consequences of ad-hoc signing:** the daemon and agent use classic launchd plists instead of `SMAppService`, which ties approval to the app's signing identity and may re-prompt after each ad-hoc rebuild. The daemon authorizes XPC callers by uid (a member of `admin`) plus code-signing identifier and path, not by team ID. That's enough on a family Mac where the kids aren't admins.
- **Fast loop during development:** `scripts/deploy-to-air.sh` builds on the dev machine and pushes over SSH (Remote Login on the Air, admin only). Files copied with `scp` aren't quarantined either. The Phase 0 spike scripts reach the Air the same way.
- The daemon's config lives on the Air. The repo holds only the schema and an example config with placeholder usernames.

## 7. Tooling and constraints

- Xcode, Swift 6, SwiftUI. Deployment target macOS 13 or later; check the Air's macOS version before choosing the minimum.
- The repo is public: no family names, Apple IDs or emails in committed files. Kid usernames live only in the local config, and examples use placeholders.

## 8. Risks and open questions

- Apple may change login, account-policy or managed-preferences behavior in a macOS update. The daemon logs enforcement failures loudly, and the status view shows them.
- A broken policy could lock a kid out at the wrong time. Keep "lock now / unlock now" overrides in the app, and keep one admin account that's never managed.
- Alternatives not taken:
  - A self-hosted MDM (NanoMDM plus an APNs certificate from mdmcert.download) gives silent profile installs but costs far more effort. Revisit it only if the managed-preferences spike fails.
  - Commercial tools (Hexnode offers macOS login time limits) don't cover Chrome profiles or Family Link.
  - The home router's free tier pauses devices, not Mac users.

## Sources

- [FamilyControls on Mac Catalyst (Apple forums)](https://developer.apple.com/forums/thread/814446), [ManagedSettings on Mac (Apple forums)](https://developer.apple.com/forums/thread/721295)
- [Screen Time on Mac for a child (Apple)](https://support.apple.com/en-ca/108784), [Downtime syncs despite Share Off (Apple Community)](https://discussions.apple.com/thread/256328317)
- [Chromium Mac quick start: `defaults` sets recommended, Managed Preferences is mandatory](https://www.chromium.org/administrators/mac-quick-start/), [Managed storage via defaults shows as Recommended (Chromium group)](https://groups.google.com/a/chromium.org/g/chromium-extensions/c/AqxokxhNumU)
- [Understand Chrome policy management (Google)](https://support.google.com/chrome/a/answer/9037717), [Chrome policy precedence (Google Cloud blog)](https://cloud.google.com/blog/products/chrome-enterprise/understanding-policy-precedence-for-chrome-browser)
- [Hexnode: restrict login time on Mac](https://www.hexnode.com/mobile-device-management/help/how-to-restrict-user-login-time-on-mac-devices-using-hexnode-mdm/)
