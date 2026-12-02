# Operations

For whoever runs the Kitaza server: backups, restores, and reading the error
reports phones send in.

---

## Backups

### Server

The `backup` service in `docker-compose.yml` runs `infra/backup/backup.sh`
once a day and keeps 14 days of dumps in `./backups` on the host.

```bash
make backup                              # take one now
ls backups/                              # kitaza-20260922-073359.dump ...
```

Each dump is written under a temporary name and renamed only after
`pg_restore --list` has read it back, so a file named `kitaza-*.dump` is always
complete.

| Variable | Default | |
|---|---|---|
| `BACKUP_DATABASE_URL` | the compose Postgres | Point at Supabase to back up a hosted database. |
| `BACKUP_RETENTION_DAYS` | `14` | |
| `BACKUP_INTERVAL_HOURS` | `24` | |

**Supabase.** Supabase takes its own daily backups on paid plans, with
point-in-time recovery as an add-on. Running this service against Supabase as
well gives you copies you hold yourself, which is worth having.

**Copy dumps off the server.** A backup on the same disk as the database does
not survive the disk. Sync `./backups` to object storage or another machine.

### Restoring the server

```bash
make restore DUMP=backups/kitaza-20260922-073359.dump
```

This replaces **everything** in the target database with the dump's contents,
so the script refuses to run without `--yes-replace-everything`, which the make
target passes only when `DUMP` is given. To inspect a dump without touching
production, restore into a scratch database instead:

```bash
createdb kitaza_check
infra/backup/restore.sh backups/kitaza-....dump postgres://.../kitaza_check --yes-replace-everything
```

The restore runs in a single transaction: it either completes or changes
nothing. The migration history is part of the dump, so the API will not try to
re-run migrations against a restored database.

### Phones

Offline stores have no server copy at all, so the app protects them itself:

- **Automatic:** one copy a day on the phone, the last seven kept. Protects
  against a corrupted database, not a lost phone.
- **Export:** Settings → *Save a backup copy* sends a `.kitaza` file anywhere
  the owner chooses — Messenger, Drive, email. This is what survives a lost
  phone; encourage owners to do it weekly.
- **Restore:** Settings → *Restore from a backup file*, or on a new phone,
  *Restore from a backup file* on the welcome screen. The app shows the
  store name, the number of sales and the date of the last entry before
  replacing anything.

Cloud stores need none of this — the server is their backup — but can still
export a copy.

---

## Error reports

Phones record errors nobody handled. Cloud stores upload them after each sync;
offline stores can send them from Settings. Reports hold the error type,
message and stack, the app version and the phone's OS — no sales, amounts,
names or customer details. They are kept for 90 days.

What is breaking most in the current release:

```sql
SELECT app_version,
       error_type,
       left(message, 80)        AS message,
       COUNT(DISTINCT owner_id) AS stores_affected,
       SUM(occurrences)         AS times
FROM client_error_reports
WHERE last_seen > now() - interval '7 days'
GROUP BY app_version, fingerprint, error_type, left(message, 80)
ORDER BY stores_affected DESC, times DESC
LIMIT 20;
```

The full stack for one of them:

```sql
SELECT stack FROM client_error_reports
WHERE fingerprint = '<fingerprint>' ORDER BY last_seen DESC LIMIT 1;
```

Rank by `stores_affected` rather than `times`: one phone in a crash loop can
produce thousands of occurrences of a bug that affects nobody else.

---

## Taking payments

`KITAZA_BILLING` decides:

| Value | Meaning |
|---|---|
| `off` | Nothing is charged; every cloud account has every feature. The default outside Docker. |
| `test` | Plans are enforced, and checkout is a page on this server with a pay button. The Docker Compose default, for trying the flow. Never in production. |
| `paymongo` | Real payments. Needs `KITAZA_PAYMONGO_SECRET_KEY` and `KITAZA_PAYMONGO_WEBHOOK_SECRET`. |

For PayMongo:

1. In the PayMongo dashboard, enable GCash, Maya and cards on the account.
2. Create a webhook pointing at
   `<KITAZA_PUBLIC_URL>/api/v1/billing/webhooks/paymongo` for the event
   `checkout_session.payment.paid`, and put its secret in
   `KITAZA_PAYMONGO_WEBHOOK_SECRET`.
3. Set `KITAZA_PUBLIC_URL` to the address phones reach the server at; the
   checkout returns the owner's browser to `/billing/return` there.
4. Start with the test keys (`sk_test_…`) and pay a test checkout before
   switching to live keys.

If a webhook is missed, the payment shows in PayMongo but the owner's plan
has not moved. Re-send the event from the PayMongo dashboard: the handler
extends the subscription, and ignores an event it has already acted on, so
re-sending is always safe. Payments still waiting on their webhook:

```sql
SELECT id, owner_id, plan, months, amount, provider_reference, created_at
FROM payments WHERE status = 'pending' ORDER BY created_at DESC;
```

A pending row can also be a checkout the owner opened and abandoned; those
are harmless and never extend anything.

`KITAZA_TRIAL_DAYS` (30) and `KITAZA_GRACE_DAYS` (7) tune the trial and the
grace week. Accounts that existed before billing was added were given a
30-day trial by migration 7.

---

## Comparisons between stores

Owners see "stores like yours" figures only when at least 20 other sharing
stores of the same business type and size band have traded in the last 30
days. Until the service has that many, every owner sees "comparisons appear
once enough stores your size are sharing", which is the expected state
early on.

To see how close a bucket is:

```sql
SELECT s.business_type,
       width_bucket(month.total, ARRAY[30000, 150000]) AS size_band,
       count(*) AS stores
FROM stores s
JOIN LATERAL (
    SELECT COALESCE(SUM(total_amount), 0) AS total, COUNT(*) AS sales
    FROM sales WHERE store_id = s.id AND deleted_at IS NULL
      AND occurred_at >= now() - interval '30 days'
) month ON TRUE
WHERE s.share_benchmarks AND month.sales >= 20
GROUP BY 1, 2 ORDER BY stores DESC;
```

Medians are held in each instance's memory for six hours, so a change in
the data shows up within that. Nothing about comparisons is stored; they
are computed from the sales and expenses tables on the way out.

---

## Devices and staff

Owners manage both from the app: *Settings → Stores and staff*. Support rarely
needs to, but when an owner cannot reach a phone at all:

```sql
-- Every phone signed in to an owner's account, newest activity first.
SELECT s.id, s.device_name, st.display_name AS staff, s.last_seen_at
FROM device_sessions s
JOIN owners o ON o.id = s.owner_id
LEFT JOIN staff_members st ON st.id = s.staff_id
WHERE lower(o.email) = lower('<email>') AND s.revoked_at IS NULL
ORDER BY s.last_seen_at DESC;

-- Sign one out. Its refresh tokens die with it.
UPDATE device_sessions SET revoked_at = now() WHERE id = '<session id>';
UPDATE refresh_tokens  SET revoked_at = now() WHERE session_id = '<session id>';
```

Each API instance remembers who a session belongs to for 20 seconds, so on a
multi-instance deployment a revoke can take that long to reach every
instance. The phone finds out on its next request and shows its signed-out
screen; nothing on it is deleted.

**Upgrading a server from before Phase 6** runs migration 6, which turns every
live refresh token into a device session and drops dead ones. Phones already
signed in stay signed in: their next request is refused once for lacking a
session id, and they renew silently.

---

## Running the tests that need services

```bash
make test-integration TEST_DATABASE_URL=postgres://...   # needs CREATEDB
make test-contract CONTRACT_API=http://localhost:8080/api/v1
```

Neither needs Redis: the API degrades gracefully without it, and so do the
tests.

---

## Cutting a release

### The signing key, once

An Android app is tied to the key that signed it for life. If the key is
lost, no later release can replace the app on anyone's phone; they would have
to uninstall it, and uninstalling takes the store's records with it.

```bash
keytool -genkeypair -v -keystore kitaza-release.jks -storetype PKCS12 \
  -keyalg RSA -keysize 2048 -validity 10000 -alias kitaza
```

Keep the file **outside the repository** and keep a backup somewhere that is
not the release machine. Then copy `frontend/android/key.properties.example`
to `key.properties` and fill in the path and passwords. Both the keystore and
that file are git-ignored, and the build refuses to produce an unsigned
release rather than quietly signing with the debug key.

### Each release

0. Check [COMPLIANCE.md](COMPLIANCE.md). The build refuses while the privacy
   notice still carries placeholder business details, and there are other
   things on that page — NPC registration, a published policy URL — that no
   check here can enforce.
1. Bump `version:` in `frontend/pubspec.yaml` — `1.2.0+14`, where the number
   after `+` must go up every time or phones will not treat the build as
   newer. Both the Android version name and version code come from that one
   line.
2. `make check` — formatting, lints and every test in both codebases.
3. Build, telling it where the API lives:

```bash
make release-bundle \
  KITAZA_API_URL=https://api.kitaza.ph/api/v1 \
  KITAZA_WS_URL=wss://api.kitaza.ph
```

`release-bundle` produces the `.aab` to upload to Play; `release-apk`
produces one APK per processor, for handing to an owner directly. The APKs
are about 32 MB each, against 88 MB for a single file carrying every
processor, which matters to someone downloading on mobile data.

Without those two variables the app carries the developer default, which
points at a machine no owner's phone can reach. The build refuses, and if one
ever slips through, Settings → About says **Test build** on the phone itself.

### Checking a build before it goes out

```bash
apksigner verify --print-certs app-arm64-v8a-release.apk
aapt2 dump badging app-arm64-v8a-release.apk | head -2
```

The certificate fingerprint must match the one used for every previous
release, and the label must read `Kitaza`.

No Windows program may be inside it (the printer plugin's `win_ble` brings
`BLEServer.exe`, which Play Protect treats as a malware sign). This must print
`0`, and `flutter test test/release` checks every built release APK for it:

```bash
unzip -l app-arm64-v8a-release.apk | grep -c '\.exe$'
```

The app needs Android 7.0 (API 24) or newer — Flutter's own floor, and the
camera scanner's. Anything older cannot run it.
