# Kitaza — Implementation Plan

This is the build order for Kitaza, from the scaffold that exists today through
to a product small businesses pay for monthly. Phases 0–10 are **done and
verified** as far as they can be without real phones, real stores and a live
payment account; Phases 5–10 list exactly what that leaves. Phase 11 is
done in code and tests; its Filipino wording still needs a native speaker's
read before release. Phase 12 (fixes from testing the Phase 11 APK) is done
in code and tests, with the same wording caveat.

Each phase ends at something demonstrable, because the biggest risk in this
product is not technical — it is that store owners keep using their notebook.
Every phase should be showable to a real owner.

---

## Phase 0 — Foundations ✅ Done

Infrastructure that everything else assumes, so it never has to be retrofitted.

- Rust workspace: axum router, layered config from the environment, structured
  error type that never leaks internals, tracing, graceful shutdown.
- Postgres schema in versioned migrations, applied on boot.
- Redis wired for dashboard caching and login rate limiting, **optional** — the
  API boots and serves traffic when Redis is down, it just loses caching.
- Flutter app: theme system, routing, Riverpod wiring, SQLite schema.
- Docker Compose for Postgres + Redis + API.

**Key decision: money is never a float.** Postgres stores `NUMERIC(14,2)` and
Rust reads it as `Decimal`; SQLite stores integer centavos and Dart converts at
the edges. A rounding error in a profit total destroys the only thing this
product sells — trust in the number.

**Exit criteria:** `cargo test`, `flutter test`, `flutter analyze` and
`cargo clippy` all clean. ✅

---

## Phase 1 — Identity and the offline/online choice ✅ Done

The first screen decides the whole shape of a user's experience, so it comes
before any business feature.

- Argon2id password hashing on a blocking thread pool.
- Short-lived JWT access tokens plus opaque, revocable, rotating refresh tokens
  stored as SHA-256 digests.
- Refresh token lifetime of **180 days**, so a device signs in once and never
  again. Tokens live in the platform keystore.
- Dio interceptor that renews an expired access token and replays the request,
  sharing one refresh across concurrent 401s.
- Login rate limiting that **fails open** — a store that cannot ring up a sale
  because Redis is unhappy is worse than an unthrottled login endpoint.
- Onboarding: "Just this phone" (no account, no password) or "Save to the
  cloud", explained in terms of what the owner gets, not in terms of sync.

**Why local mode has no password:** there is no remote account to protect, and
a forgotten password would lock an owner out of their own books. The device
lock screen is the real security boundary.

**Exit criteria:** a fresh install reaches the dashboard in two taps; a
reinstalled cloud device restores its session without a prompt. ✅

---

## Phase 2 — The MVP loop ✅ Done

Record Sales · Record Expenses · Daily/Weekly/Monthly Profit · Owner
Withdrawals · Simple Dashboard.

- **Sales.** Quick-amount keypad for a five-second entry, or product picker for
  a basket. Server recomputes every total from the line items — the client is
  never trusted with money arithmetic. Sale, lines, stock deduction and stock
  ledger all write in one transaction.
- **Expenses.** Nine categories, chosen as a closed list so reports stay
  meaningful, with `other` so nobody is ever blocked.
- **Owner withdrawals.** Separate from expenses. This one distinction is what
  makes most small-business books honest: taking cash home is not a cost of
  doing business, and mixing the two hides whether the store earns.
- **Dashboard.** Sales, expenses, profit and cash-kept, for today / this week /
  this month, computed locally from SQLite so it opens instantly offline.

**Exit criteria:** an owner can record a day of trading and see a correct
profit figure with no network. ✅

---

## Phase 3 — Inventory, health score and insights ✅ Done

- Stock movements (in, out, adjustment, spoilage) with a running total kept in
  the same transaction as the ledger row.
- Low-stock warnings driven by a per-product reorder level.
- **Business health score**: 0–100 from four signals an owner can act on — are
  you profitable, is the margin healthy, are you trending up, are you
  withdrawing more than you earn. Rendered as Green / Yellow / Red **with an
  icon, a word and written reasons**, never colour alone.
- **Unusual expense detection**: flags spending ≥2.5× the store's own average
  for that category, once there are at least four samples.
- Reports: 14-day profit trend, products ranked by *profit* rather than
  revenue, and an expense breakdown.

**Why a rule and not a model.** The "ML insights" in the brief are served
better, for now, by transparent arithmetic. It works from day one with no
training data, the owner can check it themselves, and it cannot embarrass you
by being confidently wrong. Revisit once there is real cross-store data — see
Phase 8.

**Both implementations are duplicated on purpose.** The score and the anomaly
rule exist in Rust *and* in Dart, with matching weights and matching tests, so
an offline device shows the same rating as an online one. Any change to one
must change the other.

**Exit criteria:** health score and insights identical online and offline. ✅

---

## Phase 4 — Sync hardening ✅ Done

Phases 0–3 had only ever been compiled and unit-tested. Phase 4 ran the whole
system for the first time — the API against a real Postgres, and the Flutter
data layer against that API — and fixed what that exposed.

- [x] **Integration tests against a live Postgres.** 15 tests drive the real
      router over HTTP, one freshly migrated database per test
      (`make test-integration`).
- [x] **Idempotent replay.** Pushing the same batch twice changes nothing the
      second time — for sales *and* for stock movements.
- [x] **Stock as a ledger.** Stock only changes through movements and sales,
      replayed on the server in the order they happened. A counted-stock
      correction records the counted total, so it stays right however many
      sales arrive around it.
- [x] **Deletions sync.** Voids and removals made offline reach the server,
      and repeating one is harmless.
- [x] **Keyset pull pagination.** A new device receives every row however many
      pages it takes, including rows that share a timestamp.
- [x] **Retry cap and backoff.** A row the server refuses five times is parked
      rather than resent forever; transport failures back off from 30 seconds
      to 15 minutes, and reconnecting or tapping *Sync now* skips the wait.
- [x] **Sync problems screen** listing refused entries with the server's
      reason, and *Try again* / *Keep on phone only*.
- [x] **Local → cloud upgrade.** A store that lived on one phone moves into a
      new or existing account with its full history, stock ledger included.
- [x] **Live updates wired in.** The WebSocket connects while signed in to the
      cloud; an event triggers a normal sync, so there is one path for data
      to arrive by.
- [x] **Two-device contract test.** Two simulated phones, each with its own
      SQLite, trade through the real API and end with identical books
      (`make test-contract`).
- [x] **Placeholder logo and splash screen**, generated from one source SVG
      (`make brand`). The in-app splash matches the native one exactly, so the
      hand-off is invisible.

### Defects found and fixed

Recorded because each one would have reached a real store.

| Defect | Effect | Caught by |
|---|---|---|
| JWT crypto backend never enabled | **Every sign-up and sign-in crashed the request** | First real run of the API |
| Product stock sent on the product and ignored on update | Correcting a count was silently reverted by the next sync | Reading the sync path |
| Stock movements not idempotent | A retried push counted a delivery twice | Integration test |
| Pull cursor jumped to "now" on a full page | A second device only received the oldest 2,000 sales | Integration test |
| Voids and removals never pushed | Other devices kept counting voided sales | Reading the sync path |
| Server minted new sale-line ids | A device pulling its own sale back held every line twice | Reading the sync path |
| Outbox cleared by entity id | An edit made during an upload was deleted unsent | Coordinator test |
| Pulled data never refreshed the screens | Updates from other devices stayed invisible | Coordinator test |
| Active store cached for the app's lifetime | After switching accounts, writes went to the previous owner's store | Reading the code |
| Sign-out left the outbox behind | The next person to sign in uploaded the previous owner's entries | Reading the code |
| Offline treated as a hard failure | Sync status showed an error instead of "offline" | Coordinator test |
| Stock pre-filled rounded to whole units | Saving a 2.5 kg product untouched recorded a count of 3 | Reading the editor |
| Router rebuilt on every auth change | Navigation reset; would have made the splash flicker | Reading the code |
| Redis connect retried for ~10 s | Boot stalled whenever Redis was down | First real run of the API |

Every fix is covered by a test, and the key server tests were checked by
re-introducing the bug and confirming the test fails.

### Still open

- ~~The WebSocket **transport** has no automated test.~~ Closed in Phase 9:
  the handshake, who is let through, delivery, reconnection and the
  signed-out cut-off are all driven over a real socket.
- Cross-instance event fan-out through Redis is untested; no Redis was
  available to test against.
- The Docker image has not been rebuilt since the crate became a library plus
  a binary. The Dockerfile was updated for it but not exercised.
- A local-only device keeps its outbox forever, since that outbox is what the
  cloud upgrade uploads. Fine at small-store volumes; compact it if storage
  ever becomes a complaint.

**Exit criteria:** two devices trading offline end with identical stock and
totals. ✅ Proven by the contract test against the live API.

---

## Phase 5 — Ready to hand to a real store ✅ Done (pending field trial)

Everything needed before a stranger uses it unsupervised.

- [x] **Filipino localisation.** Every screen in English and Filipino, chosen
      automatically from the phone or set in Settings. Owner-facing server
      errors (wrong password, email taken, too many attempts) are translated
      on the phone from the server's error codes.
- [x] **Accessibility audit.** Every main screen is checked on a 360×640 phone
      at 1.4× text, in light and dark, in both languages, empty and full of
      data, against Flutter's tap-target, labelling and contrast guidelines —
      60 checks — plus 31 measured colour-pair contrast ratios. The profit
      chart, health banner and keypad have spoken descriptions.
- [x] **Widget tests for the sale and expense flows**, driven through the
      real screens against a real database, in both languages.
- [x] **Starter catalogue.** 23 common sari-sari items offered as a reviewable
      checklist, with a clear warning that the prices are typical, not the
      owner's. Offered on the dashboard and the empty product list.
- [x] **Barcode scanning.** Checkout scanning with the camera held open,
      scanning a product's code in the editor, unknown codes offered as new
      products, and USB/Bluetooth barcode guns through the product search.
- [x] **Receipts.** Shared as text to Messenger/Viber/SMS, or printed on a
      Bluetooth ESC/POS thermal printer (58 or 80 mm), chosen in Settings.
- [x] **Crash and error reporting.** Uncaught errors kept on the phone,
      de-duplicated and capped; uploaded by cloud stores to our own endpoint,
      shareable to support from offline stores. No third-party service.
- [x] **Backups.** On the phone: a daily automatic copy (a week kept), an
      exported copy to send anywhere, and restore — including onto a new
      phone from the welcome screen. On the server: a scheduled `pg_dump`
      service with 14-day retention and a guarded restore script.
- [ ] **A real logo** — yours to provide. Replace
      `frontend/assets/brand/source/kitaza_glyph.svg` and run `make brand`.

### Defects found and fixed

| Defect | Effect | Caught by |
|---|---|---|
| Record-sale screen overflowed 94 px on a 360×640 phone | **Save button unreachable** on common budget phones | Sale flow test |
| Scan button squeezed the app bar title at large text | "Add sale" faded to invisible (contrast 1.00:1) | Contrast guideline |
| A wrong password showed "Your session expired" | Confusing sign-in errors | Reading the error path |
| Filipino plurals: "1" shown for 2, 3, 5, 7, 8, 11, 23… | "1 benta" on the dashboard for 3 sales | Starter catalogue test |
| Editing a product reset its unit to "pc" and wiped its barcode | A per-kilo item became per-piece after a price change | Reading the editor |
| Light-mode Good/Average health headlines at 4.42 and 4.44:1 | Under the WCAG AA minimum the docs claimed was met | Measured contrast test |
| Empty states, stat cards, health banner, product rows overflowed at large text | Clipped text for older owners | Accessibility audit |
| A plain file copy of the database missed recent writes | **Backups silently incomplete**, even missing tables | Backup test, confirmed by removing the fix |

### What is not verified, and why

These need hardware or people this environment does not have. None is a known
problem; each is simply untested.

- **On a real phone.** There is no Android SDK or device here. The app has
  been compiled (release web build), analysed and tested against a real
  SQLite engine, but never launched on Android or iOS.
- **Live camera scanning.** The scanning logic is tested; the camera screen
  has only been compiled.
- **Bluetooth printing.** The receipt layout and the exact ESC/POS bytes are
  tested; the Bluetooth link to a physical printer is not.
- **The Filipino wording.** Written for how owners talk at the counter, but it
  needs review by a native speaker before real stores see it.
- **The Docker backup service.** The scripts were run for real against
  Postgres 18 (backup, restore, identical content afterwards); the compose
  service wrapping them was validated but not run, as Docker is unavailable.

**Exit criteria:** five real stores using it for two weeks without the founder
in the room. Everything above is ready for that trial; the trial itself is
yours to run.

---

## Phase 6 — Multi-device and staff ✅ Done

All of it needs a cloud account; an offline store's Settings says so and
links to the cloud upgrade. That matches Phase 7, where these are what people
pay for.

- [x] **Multiple stores per owner.** Add and rename stores in Settings, switch
      from the store name on the dashboard. Every store's records stay on the
      phone, so switching is instant and works offline. Each queued change
      remembers its store and uploads there even after a switch; each store
      has its own download cursor.
- [x] **Staff accounts.** The owner adds someone by name and gets a one-time
      join code (`ABCDE-FGHJK`, one phone, one day). No email or password.
      Staff always sell; four switches add managing products, recording
      expenses, seeing profit and costs, and voiding or deleting.
- [x] **Enforced by the server, not just hidden.** Every sync row is checked
      against the sender's permissions. A phone without profit access is
      never sent a cost figure, an expense or a withdrawal, and its sales are
      costed from the catalogue so the owner's profit stays right. Staff may
      retry their own entries but never rewrite someone else's.
- [x] **Activity log.** Who recorded, changed, counted, voided and deleted
      what, on which phone and when it happened, with a "voids and
      deletions" filter. Written once per real change, so retries are not
      double-counted.
- [x] **Signed-in devices** with remote sign-out. Revoking a phone, removing a
      staff member or changing a permission takes effect on the next request,
      not when the access token expires.
- [x] **A signed-out phone says so.** It shows how many entries never reached
      the cloud and offers the way back in; the same person signing back in
      keeps those entries, anyone else starts clean.

### Defects found and fixed

| Defect | Effect | Caught by |
|---|---|---|
| Upserts matched on id alone | **A phone could overwrite another store's product, sale, expense or withdrawal** by sending its id | Reading the push path, now tested |
| A voided sale sent again was re-applied | A live stock deduction for a sale that no longer exists: the ledger disagreed with the stock count | Test, confirmed by removing the fix |
| Any failed session renewal wiped the phone's tokens | **An owner on weak signal was signed out** when their hourly token lapsed | Reading the interceptor, confirmed by removing the fix |
| A renewal whose answer was lost locked the phone out | The server had retired the token the phone still held | Reading the refresh path |
| A phone whose session ended had no way back | Syncing failed silently; after a restart, signing in as someone else **uploaded the previous person's unsent entries into the new account** | Reading session restore |
| Three count messages were missing from the plural check | Their wording was right, but nothing guarded it | A new check that lists every count message |

One more was caught in my own change before it shipped: moving a local store
to the cloud did not re-address its queued changes to the cloud store.

### What is not verified, and why

- **On a real phone**, as in Phase 5, including the device names shown in the
  device list.
- **More than one server instance.** A revoke or permission change reaches
  other instances within 20 seconds by design; only one instance was run.
- **The live socket.** The `access_changed` nudge and closing a revoked
  phone's socket are built and their parts tested, but not over a real
  WebSocket.
- **The Filipino wording** of the 115 new strings, which needs the same
  native review as Phase 5's.
- **The Docker image**, still not rebuilt since Phase 4.

Not built, deliberately: deleting a store (its history would go with it), and
switching between owner and staff on one shared phone.

**Exit criteria:** an owner and a cashier on separate phones trade for a day,
the owner's books are right to the centavo, and the log names who did what.
✅ Proven by the contract test against the live API: the cashier's phone
never holds a cost, its sale is costed correctly, its forbidden edits are
refused, and signing it out stops it.

---

## Phase 7 — Revenue ✅ Done

- [x] **Plans.** Basic ₱99 a month: cloud backup and sync for one store, on
      all the owner's phones. Pro ₱199 a month: up to five stores and staff
      accounts. A year costs ten months.
- [x] **A free tier that is genuinely useful.** Offline mode needs no account
      and no plan, with no limits. Every new cloud account, and every account
      that existed before this phase, starts with a 30-day Pro trial.
- [x] **GCash and Maya billing** through PayMongo, cards accepted too. Owners
      pay ahead for a month or a year, like buying load; nothing is ever
      charged automatically. Webhooks are signature-checked, and a payment
      reported twice counts once. A test mode serves its own checkout page so
      the whole flow runs without real money.
- [x] **Grace that never locks an owner out.** A week of grace after a
      period ends, with reminders on the home screen from five days before.
      After that the account *pauses*: new entries wait on the phone and
      upload the moment it is paid, everything already in the cloud can
      still be downloaded, and removing staff or devices is never blocked.
      The owner can also switch any phone to free offline use and keep every
      record on it.
- [x] **Fair plan changes.** Paying during a trial starts after the trial;
      paying early adds to the time left; switching plans converts the time
      left at the price ratio. Stores past a smaller plan's limit stay
      readable.

### What was checked

- Every rule on where an account stands, and every payment calculation,
  has a unit test; seven integration tests run the whole flow against
  Postgres, including one that fails if a paused owner could not remove a
  staff member.
- A live contract test: a new account paused from the start records a sale,
  the sale waits on the phone, the owner pays through the test checkout,
  and the sale uploads.
- The Dockerfile's build steps were replayed outside Docker: the release
  binary built, ran its migrations and served the checkout pages. A real
  HTTPS call to PayMongo from that binary was answered (with 401 for a fake
  key), which proves the TLS setup.

### What is not verified, and why

- **The Docker image itself.** Docker cannot be started without the
  machine owner's password. The build steps pass outside it (see above);
  the commands to build and run it are in `README.md`.
- **A real PayMongo payment.** That needs a PayMongo account and keys. The
  checkout request and the webhook signature follow PayMongo's documented
  format and are tested against it, but no real webhook has been received.
- **Handing off to the GCash and Maya apps** from the checkout page on a
  real phone, and coming back to Kitaza.
- **The Filipino wording** of the 40 new strings.

**Exit criteria:** an owner can pay with GCash or Maya, and one who stops
paying loses nothing. The second is proven end to end; the first needs a
live PayMongo account.

---

## Phase 8 — Genuine intelligence ✅ Done

Nothing here is a model. Every suggestion is arithmetic an owner can check,
worked out on the phone from that store's own records, and every card says
what it used. That is the difference between advice a store owner will
follow and a number they will ignore.

- [x] **Demand forecasting per product, driving restock suggestions.** A
      weighted average of the last four weeks, with the last seven days
      counting for more. Days the product was out of stock are left out -
      an empty shelf is not evidence of low demand - and so are days before
      the product existed. The suggestion says how fast it sells, how long
      the stock will last, and how much to order.
- [x] **Price recommendations from margin and turnover.** Anything sold
      below cost, a thin margin on something that sells well, and stock that
      barely moves. Each with the price to try and what it would add in a
      month, and none of them below ₱50 a month, which is not worth
      bothering an owner about.
- [x] **Seasonality, measured rather than assumed.** Payday weeks are
      compared with the rest of the month *in that store's own takings*, and
      only mentioned when the difference is at least 15%. Same for the best
      day of the week. A store beside a school and one beside a factory do
      not share a rhythm, and neither would survive an assumption written
      into the app.
- [x] **Anonymised benchmarks.** "Stores like yours keep 22%; you keep 14%",
      over margin, expenses against sales, and sales a day. Medians only, per
      business type and size band, and only across at least 20 other sharing
      stores. Sharing is a switch in Settings, and switching it off also
      switches off seeing everyone else's.
- [x] **Everything degrades to the Phase 3 rules.** Under ten selling days
      or five units sold, the owner's reorder level decides and the card says
      so. Under two weeks of trading, the section says to keep recording
      instead of guessing.

### Defects found and fixed

| Defect | Effect | Caught by |
|---|---|---|
| The recent-week window counted eight days | The weighting was off by a day, quietly | Forecast test |
| A brand-new store's only product was called a slow mover | The app judged a store that had not traded yet | Repository test |
| The reorder row's order line was a trailing widget | **Layout overflow** at large text in Filipino on a 360px phone | Accessibility audit |
| `make_interval(days => …)` was given a float | The comparisons endpoint returned 500 | Integration test |

### What is not verified, and why

- **On a real phone**, as with every phase since 5.
- **Comparisons with real stores.** The thresholds and buckets are tested
  against seeded data; no bucket has 20 real stores in it yet, so every
  owner will see "not enough stores" until the service has them.
- **The suggestions against a real store's judgement.** Whether an owner
  agrees with what the app says to reorder is exactly what the Phase 5 field
  trial is for.
- **The Filipino wording** of the 33 new strings.

**Exit criteria:** an owner is told something about their own store they did
not already know, and can see why it is true. The arithmetic is there on
every card; whether it tells them something new is the field trial's
question.

---

## Phase 9 — Ready to release ✅ Done

Everything between "it works on my machine" and an APK a stranger can
install. Nothing new for an owner to learn; the phase exists so the build
that reaches them is the build that was tested.

- [x] **A release that can only be signed properly.** Signing material comes
      from `android/key.properties`, which is never committed. A release
      build with no key **fails** instead of falling back to the debug key —
      that fallback is the Flutter template default, and an app signed with
      it installs fine and can then never be updated, because the real key
      does not match. A developer who only wants to run a release build
      locally passes `-PallowDebugSigning`, which is also how CI builds it.
- [x] **A build that cannot point at nowhere.** `make release-apk` and
      `make release-bundle` refuse without `KITAZA_API_URL` and
      `KITAZA_WS_URL`. The default is the Android emulator's route to the
      developer's own machine, and on a real phone it looks exactly like bad
      signal. If one ever slips out anyway, Settings → About says **Test
      build** on the phone.
- [x] **A build that says what it is.** Settings → About shows the version
      and the phone's operating system, and copies both to the clipboard,
      so an owner ringing about a problem can say which build they have. The
      same string was already attached to error reports.
- [x] **The websocket transport, tested from both ends.** Five server tests
      over a real socket on a real port: a sale reaches a listening phone, a
      made-up token gets no socket, one owner cannot listen to another's
      store, a phone revoked after it connected is hung up on, and a phone
      that drops can reconnect. The keepalive interval became a setting so
      the cut-off can be watched without waiting twenty-five seconds. Six
      more drive the app's own client against a real server: events arrive,
      an unknown topic from a newer server still triggers a sync, a frame
      that is not JSON is ignored rather than fatal, a dropped connection
      comes back, and each reconnection asks for a fresh access token
      instead of knocking forever with an expired one.
- [x] **Continuous integration.** Formatting, lints, every unit test, the
      backend integration tests against a real Postgres, and an Android
      release build, on every push and pull request.
- [x] **A release runbook**, in `docs/OPERATIONS.md`: making the keystore,
      what each release bumps, and what to check on a built APK.

### Defects found and fixed

| Defect | Effect | Caught by |
|---|---|---|
| `android:label="kitaza_app"` | The app's name on the home screen was the project folder | Reading a built APK |
| Release builds signed with the debug key | Would have installed, then been impossible to update | Reading the template gradle |
| No API URL required for a release | A handed-out APK would silently fail to reach the cloud | Reading the release path |
| One 88 MB APK carrying three processors | A third of it downloaded over mobile data for nothing | Building it |
| `CupertinoIcons` font referenced but not bundled | A missing glyph, and a warning on every build | Build output |
| `description: "A new Flutter project."` | The template default, headed for a store listing | Packaging test |
| AGP 9.1.0 after Flutter moved to 3.50.1 | Every release build failed 30 s in: Flutter now requires AGP 9.1.1+. Pinned to 9.1.1, the floor, not the newest, to change as little as possible | Building it; packaging test now checks the floor |
| `BLEServer.exe` (win_ble's Windows helper) inside the APK | An Android app carrying a Windows program is what Play Protect flags. The exclude matched `Copy` tasks, and Flutter 3.50 made `copyFlutterAssets` a custom task, so it silently matched nothing. Now matched by name and deleted from the staged assets in `doLast` | Reading a built APK; packaging test now scans any built release APK |

The app's realtime client had no tests at all before this phase — it took its
server address from a compile-time constant, so nothing could point it
anywhere. It now takes the address as an argument, which is what let the six
client tests exist.

### What is not verified, and why

- **Installing and running the APK on a phone.** It is built, signed and its
  certificate, label and minimum version read back — but nothing has run it.
  The field trial is still the first time this app meets Android.
- **The signing key itself.** The build was proven with a throwaway keystore
  that was then deleted. The real one does not exist yet, and making it is
  a decision with no undo.
- **CI has never run.** The workflow matches what `make check` does locally
  and the versions this machine uses, but no push has exercised it.
- **R8 is off.** Shrinking the Java side would save a few megabytes, but it
  can break the camera and printer plugins in ways only a real phone shows.
  Worth turning on during the field trial, not before it.
- **Android 7.0 is the floor**, inherited from Flutter and the scanner.
  Whether any owner in the trial has something older is a question for the
  trial.
- **The server image still has not been rebuilt**, as in Phase 4: no Docker
  daemon is available on this machine. This phase covers releasing the app,
  not deploying the API.

**Exit criteria:** `make release-bundle` produces a signed artefact that
identifies itself correctly. ✅ Proven, with a throwaway key.

---

## Phase 10 — Privacy and the law ✅ Done (pending legal review)

Everything the Data Privacy Act of 2012 asks of a personal information
controller, built as code rather than promised in a page nobody reads. The
documents themselves are drafts: [COMPLIANCE.md](COMPLIANCE.md) lists what
only a lawyer and the business owner can do.

- [x] **The strongest privacy feature is the one already there.** Kitaza
      records no customers at all — a sale is an amount and its items, and
      `utang` is a payment method, not a person. No customer name, number or
      address exists anywhere in the schema. That is what keeps a store owner
      from becoming a controller for their own customers merely by using the
      app. An offline store sends nothing, ever.
- [x] **Consent is a row, not a shrug.** Registration is **refused** without
      the version of the privacy notice and the terms the person was shown.
      An out-of-date version is refused too, so an app showing an old notice
      cannot collect consent for it. Raising a version asks every account
      again.
- [x] **A privacy notice and terms in the app**, in English and Filipino,
      readable without signing in and without signal, in the same plain voice
      as everything else. The terms say out loud that Kitaza is not an
      accountant and not a BIR filing tool.
- [x] **The right to a copy.** Settings → Download my records. An offline
      store shares its own backup; a cloud store gets every table keyed to it
      as indented JSON — plain JSON on purpose, since a copy you can only open
      in Kitaza is not really a copy.
- [x] **The right to erasure.** Close my account, confirmed by typing the
      store's name, then thirty days in which a mis-tap can be undone. After
      that everything cascades off the owner row. What survives is payment
      amounts in a table with **no owner column at all**, because a business
      must account for money it received and nothing about the person needs
      to be kept to do that.
- [x] **Retention is a sweep, not a promise.** Every six hours: error reports
      past ninety days, activity past two years, signed-out devices past a
      year, and accounts past their grace period. Data nobody deletes is data
      that accumulates.

### Defects found and fixed

| Defect | Effect | Caught by |
|---|---|---|
| Consent could not be given at all | No lawful basis to hold any account | Reading RA 10173 against the schema |
| No way to delete an account | The right to erasure was unavailable | The same |
| Nothing was ever deleted | Error reports and activity accumulated forever | The same |
| The export named a table that does not exist | The right to a copy answered 500 | Integration test |
| The consent links were word-sized | Below the app's own 52px tap target, unusable for the owners it is for | Writing the test that had to tap one |
| "Close my account" headed an offline store's screen | Offered something that does not exist | Widget test |

### What is not verified, and why

- **No lawyer has read any of it.** The documents are drafts written to be
  honest about what the software does. That is a different thing from being
  enforceable, and the refund and liability sections are where that gap
  matters most.
- **The operator is a placeholder.** `make release-apk` refuses to build while
  the business name and DPO address are unfilled, so it cannot be shipped by
  accident — but it also means no release can be cut until they exist.
- **No NPC registration, no DPO, no published policy URL.** All three are
  needed before a stranger uses this, and none can be done from here.
- **No Data Protection Impact Assessment.** The benchmark pooling is the part
  that warrants one.
- **The Filipino text has not been read by a lawyer or a native speaker**, and
  it is the version most owners will read.

**Exit criteria:** an owner can see what is held, take a copy of it, and have
it deleted, without asking anyone. ✅ Proven end to end, including against a
live server.

---

## Phase 11 — Money anyone can read, and fixes from testing ✅ Done

The owners Kitaza is for are not comfortable with maths or technical words.
This phase makes the home screen's money section something they can read at
a glance and trust, fixes a profit figure that was wrong for owners who
followed our own guide, and fixes four problems found while testing the APK.

Nothing here is a new feature for an owner to learn. Everything either
removes something or fixes something.

### 11.1 Profit counted stock twice (the bug)

The guide says "Buying stock counts too… if money left the till, it belongs
here", and **Stock / Puhunan is the default expense category**. But profit
also subtracts each item's cost price when it sells. An owner who did both
had their stock subtracted twice:

| What happened | Amount |
|---|---|
| Bought stock, recorded as a Stock / Puhunan expense | ₱1,000 |
| Sold all of it | ₱1,300 |
| Paid rent | ₱100 |
| Took out for personal use | ₱150 |

| | Shown today | Correct |
|---|---|---|
| Profit | 1,300 − 1,000 − 1,100 = **−₱800** | **₱200** |
| Cash kept | −₱950 | (card removed, see 11.2) |

The health banner turned red for a store that made money. The same formula
is in the dashboard, the Reports profit chart and the server, so all three
were wrong in the same way.

> **Built together with 11.8.** While building this, it turned
> out that **a keypad sale (an amount typed with no product) is stored with a
> cost of ₱0.** Under the decision below, a store that mostly uses the keypad
> would see nearly all of its sales as profit, because its stock is counted
> nowhere. 11.8 gives every sale a puhunan, keypad sales included, which is
> what makes the decision below correct for every store. 11.1 is built
> together with 11.8, not before it.

**Decision: stock is counted when it sells, never when it is bought.**
Profit = Sales − puhunan of the items sold − running expenses. It is the
definition the README already gives, it keeps profit steady from day to day
(a restocking day is not a "loss"), and the pricing suggestions already
depend on cost prices. The alternative, money in minus money out with no
cost prices, was rejected: the health banner would swing between red and
green with every restock.

- [x] **Remove Stock / Puhunan from the expense category picker.** The
      default category becomes Other. Restocking stays where it already is:
      the product's Stock on hand, in its editor.
- [x] **Old Stock / Puhunan expenses stay in the records** and in Expense
      history, labelled "Stock (not counted in profit)", but are left out of
      every total. Deleting them would lose records the owner typed in.
- [x] **The server keeps accepting the `inventory` category** so that phones
      still on an older version can sync. It is simply left out of totals.
- [x] **One formula, in both places:** `DashboardRepository` and
      `ReportDao` (Dart), and `dashboard_service.rs` and the reports service
      (Rust). Expense totals exclude `inventory`. The health score's inputs
      follow automatically. Both test suites get the worked example above as
      a case and must give ₱200.

### 11.2 A money section with no maths in it

Today: four cards (Sales, Expenses, Profit, Cash kept) with a percentage,
a "Cost of goods" figure that is not part of the number above it, and a
"Cash kept" that is not cash (it counts utang as if it were in the drawer).

```
You earned   ₱200            ← the big number, green or red
Sales        ₱1,300  5 sales
Expenses     ₱100

How is this counted?  ›
You took out ₱150  ›
```

- [x] **Remove the Cash kept card.** "You took out ₱150" already sits below.
- [x] **Remove "15% of sales"** under profit. Green or red says it without a
      percentage.
- [x] **Remove "Cost of goods ₱X"** under Expenses. It moves into the
      explanation below.
- [x] **"You earned" becomes the first and biggest figure**, with Sales and
      Expenses smaller under it. Staff without `view_profit` still see only
      Sales, as today.
- [x] **"How is this counted?"** opens one sentence built from the owner's
      own numbers: *"You sold ₱1,300. Those items cost you ₱1,000. You spent
      ₱100 on other things. So you earned ₱200."* This is also the sentence
      we use when teaching an owner.
- [x] **Missing cost prices are shown, not hidden.** An item with no cost
      price counts its whole price as profit. When any were sold in the
      period: *"Add the puhunan to 3 items so we can count what you
      earned"*, which opens those items.
- [x] **The Reports screen gets the same treatment**: same formula, same
      words, no percentages an owner has to interpret.
- [x] **Health banner reasons that quote a percentage are reworded** into
      plain sentences.
- [x] **Unused code removed:** `grossProfit`, `averageSaleValue` and
      `cashMovement` on `DashboardSummary`. The server payload keeps its
      field names so older phones do not break; the values follow the new
      formula, documented in `API.md`.

**How 11.2 was built, where the plan left a choice:**

- A loss reads **"You lost ₱50"** in red, not "You earned −₱50": owners
  misread a minus sign, and "earned" a negative number is a contradiction.
- The explanation adds short notes under the sentence only when they apply:
  the keypad share, items with no puhunan, that stock is not an expense, and
  that money taken out is not taken from what was earned.
- **"Add the puhunan"** opens a list of exactly those items; each opens the
  product editor. Shown only to someone who may edit products, since nobody
  else can act on it.
- The money section uses its own strings; the five that only the old cards
  used (Profit, Cost of goods, margin, Cash kept, After withdrawals) are gone.
- Not changed: the margin on each product tile and in the price suggestions.
  Those are about one item's price, read while pricing, not the money section;
  rewording them is a separate change.

### 11.3 The guide says the right thing

- [x] "Buying stock counts too" becomes *"Don't record stock as an expense.
      Kitaza already counts your puhunan every time you sell. Use Restock on
      the product instead."* English and Filipino.
- [x] "Reading your numbers" uses the "How is this counted?" sentence.

### 11.4 Selling more than is on the shelf

Today an out-of-stock item can be added to a sale and the count goes below
zero, on the phone and on the server.

Blocking every product would break items whose stock the owner never counts
(ice, load, a scoop of rice), which all sit at 0 because nobody entered a
number. So the block is per product.

- [x] **A "Keep count of stock" switch on each product.** On: the app counts
      it, warns when low, and stops sales beyond the count. Off: never
      blocked, never "low". Existing products start **on** if they have stock
      above zero or any restock in their history, **off** otherwise, so
      nothing an owner sells today is suddenly blocked.
- [x] **When a counted item runs out at the counter:** *"Only 2 left. Add
      stock first?"* with a button straight to Restock for that item. A
      cashier without `manage_products` sees *"Ask the owner to add stock."*
- [x] **Keypad (amount-only) sales are never blocked.** They have no product.
- [x] **The server never rejects a synced sale.** Two phones offline can both
      sell the last item; the sale really happened and refusing it would lose
      money. The phone blocks at the counter; anything that still goes below
      zero shows as *"0 left — please recount"*.
- [x] Schema: `track_stock` on `products`, in a Postgres migration and a
      SQLite migration, carried by sync.

**How 11.4 was built, where the plan left a choice:**

- **"Add stock" opens the item's editor**, where Stock on hand is changed.
  There is no separate Restock screen; "Restock" is only the badge on a low
  item, so 11.1's "the product's Restock button" and the guide now name the
  real field. The sale stays as it was, and the cart learns the new count on
  the way back.
- **A new item follows the stock typed in** until the owner touches the
  switch: typed stock turns it on, none leaves it off. The repository and the
  server use the same default, so a starter-catalogue item nobody has counted
  is never blocked. The reorder level is hidden while it is off.
- **A phone older than 11.4 cannot undo the switch:** it sends no
  `track_stock`, and the server keeps the stored value.
- **Both migrations use the same rule** (stock above zero, or any delivery or
  count in the ledger). The server's also moves `updated_at` on the items it
  turns off, so every phone pulls the server's answer instead of trusting its
  own copy of the ledger.
- **A scanned item that has run out** shows "Coke: none left" under the
  camera; the question waits until the camera closes, so it never hides the
  view.
- Tests: `backend/tests/stock_tracking_test.rs` (5, including the backfill
  rule on real rows), `frontend/test/features/sales/stock_limit_test.dart`
  (12), and the phone migration in `schema_migrations_test.dart`.

### 11.5 The scanner adds the same item again and again

[scanner_screen.dart](../frontend/lib/features/scanning/scanner_screen.dart)
ignores the same code for 1.5 s **after it was added**, so a barcode left in
view is added again every 1.5 s, which happens easily while the camera focuses.

- [x] **The same code is added again only after it has left the camera** for
      at least 0.8 s, then come back. A different code is added straight away.
      To sell three of something: scan it three times, moving it away in
      between, or tap + in the cart.
- [x] The rule lives in a small `ScanGate` class with an injectable clock, so
      it is tested without a camera: held in view for 10 s gives one item;
      out and back in gives two; two different codes in a row give two.
- [x] The line under the camera says what happened: *"Coke 1.5L added · 2 in
      the cart"*.

### 11.6 Editing expenses and withdrawals

Today both can only be deleted, and only by swiping, which most owners never
find. Neither can be edited.

- [x] **Tap a row to open it**, with **Edit** and **Delete** buttons. Swipe
      to delete stays as a shortcut.
- [x] **Edit reuses the recording screen**, filled in. Saving keeps the same
      id, so it syncs as an update. The server already upserts on id, and
      already only lets staff change their own expenses.
- [x] **Who may edit: the owner.** *Changed from the plan:* staff were to
      edit their own expenses, but the phone does not store who recorded an
      expense, and the server refuses a staff edit to anyone else's. Offering
      Edit to staff would have let them make changes the server silently
      throws away. Staff still record, and delete where allowed. Storing the
      recorder on the phone would make staff edits possible later.
- [x] **Edits are in the activity log:** *"Ana changed an expense from ₱100 to
      ₱1,000"*. The server only logs a new expense today, not a change.
      Logged only when the amount or category changed, so a retried sync
      logs nothing.

### 11.7 A product must have a name

The product editor already refuses an empty name, but the server does not:
its check (`length(min = 1)`) counts spaces, and the name is trimmed **after**
the check, so `"   "` is stored as an empty name. Anything that reaches the
server by sync or the API can create a product nobody can find at the counter
or read on a receipt.

- [x] **Server:** the name is trimmed first and must have at least one
      character left, checked in `ProductService::save`, so the product
      endpoint and the sync push both refuse it, and a sync batch refuses only
      that product. (A completely empty `""` was already refused by the
      request check, for the whole batch; the phone can no longer send one.)
- [x] **Phone:** `ProductRepository.save` refuses a blank name too, so no
      screen, present or future, can store one, not only the editor.
- [x] Tests on both sides: empty, spaces only, and a real name with spaces
      around it (saved trimmed).

### 11.8 Every sale counts its puhunan

Found while building 11.1, and reported by the owner from testing: *a sale
does not always add to the cost of goods.* Picking a product from the list
does (price × quantity, at the product's cost price), and a helper's phone
that has no cost prices is covered too, because the server costs those
sales from the catalogue. Two kinds of sale are not:

| Sale | Puhunan counted today | Effect |
|---|---|---|
| Typed on the keypad (no product) | **₱0, always** | The whole amount counts as profit |
| A product with no cost price | ₱0, and stays ₱0 after the cost is added later | Same, for that item |

The keypad is how most sari-sari sales are recorded, so this is not an edge
case: for a keypad-heavy store, profit is close to the whole of its sales.

**Decision: keypad sales get an estimated puhunan from one store setting.**
The owner is asked once, in plain words: *"When you type a sale on the
keypad, about how much of every ₱100 was puhunan?"* Kitaza suggests the
answer from the store's own products (the typical cost against price, to
the nearest ₱5), or ₱80 when no product has a cost price yet.

Rejected: asking for the puhunan on every keypad sale (it turns a
five-second sale into a sum the owner cannot do at the counter); and a
"money in − money out" profit for keypad stores (a restocking day shows a
loss, and the store would read its numbers differently from every other).

- [x] **The estimate is applied when the numbers are read, not stored on the
      sale.** Cost of goods = the cost of product lines + (the setting ×
      keypad sales). Past keypad sales are covered straight away, a changed
      setting re-estimates them, and nothing about how a sale syncs changes.
      Same formula in Dart (dashboard and Reports) and Rust (dashboard,
      Reports and benchmarks), with mirrored tests.
- [x] **A product sold before its cost price was set** is costed from the
      product's current cost price when the line says ₱0, on the same
      principle: the number on screen should be the best one Kitaza knows,
      not a ₱0 frozen at the time of the sale.
- [x] **The setting lives on the store**, on the server and the phone, the
      same way benchmark sharing does: a `stores` column (Postgres migration
      and SQLite migration), on the store profile, changed by the owner only,
      in Settings → Store. Empty means "not asked yet"; the suggestion is used
      until the owner answers.
- [x] **Asked once, where it matters:** the first time the money section has
      keypad sales and the owner has not answered, a card says *"We guessed
      ₱80 of every ₱100 you type on the keypad is puhunan. Is that about
      right?"* with **Yes** and **Change**.
- [x] **"How is this counted?" says when a figure is an estimate:** *"Those
      items cost you about ₱1,000"*, with "about" only when keypad sales are
      in it.
- [x] Tests: a keypad sale of ₱100 at ₱80 adds ₱80 to cost of goods on the
      phone and the server; changing the setting changes past figures; a
      product line at ₱0 uses the current cost price; staff phones cannot
      change the setting.
      (`backend/tests/money_test.rs` and `frontend/test/data/money_test.dart`
      run the same cases and get the same figures;
      `test/features/dashboard/money_section_test.dart` covers the screen.)
- [x] **Where the share is set:** Settings → *Counting your money*, owner
      only, on offline and cloud stores alike (a cloud store saves it through
      `PATCH /stores`, an offline one on the phone).

### Order of work

1. ✅ 11.5 scanner, then 11.6 editing and 11.7 names: small, separate, and they unblock
   testing on a phone.
2. ✅ 11.8, 11.1 and 11.2 together: every sale's puhunan, the formula, and the
   screen that shows it. 11.1 is only correct once 11.8 is in.
3. ✅ 11.3 guide text, written against the finished screen.
4. ✅ 11.4 stock limit last: it adds a switch to every product.

### What it costs

No new packages. Two new columns (`products.track_stock`, and the keypad
puhunan setting on `stores`). No change to the
server budget: the dashboard queries gain one `category <> 'inventory'`
filter and one count of sold items with no cost price, both on indexed
columns already scanned by the same query.

### Risks

- **Owners who have only ever recorded stock as expenses, with no cost
  prices,** have been seeing roughly the right profit by accident. After
  this, their profit goes up until they fill in cost prices. The
  "Add the puhunan" prompt is what tells them, and it is why that prompt is
  part of this phase, not a later one.
- **"Keep count of stock" is one more switch.** It is defaulted so no owner
  has to touch it, and it removes low-stock warnings on items nobody counts,
  which were noise.
- **The Filipino wording** needs reading by a native speaker before release,
  as in Phase 10.

**Exit criteria:** the worked example in 11.1 shows ₱200 on the phone and the
server; an owner can say what each figure on the home screen means after
reading "How is this counted?" once; a barcode held in front of the camera
adds one item; a counted item cannot be sold past zero at the counter; an
expense and a withdrawal can be found, edited and deleted without knowing
about swiping. `make check` clean.

**Where the exit criteria stand:** every item is covered by a passing test
except two. *An owner can explain the home screen* needs a real owner, as in
Phase 5. *`make check` clean* is held back by something outside this phase:
Flutter 3.50 marks `package:flutter/material.dart` as deprecated, so
`flutter analyze` reports an info on every file that imports it (134 files,
most untouched here) and exits non-zero. Formatting, every other analyzer
rule, and all tests on both sides pass. Moving to `material_ui` is its own
change.

---

## Phase 12 — Deleting, sales by day, and withdrawals you can see ✅ Done

Four reports from testing the Phase 11 APK:

1. The "Void this sale?" box has a "Keep it" button and a "Void sale" button
   that looks like the safe choice. Owners do not say "void".
2. Sales are one long list; a week of sales is hard to read day by day.
3. *"Owner withdrawal features not working (dili mo minus sa earnings)"* and
   *"no owner withdrawal chart/record"*.
4. *"Can't delete products"*: there is no Delete anywhere. The repository
   can remove a product; no screen calls it.

### 12.1 One delete box, the same everywhere

```
┌──────────────────────────────┐
│ Delete this sale?          ✕ │
│ The amount is removed from   │
│ your totals and any stock is │
│ put back.                    │
│ ┌──────────────────────────┐ │
│ │         Delete           │ │  ← red
│ └──────────────────────────┘ │
└──────────────────────────────┘
```

- [x] **✕ in the top right closes it**; there is no "Keep it" button.
- [x] **One red "Delete" button.** "Void" is gone from every word an owner
      reads ("Sale deleted."). Underneath nothing changes: the sale is
      soft-deleted, stock goes back, and it syncs as before.
- [x] **The same box for every delete:** sales, products, expenses and
      withdrawals, so an owner learns it once.

### 12.2 Sales grouped by day

**Decision (owner's choice):** *Today* lists its sales straight away, as now.
*This week* and *This month* show one card per day:

```
┌────────────────────────────────────┐
│ Yesterday · Mon 7 Dec          ›   │
│ 4 sales · ₱330.00 · ₱110.00 profit │
└────────────────────────────────────┘
```

- [x] **A day card** shows the day ("Today", "Yesterday", the weekday, then the
      date), how many sales, the total, and the profit for someone allowed
      to see profit.
- [x] **Tapping it opens that day's page** (`/sales/day/2026-12-07`): the
      day's totals at the top, then every sale with its time, payment method
      and each item (name, quantity × price, line total). Tapping a sale
      opens its receipt; Delete is on each sale for someone who may delete.
- [x] The day page reads its own day from the database, so it is complete
      however many sales the period list holds.

### 12.3 Withdrawals you can see

**Decision (owner's choice):** "You earned" stays profit. Taking money home
is not a cost of the store, and subtracting it would turn the health banner
red in a week the owner simply paid themselves. Under it, the money section
now shows the subtraction the tester was looking for:

```
You earned            ₱200.00
You took out          ₱150.00  ›
Left in the business   ₱50.00
```

- [x] **"You took out" and "Left in the business"** under "You earned", for
      the owner and anyone allowed to see profit, whenever anything was taken
      out. Tapping it opens Withdrawals.
- [x] **Withdrawals can always be reached** from the home screen. The card
      used to appear only after a sale or expense in the period.
- [x] **Reports get a "Money you took out" card**: the period's total and
      one bar per day it happened (the latest 7 days), with "See all" for
      the owner, which opens Withdrawals.
- [x] "How is this counted?" ends with *"You took out ₱150, so ₱50 is left
      in the business."*

### 12.4 Deleting a product

- [x] **Delete on the product's page**, for someone allowed to manage
      products, using the box from 12.1: *"Delete Coke 1.5L? Past sales keep
      its name. It stops showing in your products and at the counter."*
- [x] Past sales, receipts and reports keep the name; the product leaves the
      list, the counter and the scanner. It syncs as a deletion.
- [x] **Deleting frees the barcode,** on the phone and on the server. The
      server's one-barcode-per-store index also covers deleted rows, so
      without this an owner who deleted an item and added it again with
      the same code was refused.

### Decided while building

- **Swiping a row asks too.** Expenses and withdrawals could be deleted by
  one swipe with no question; the swipe now opens the same box. A shared
  `SwipeToDelete` row also hides itself the moment it is swiped away:
  before, the row stayed in the list until the database reload finished,
  and any rebuild in that gap was a Flutter error (found by the new test).
- **Delete is a button on each sale,** not the long-press it used to be,
  which nobody found.
- **Profit per sale and per day uses the Phase 11 counting** (keypad sales
  at the store's puhunan share), so a day's profit on the Sales screen adds
  up to "You earned" on the home screen. It used to count a keypad sale's
  puhunan as ₱0.
- **"Void" stays in the server's activity names** (`sale_voided`) and API;
  only the words an owner reads changed.

### What it costs

No new packages and no schema change. The day cards add one grouped query
(by local date) per Sales screen load; the day page reads one day's sales.

**Done when:** every delete uses the ✕ and red Delete box; a week of sales
reads as day cards and each opens its own page; the home screen shows what
was taken out and what is left; Reports show withdrawals; an owner can
delete a product. Tests on each.

**Where it stands:** every item has a passing test (590 phone tests, all
server integration tests). Not yet seen on a real phone or in Firefox; the
Filipino wording (*Burahin*, *Binura ni …*) needs a native speaker's read,
as in Phases 10 and 11.

---

## Risks and how the build answers them

| Risk from the brief | How this plan answers it |
|---|---|
| Owners dislike complex systems | Three buttons on the dashboard: Add sale, Expense, Profit. Five navigation destinations, no more. |
| Data entry discipline | Quick-amount keypad, no required fields beyond the amount, no network wait. |
| Competitors (Loyverse, Square, Shopify) | Offline-first on cheap Android hardware, peso-native, Filipino payment methods including utang, ₱99 pricing. |
| Owners prefer notebooks | Phase 5 exists entirely for this. Nothing else matters if the first week is confusing. |

## Non-goals, for now

Deliberately out of scope so they do not creep in: full accounting and BIR
filing, e-commerce, supplier ordering, payroll, and a customer loyalty
programme. Each is a product of its own.
