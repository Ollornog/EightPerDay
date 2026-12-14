# Changelog

All notable changes to this project are documented in this file. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added — CODEOWNERS

- `.github/CODEOWNERS` names the maintainer as owner of every path. Repository rulesets (no deletion or force-push of the default branch, tags cannot be moved or deleted) are settings, not files.

### Changed

- The Go toolchain group `go-toolchain` has no waiting period any more (`minimumReleaseAge: 0 days` in `.github/renovate.json`, kit template since 0.99.0): Go point releases are security fixes, and govulncheck stays red until the toolchain moves. The required checks still decide.
- The Go toolchain moves by itself: Renovate (`.github/renovate.json`, `.github/workflows/renovate.yml`) raises the `toolchain` line of every `go.mod` and the golang build image in one pull request, which merges once the required workflows are green; Dependabot ignores the golang image. Dependabot never raises the `toolchain` line.
- `web/assets/licenses/THIRD-PARTY.txt` names the Go modules without their versions, so a dependency version bump (Dependabot) no longer needs the file regenerated; the check still fails on a new or removed module and on a changed license text.
- Contact address is now mail@ollornog.de.

### Security

- Go toolchain 1.27.4 → 1.27.5 (`go.mod`, `audit/go.mod`, build image `golang:1.27.5-alpine3.24` by digest): fixes GO-2026-7052 in `net/http/internal/http2`, which govulncheck reports as reachable from the web server.
- Comments, tests and notes no longer name private infrastructure (a host or a private tool); wording is neutral. No behaviour change.
- **Login redirect target pinned by test** (CodeQL `go/unvalidated-url-redirection` on `loginPage`, dismissed as a false positive). `safeNext` already reduces every `next` to a path on this site; `TestSafeNextRefusesEveryOffSiteForm` now feeds it `//host`, `/\host`, `https://…`, `%2F%2F`, backslash forms and control characters and asserts none leaves the site.
- **A `data-href` opens only on the page's own origin** (CodeQL `js/xss-through-dom`, C22 #160). The vendored `c22.js` takes over C22's `safeHref` guard for the double click on an explorer row or merged cell: a `javascript:` or `data:` target, another site or a protocol-relative `//host` opens nothing. Only that part of C22 is taken over, not a full re-vendor.

### Fixed

- **A nightly-repeat pass no longer displaces the push run of `ci.yml` on main.** nightly-repeat calls `ci.yml` as a reusable workflow, where `github.ref` is the caller's ref too, so both shared the group `ci-refs/heads/main`. GitHub keeps one pending run per group even with `cancel-in-progress: false`, and the second pass replaced the waiting push run, which ended `cancelled` without a job (UnderDoc, 2026-11-26). The group now starts with `github.workflow`, so the nightly passes and the push run wait in separate groups. The repokit check (`wiederholung.warnungen`) no longer warns; with the old group it warns again.

- **A key typed right after a field gets the focus is no longer replaced by the next one.** The sheet selects a field's content one tick after the focus (a click sets its caret later); a key typed before that tick was selected and overwritten by the next (`3v` became `v`). It now selects only if nothing was typed meanwhile. Found through a flaky `TestHalfDaysWithTheKeyboard` on a slow runner; pinned by `TestTypingBeforeTheFocusTickIsKept` (red without the fix).

### Changed

- **Go tests run on the postgres major of `compose.yaml`.** `scripts/check.sh` starts the image pinned there and hands it to `internal/pgtest` (`EIGHTPERDAY_TEST_PG_URL`); pgtest fails every database test if the server's major differs from the pin (before, the tests ran on whatever the CI runner had installed, PostgreSQL 16 while production runs 19). Local server binaries still work if they have that major.
- **Dependabot auto-merge takes `docker_compose` (the postgres image of `compose.yaml`).** `scripts/check-image.sh` and the tests above accept patch, minor and major (including the 18 to 19 dump and restore). The kit holds back risky majors as drafts only for the fleet's own pin PRs, not for Dependabot PRs.

- **PostgreSQL 19** (`postgres:19.0-alpine3.24`) in `compose.yaml`, replacing Dependabot's #46. A volume of 18 does not
  start under 19; move it once with `scripts/upgrade-database.sh` (README, "Upgrading PostgreSQL").
  `scripts/check-image.sh` removes the anonymous volumes of its containers (they were left behind).
- `scripts/check-image.sh` accepts the base image of the running container: the process runs as 65532 only, `Europe/Berlin` zone data and the CA bundle are present (the program embeds neither). With that check `docker` joins `AUTO_OEKO`, so Dependabot updates of the base images merge on a green CI. Mutation: an image without zone data, without CA certificates, or a process running as root turns the check red.
- Test kit synced to 0.81.0. Since kit 0.78 the Go tool module lives in `audit/` instead of `.github/audit/` (GitHub rejects Dependabot gomod updates below `.github/`): `dependabot.yml`, `audit.yml` (`go -C audit …`) and `tests/test_repo.py` follow.
- Test kit synced to 0.59.1 (fast pre-push); nightly repeat run `nightly-repeat` enabled (CI gets `workflow_call`).
- Docs fast lane: a classifier job runs `scripts/_nur_text.sh`; on a text-only PR the image check and the audit skip
  (a skipped job is a green check; the `if:` is the fail-safe form checked by the kit). Push, schedule and manual runs
  behave as before.
- C22 `a2bd9a9`: today's row is tinted in its sticky first cell too (it stayed white beside the bar), and today in the
  week grid is C22's own `th[aria-current="date"]` instead of the app's `bg-accent`.
- The sheet is built from C22's pieces for it (C22 `205158b`, its block "Stundenblatt") instead of utilities and a
  script of its own: C22's sticky table with the week as its group row, the field in a cell with one line below it,
  today and this week named by `aria-current`, the journal's chip line, the menu as C22's popover without JavaScript
  (Escape or a click outside closes it, the focus goes back), and C22's marks for the employers. The page loads C22's
  `c22.js`, which `scripts/vendor-c22.sh` now copies too; the sheet's own offset script is gone.
- The question before something is removed is C22's dialog for `form[data-confirm]` (from `c22.js`, words from the
  attributes on `<html>`, the button marked destructive) instead of a dialog and a script of the app's own.

### Added

- `scripts/upgrade-database.sh` moves the database of `compose.yaml` to a new PostgreSQL major (dump with the old
  version, restore into the new cluster in the same volume, rows of every table compared; the old cluster stays as the
  way back). `scripts/check-image.sh` now also moves a database from the previous major (18) to the one of
  `compose.yaml` and opens a one-time link made before the move. Mutation: without the restore, with the row comparison
  reading nothing, without the refusal over an existing new cluster, or with the new image on the usual mount, the
  check turns red.
- The note of a day of a managed employer says at its field that the organization sees it ("visible to ACME", German
  "sichtbar für ACME"), in the table, the grid, the journal and the week's form without JavaScript (T-17, ADR-4).
- The start page is one sheet in three views (M-6, T-13 to T-16, ADR-4): every employer of the person in one endless
  list of weeks that opens at this week (older weeks load while scrolling up, two weeks to plan follow), as a table
  (days as rows, employers and their projects as columns, the head, the dates and the week's row with its sums,
  balance and earnings stick), as a journal (one line per day, shown as chips without the focus) or as a grid per week
  (employers and projects as rows, days as columns). One view model (`web/sheet.go`) feeds all three, one keyboard
  model drives them (Enter and ↓ to the next day, Shift+Enter and ↑ back, Tab and the arrows to the next field, Esc
  takes back), each field saves itself (`POST /sheet/cell`) and shows an error at the field; without JavaScript each
  week is a form (`POST /sheet/week`). A week of five days takes at most ten keys in every view.
- The detail of the sheet: automatic (hours for one employer, its projects as columns, a column per employer for
  several, their projects to open), hours only, projects or employers; what a detail hides is summed into the day.
  View, detail and the open employers are kept per person (`core.Preferences`, `POST /sheet/prefs`); without a choice
  the table opens, on a narrow screen the journal.
- `core.ParseDay` reads the line of a day: plain hours, spans with their break (given back as typed, `Entry.Typed`),
  codes, half days, the key of an employer in front (`f3`, `Employer.Key`, `core.EmployerKeys`), a project by a word
  behind (`f3 studio`, `core.MatchProject`, `core.ProjectWord`), the rest a note (`DayInfo.Note`, with or without
  hours). Changes to an approved week become change requests in all three views.

- Half days and standby pay (M-5, T-12, ADR-3): a `per_assignment` rule per day pays a morning or an afternoon at
  its own amount (`PayRule.HalfAmount`), or half the amount without one. The list takes half a day behind the hours
  (`4v`, `4 NM`, `4a`, `4 PM`; `Entry.Part`, `Day.Part`) and half a day of leave next to hours on the same day
  (`½U 4n`), also in change requests (`ProposedDay.Part`); the week of every employer counts half days as halves in
  the average. Standby is paid by pay rules of the bases `standby_passive` and `standby_active`, per hour, per standby
  day or per call-out (`DayInfo.Callouts`), and goes into the earnings of the day and the week.
  `Employer.StandbyWork` decides which standby counts as working time for the time account (active only by default,
  none, or all; `Day.Standby`). One currency per instance and employer stays: several currencies are not planned.

- Embedding (M-3, T-11): `web.Options.Embedding` runs the interface inside another application, below a mount path,
  with the application's sign-in and accounts, framed by its own pages, in its theme; without the program's own
  login, setup, account and admin pages. Stopwatches can live in the store (`core.Stopwatches`, table
  `<prefix>timers`, migration 003), `core.CalendarAbsences` lists absences for a calendar, and
  `TestNoTenantReachesAnother` proves for every method of the store that no tenant reaches another.
- Several employers in one week (M-5, T-10, `/all`): a column per employer, a cell only on its active days, the
  earnings per day and week and the average working day, and what was taken in cash or by card. The day page takes
  incomes beyond the pay rules (a job with its client, commission, photos, tips; `core.Income`, in `ComputeEarnings`
  as basis `income`, `Earnings.Taken`) and the details of the day (place, kilometres, standby; `core.DayInfo`).
  A monthly salary may name 13 or 14 salaries a year (`PayRule.Salaries`).
- Projects per day and the weekly report (M-5, T-7): a page per day (`/day`, from the list) books hours on projects
  or clients with an order number (`Project.Number`). Hours typed in the list hold these bookings and the list shows
  what is not booked on projects, per day and week; without typed hours the bookings make the day (`core.DayTotal`,
  `Day.Unbooked`). The weekly report (`/report/week`) lists the clients per day with their numbers, the sums,
  carry-over and balance, and prints or saves as a PDF.
- The list of every week (M-5, T-9, `/weeks`): the newest week at the bottom, the weeks before it load while
  scrolling up, back to the first week with records; without JavaScript a link does the same.
- Change requests: on a managed employer whose organization approves weeks, a change typed into an approved week in
  the list becomes a correction with the proposed values (`Submission.Proposal`). The approved values count until the
  organization decides; the week and the day show the request, the reviewer reads what is asked. Approved, the values
  are booked in the administrator's name and the week is approved again; the member's access log shows the change.
- Leave planning (M-5, T-8, tab "Leave", `/leave`): the account of the year as of today (entitlement, earned so
  far, taken, planned, requested, left; `core.LeaveAt`) and the year as twelve months, in which free working days are
  tapped and booked as leave in one step, as half days if wanted; days with only a weekend between them make one
  absence. Where the organization approves leave the days are asked for, and the reviewer sees which other members
  are away on the same days (`core.Overlaps`, never a sickness).
- The list as the start page (M-5, T-6): this week and last week side by side, a row per day with hours, target,
  difference and note, and per week the sum, the difference and the balance carried over from the week before
  (`core.Ledger`). Hours are typed into the row (`8,5`), or a short code (`U`, `K`, `F`, `ZA`, `½U`, English `V`,
  `S`, `O`, `C`; `core.ParseDayCode`); Enter saves and the next empty working day gets the focus, so a week takes ten
  key presses. Weeks that lack days, a confirmation or a hand-in are named on top with a link (`core.WeekGaps`);
  older weeks open the same way and are changed like this one. The month and the year as grids of codes below, and a
  correction of the time account (payout, cap) with its reason. The former start page with the tools of each mode
  moves to the tab "Week" (`/week`).
- The repository: MIT license, bilingual README (English, German), security policy, contributing guide, code of
  conduct, the shared test kit with its Go gate, hardened workflows (CI, vulnerability audit, release, Dependabot
  auto-merge), and the backlog with milestones M-1 to M-3 and the decisions ADR-1 (a Go library plus a standalone
  binary) and ADR-2 (the data model).
- The logo, a stopwatch by juicy_fish from Flaticon, with its own license note in `assets/LICENSE-icon.md`.
- The core library (`core`, M-1), documented in `docs/core-api.md`:
  - Data model of ADR-2: employers held privately or managed by an organization, organizations with members,
    administrators, schedule templates and company features (off by default), schedules and pay rules with a
    valid-from date, one entry table, absences with types that fill or reduce the target.
  - Five modes per employer (`week_sum`, `schedule`, `plan`, `exact`, `projects_only`), switchable without losing
    data; plan days become entries on the way to `exact`.
  - Calculations: target, actual and balance per day, week, month and year; overtime account by day, week or month;
    leave account; earnings per hour, project, assignment and period; public holidays of the German states and
    Austria as data; the person's overview over all employers with hints on the Working Hours Act.
  - A free-text parser (`8-16:30 30m Pause`, `Fr -2h früher weg`, `Mo-Mi Urlaub`) with a fuzz test.
  - Correction history instead of overwriting, closed periods, retention classes with purge and legal hold, export as
    JSON and CSV, erasure of the private part, import of the private part.
  - The storage interface with an in-memory store and a PostgreSQL store (embedded migrations with table prefix,
    tenant column, row-level security on a configurable setting), both held to one conformance test.
- The standalone program `cmd/eightperday` (M-2, part one): one binary with embedded assets, a strict CSP, a health
  endpoint, configuration from the environment, PostgreSQL, and a container image with its check
  (`scripts/check-image.sh`, `compose.yaml` as an example).
- Signing in without sign-up: the first account through a one-time link printed at the first start or by
  `eightperday link`, invitations and reset links from the administration; a passkey (the default), a password with an
  authenticator app, or a password alone; Argon2id, a throttle per name and address, sessions in HTTP-only cookies, and
  optionally the headers of a trusted sign-in gate.
- The web interface's frame in the design system C22 (vendored by `scripts/vendor-c22.sh`), phone first and
  installable, in English and German, with an about dialog that names the logo's author and a page with the licenses
  of everything inside the binary (`scripts/third-party-licenses.sh`).
- A browser test in a real Chrome on the screen of a phone, with touch input and a virtual passkey authenticator.
- The time tracking views (M-2, part two), on the core library and its PostgreSQL store: an employer switcher and a
  start page; per mode a week view (weekly total; hours per day with target and balance; the plan with leave, sickness,
  deviations, "the week is right" and the switch to exact for one week; a server-side stopwatch and spans for exact
  time; hours per project); a free-text line with a live preview; absences; employer settings with mode changes,
  schedules, pay rules and projects, each with a valid-from date; monthly reports with balance, time account, leave,
  earnings and the person's own hints on the Working Hours Act; export as JSON and CSV; organizations with members,
  roles, schedule templates and the presence view as a company feature that needs a works agreement and a
  confirmation.
- Public holidays of parts of a state, as data with their legal source: the Augsburg Peace Festival
  (`DE-BY-AUGSBURG`), Bavarian municipalities without Assumption Day (`DE-BY-PROTESTANT`), and Corpus Christi in
  the Catholic municipalities of Saxony (`DE-SN-CATHOLIC`) and Thuringia (`DE-TH-CATHOLIC`). Rules can now leave
  regions out (`HolidayRule.Except`).
- Night shifts: an employer counts a span past midnight for the day it starts (the default) or splits it at local
  midnight (`Employer.DaySplit`), with the real length on daylight saving nights; a break after midnight in a night
  shift counts for the shift's day. `Load` reads entries from the day before.
- Pay beyond time worked: paid absences (`AbsencePay`: public holidays, leave, sickness or own types, at the target
  minutes or at the average of the reference weeks) and surcharges (`Surcharge`: night window, Sunday, holiday,
  overtime, in basis points, valid from a date, with an hourly base for salaried staff). The earnings list them by
  reason (`EarningLine.Reason`, `Earnings.Reasons`).
- Approval as a company feature: periods and leave requests handed in (`Submit`), approved or rejected with a reason
  by an administrator who is not the person (`Decide`), withdrawn while open; handed-in and approved records are
  locked in both stores, a correction is a new request that opens them again once approved; a reviewer sees only what
  was handed in (`ReviewData`). Leave reminders before the end of the year with the employer's notice as a data
  point (`LeaveReminders`).
- An access log (`AccessLog`, A8): who read, changed, exported or decided whose data when, chained by hash per person
  (`VerifyAccesses`), visible to the person and part of the export; `ReadManaged` logs every read of an
  organization. In PostgreSQL (migration 002) rows can only be added, and only rows older than two years can be
  purged (retention class `access_log`).
- The data inventory (`DataInventory`, A21): every stored record and field with purpose, holder and deletion,
  generated into `docs/data-inventory.json` and held to the code by a test. Templates for employers in `docs/legal/`
  (works agreement skeleton, record of processing activities), marked as no legal advice and not checked by a lawyer.
- A weekly total can be split into days ("Split this week into days"): by the targets of the schedule, Monday to
  Friday evenly without one; from that week on the employer counts hours per day. Only who may change the settings may
  split.
- The web interface for the company features and pay: members hand in weeks and leave, administrators approve or
  reject them with a reason on the organization's page, handed-in days are marked and locked, an approved week can be
  opened again by a correction; a page for the person shows who of an organization read, changed or decided what of
  their data (the access log, also written for settings and memberships); the employer settings take paid absences,
  surcharges and how shifts past midnight count, and the reports name each earning by its reason.
- Leave reminders in the interface: towards the end of the year the week view tells the person how much leave of the
  year is still open, and whether the employer recorded the notice that it can lapse (`LeaveReminders`).
- A page with the templates for employers (`/legal`, linked from the about dialog and the organization's page): the
  texts of `docs/legal` (embedded as the package `docs`) to read and download, and the kinds of data with the data
  inventory as a download, marked first as no legal advice and not checked by a lawyer.
- The employer's notice on lapsing leave in the interface: the settings of a German employer list the notices and
  take a new one (year, day given, not after today, and its wording), recorded by whoever stands for the employer:
  the person on a private employer, an administrator of the organization on a managed one
  (`MayRecordLeaveNotice`, `LeaveNoticeApplies`, both new). Towards the end of the year the organization's page lists
  the members with open leave who have no notice yet (`NoticesOwed`, new) and records it there; reading the year for
  that list goes into each member's access log once a day, and a recorded notice as a change.
- The backlog names the next milestone, the first release (M-4), with publishing the container image as its open task
  (T-5).

### Removed

- The list of one employer on the start page (`POST /book/list`, its month and year grid), the list of every week
  (`/weeks`) and the form with the hours per day on the week page (`POST /book/days`): the sheet does all of it. The
  correction of the time account moved to the week page; the weekly report, the week of every employer and the day
  page are linked from the sheet.

### Changed

- The access log keeps its rules as one permissive policy per tenant with restrictive ones on top (migration 003),
  the shape an embedding application's tenant guard reads; the deletion of a whole tenant reaches it through
  `pgstore.Options.EraseSetting`. The standalone program's stopwatch is a `core.Timer` (`auth.Timer` is an alias).
- C22 vendored at `8b0d603`, and its new building blocks replace what the interface had pieced together: the months of
  the leave planning and of the list are C22's month sheet (weekends toned, today framed, a picked day framed and
  checked), the year is C22's year grid with a row of 31 cells per month (the days a month lacks are hatched), the access
  log is a timeline, the states of a request carry an icon besides the word, the fields of the list are compact, the
  buttons of the weekly report stay off paper, and the tab bar makes its own room below the page (no `pb-20` any more).
  Leave months stand three in a row on wide screens. Rejecting a request is sent with the destructive button.

- The web interface takes everything from C22 (vendored at `e8153c2`): the tab bar, the QR code, the key of an
  authenticator app, the wrapped license texts and the collapsible cards are C22's own now, and `assets/app/app.css`
  is gone. The week views follow C22's data-entry blocks; duration fields tell the accepted forms and refuse other
  input already in the browser.
- The selects of a region of public holidays show readable names in English and German instead of codes: Germany
  first, each state followed by its parts (`DE-BY-AUGSBURG`, `DE-BY-PROTESTANT`, `DE-SN-CATHOLIC`,
  `DE-TH-CATHOLIC`), then Austria; a region an embedding adds keeps its code.

- The organization's page logs its reads once per member, view and day (`ReadManagedDaily`, `LogAccessOnce`, both
  new and backwards-compatible) instead of on every call; a read of other days still adds an entry, and the chain is
  unchanged.
- The reviews read the days of the open requests (`ReviewRange`, new) instead of a fixed span from 62 days back to
  366 days ahead, so a leave request far ahead or far back shows with its absence and can be decided.
- An administrator's own request shows on the organization's page as such ("another administrator decides it"),
  without the buttons to decide it.

### Security

- The one-time link for the first administrator no longer goes to the log, where everyone who reads the log could
  take the program over: a start without an account only says how to make it, and it is made at the server's console
  with `eightperday link --admin`. It lasts one hour instead of 24, and a new one replaces the one before.

### Fixed

- The details of a day (place, kilometres, standby and call-outs) and its incomes (cash, card, transfer) of an approved
  week go the way of the hours too (T-18): standby and incomes change the pay, so an approved week stays fixed as a
  whole. Saving the details on the day's page (`POST /book/dayinfo`), adding an income (`POST /book/income`) and
  taking one off (`/incomes/{id}/remove`) become a change request with a reason; the day's page says so, asks for the
  reason and shows what is asked for; the reviewer reads it; approving books it and the access log shows it. A
  proposed day carries the details (`ProposedDay.Details`, `core.ProposedDetails`) and the incomes to add or take off
  (`ProposedDay.Incomes`, `core.ProposedIncome`). The lock lives in the core: both stores refuse to write, move or
  delete the details and incomes of a day that is closed, handed in or approved (`core.Catalog.DayRecordLocked`,
  `ErrLocked`), so an embedding application gets it too. Before, they changed in place in an approved week. A change
  request that takes off an income of another day or employer is refused before the decision is stored.

- Notes and projects of an approved week go the way of the hours (M-6 follow-up): a change in the table's field, in
  the journal's line or in the week's form without JavaScript becomes a change request with a reason, the approved
  values count until the organization decides, and its decision books them and is in the access log. A proposed day
  carries the hours of the projects that change (`ProposedDay.Projects`), the span typed for its hours
  (`ProposedDay.Typed`) and a note as long as the note of a day (2000 characters). Before, these fields of an approved
  week were refused, and saving the details of a day (place, kilometres, standby) erased its note.
- Spans typed for the hours of a day (`8-16:30 30m`, `Entry.Typed`) count for the rest of eleven hours between two
  working days (§ 5 ArbZG) in the person's overview, like spans with start and end (`core.TypedSpans`).
- A form without a date (such as a pay rule or a surcharge) answers that the date is missing instead of failing.
- The browser test taps only once the page has come to rest; a section that still grew moved the touch elsewhere.
- The browser test of an own leave request tapped the first leave button of the page, the quick button of Monday in
  the plan, instead of the absence form's; the request showed Monday instead of the day the form proposed. It now taps
  the form's button and checks the day on the week view and on the organization's page. The program was right.
