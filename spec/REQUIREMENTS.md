# Requirements

What the family MacBook Air manager has to do, and why. How it's done lives in [PLAN.md](PLAN.md). Personal details (household members, devices, network) are in the local-only file `FAMILY_CONTEXT.local.md`.

## Context

- The family shares one MacBook Air. One parent is the admin. A second adult, who isn't highly technical, has a standard account, and each school-age child has their own standard account.
- Some of the children have Apple Watches with Screen Time managed through Family Sharing. The kids' Mac users are signed in to their Apple Accounts.
- Chrome is the browser. Each child has a personal Google account, supervised with Family Link (every site is blocked until it's approved), and a school Google account managed by their district.

## Requirements

### Time

- **R1 – Login hours.** A child can't log in to their Mac account outside the times the admin allows. Times are set per child.
- **R2 – Session end.** When allowed time runs out, the child is warned and then logged out.
- **R3 – Mac downtime is separate from other devices.** Watches stay usable most of the day and go into downtime at bedtime. The Mac is locked most of the time. The kids stay signed in to their Apple Accounts on the Mac (Messages, FaceTime, Photos).

### Web

- **R4 – Two Chrome profiles per child.** Only the child's personal and school accounts can be used, matched by pattern, as today.
- **R5 – Family Link stays in charge of personal-profile sites.** The approved list is meant to grow gradually until things aren't so locked down.
- **R6 – Limit when, not what.** Streaming services and web games are fine during allowed time. The goal is stopping kids from sneaking them in outside it, not blocking them.
- **R7 – No bypass through the school profile.** Switching to the school profile mustn't get around R1–R6, as far as possible without removing the district's protections.
- **R8 – YouTube.** It's blocked for general browsing, but videos embedded in school assignments and links shared by teachers still work.

### Apps

- **R9 – Per-user app access.** Apps the admin uses can be hidden from or blocked for the children's accounts.

### Administration

- **R10 – Managed from the admin's own account.** Everything above is managed through an app in the admin's account on the Mac. No Terminal commands, and no switching between accounts.
- **R11 – Adult accounts are left alone.** The second adult's account isn't restricted in any way and doesn't need to use the management app.

## Constraints

- **C1 – Mac-only management in v1.** Control from an iPhone can come later.
- **C2 – Built elsewhere.** The app is developed on a separate machine and installed on the Air from GitHub, without a paid Apple Developer account.
- **C3 – Public repo.** No names, Apple IDs, emails or other personal details in committed files.
- **C4 – The district owns the school accounts.** Their settings can't be changed, and we mustn't weaken their protections (see R7).
