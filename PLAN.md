# UPI Expense Tracker — Detailed Build Plan

## 1. Goal (in one paragraph)

A **100% offline Android app for personal use** that reads incoming UPI/bank SMS after the user grants SMS access, extracts only the small set of payment fields it needs (amount, direction, date/time, counterparty, account last-4, UPI ref), stores them locally, and asks the user to assign a category. When a recurring payment appears again (e.g. ₹15 to the same tea stall, or the same ₹15 amount), the app **suggests the category used last time** and lets the user accept it in one tap or pick any of their own categories. No account, no network, no cloud, no analytics.

---

## 2. Confirmed decisions

| Decision | Choice | Why |
|---|---|---|
| Stack | **Flutter 3.24.4 + tiny Java Android platform channel**, **zero third-party pub packages** | Flutter, JDK and Android SDK are already installed (SDK/JDK from Unity's Android Build Support). No new tools or SDK installs required. Java compiles via Flutter's generated Gradle project — no Kotlin compiler needed. |
| Distribution | **Personal sideload APK** | Avoids Google Play's SMS permission declaration/review while `READ_SMS` still works via Android's default sideload allowlist + runtime grant. |
| Transactions | **Debits + credits** | Track spending and incoming money/refunds separately; do not silently net refunds against merchant spend. |
| Repo | Private GitHub repo `ManasDey1003/upi-expense-tracker` | Confirmed logged in via `gh` as `ManasDey1003`. |
| Categorization | **Suggest, never auto-assign silently** | Matches the requested flow: suggestion + one-tap accept or pick any created category. |

---

## 3. Environment findings & Step 0 (build readiness)

Installed and usable **right now**:
- Flutter `3.24.4`, Dart `3.5.4` at `D:\flutter_windows_3.24.4-stable\flutter`
- Unity `6000.4.0f1` → Android Build Support installed, providing:
  - **Android SDK**: `C:\Program Files\Unity\Hub\Editor\6000.4.0f1\Editor\Data\PlaybackEngines\AndroidPlayer\SDK`
    - `platforms`: android-34, 35, 36 · `build-tools`: 36.0.0 · `cmdline-tools`: 16.0 · `platform-tools`: adb
  - **OpenJDK**: `...\AndroidPlayer\OpenJDK` (`javac.exe` verified)
  - **NDK**: `...\AndroidPlayer\NDK`
- `adb` 37.0.3 on PATH, Git, GitHub CLI logged in.

**One snag to fix before the first Gradle build** (not an install — just configuration):
1. Flutter's global config pointed at a stale, non-existent `D:\AndroidSDKInstall`. Already repointed to Unity's SDK via `flutter config --android-sdk "..."`.
2. Unity's SDK lives under `C:\Program Files`, which is **not writable** by a non-elevated process, so SDK licenses could not be persisted (`licenses` folder creation denied). Gradle/sdkmanager may also need to write there.
   - **Done:** copied `platforms`, `build-tools`, `platform-tools`, `cmdline-tools` to writable `D:\AndroidSDK`, pointed Flutter at it, accepted licenses, and verified `[√] Android toolchain (Android SDK version 36.0.0)`. `JAVA_HOME` points to Unity's `...\AndroidPlayer\OpenJDK`.

---

## 4. Architecture (offline-first, minimal data)

```
Incoming SMS
     │
     ▼
SmsReceiver (Java, manifest-declared, SMS_RECEIVED broadcast — exempt from implicit-broadcast restrictions)
     │  quick pre-filter: known sender ID OR (amount marker + direction/status keyword)
     │  drop OTPs, promos, balance enquiries immediately
     ▼
Transient queue: <filesDir>/sms_queue.jsonl  (sender, body, receivedAt — deleted after processing)
     │
     ▼  (on app launch/resume: drain queue + backfill content://sms/inbox where date > lastSyncTs)
SmsBridge (Java, MethodChannel)
     │  returns only the filtered messages
     ▼
Dart SMS Parser (pure Dart, unit-testable)
     │  normalize → status gate → direction → amount(paise) → counterparty → date → account last4 → ref
     │  confidence score + deduplication (bank SMS + UPI app SMS for one payment)
     ▼
Local store (JSON files in app-private <filesDir>, no SQLite dependency needed)
     ├── transactions.json     (minimal parsed fields only; NO raw SMS bodies)
     ├── categories.json       (user-created categories)
     ├── merchant_memory.json  (alias → user's chosen category, learned from confirmations)
     └── settings.json         (lastSyncTs, schemaVersion, parserVersion)
     │
     ▼
Suggestion engine → Pending list → user confirms or picks a category → memory updated
```

### Why this design is reliable on modern Android
- A **non-default** SMS app can read SMS with `READ_SMS` and receive `SMS_RECEIVED` with `RECEIVE_SMS`. No need to become the default SMS app (which would hijack the user's messaging app).
- `SMS_RECEIVED` is explicitly exempt from Android 8+ implicit broadcast restrictions, so **no foreground service or wake lock is needed**. `onReceive()` stays fast: extract PDUs with `Telephony.Sms.Intents.getMessagesFromIntent(intent)` (the provider row may not exist yet), pre-filter, append one small JSON line, return.
- **Backfill on launch** covers gaps from force-stop (Android 15+), permission auto-reset (API 33+), or app updates: query `content://sms/inbox` with `date > lastSyncTs`, dedupe, update `lastSyncTs`.
- **No `INTERNET` permission.** Flutter's debug manifest adds it for hot reload; strip it in the release manifest with `<uses-permission android:name="android.permission.INTERNET" tools:node="remove"/>` (keep only for debug builds if hot reload is needed).

---

## 5. SMS parsing specification

### 5.1 Normalization
Unicode NFKC, `₹` → `Rs`, normalize dashes/quotes/whitespace, strip DLT header (`-SBI-`, `HDFC Bank:`, …) and trailing footers (`Call 1800…`, `Not you?…`, `To opt out…`, `T&C apply`).

### 5.2 Order of operations (important)
1. **Extract & mask labeled fields first**: balance (`Avl Bal: Rs.12,345.67`), account (`A/c XXXX1234` → keep `last4` only), UPI ref (`UPI Ref: 418926741032`), date (`12-01-26`, `12 Jan 2026`, `12Jan26`, ISO), time (`11:05 AM`, `14:32:10 IST`). Mask their character spans so those digits can never be mistaken for the amount.
2. **Status gate** (before direction): `failed`, `declined`, `rejected`, `not debited`, `will be debited`, `pending`, `mandate created/enabled`, `OTP` → **ignore**. Exception: `reversed and credited` / `credited back` = successful CREDIT; `will be reversed` = ignore until credited.
3. **Direction**: weighted keywords — DEBIT (`debited`, `paid`, `sent`, `spent`, `transferred`, `towards`, `you paid`), CREDIT (`credited`, `received`, `refund`, `cashback`, `reversed`, `deposited`). Decide counterparty by **direction + verb**, not by the word `to`/`from` (they reverse between debits and credits).
4. **Amount**: currency-anchored regex `(?:₹|\b(?:Rs\.?|INR)\s*)([0-9][0-9,]*(?:\.[0-9]{1,2})?)\s*(?:/-)?`; fall back to verb-anchored only if needed. Store **integer paise** (never float). Pick the currency amount outside the masked balance span.
5. **Counterparty**: prefer friendly name after the payment verb, else UPI VPA (`NAME@okaxis`, `SWIGGY@UPI`); strip `@bank` suffix for display, keep raw VPA separately; never treat `A/c XXXX` as counterparty. Flag generic names (`PhonePe`, `Google Pay`) as low confidence.
6. **Confidence score**: +2 currency amount, +2 direction, +1 date, +1 account/ref, +1 counterparty, +1 balance, −3 failure words. Store transactions with score ≥ 5; anything lower goes to a small "Unparsed / Review" list instead of being counted.

### 5.3 Deduplication (one payment often produces 2 SMS: bank + UPI app)
- **Layer 0:** SHA-256(sender + normalized body) → exact redelivery, drop.
- **Layer 1 (strong):** if UPI ref present: `REF:<ref>|<direction>|<amountPaise>|SUCCESS` → merge bank + app messages into one row, union fields (bank authoritative for account/balance/ref, app authoritative for friendly name), `sourceCount++`. Never merge DEBIT with CREDIT/refund that share a ref.
- **Layer 2 (fallback, ref missing):** `day + amountPaise + direction + normalizedCounterparty + accountLast4` within ±10 minutes, greedy match against unmatched rows only, cap cluster at 2–3 so two genuine ₹15 payments are not collapsed.
- **Layer 3:** near-duplicate flag (not auto-merge) for manual review.

### 5.4 Test corpus
Create `test/fixtures/sms_samples.dart` with ~20 representative (synthetic) examples modeled on common Indian UPI/bank templates: SBI/HDFC/ICICI/Axis/Kotak/UCO debits, Google Pay minimal `₹15` debit, PhonePe debit, Paytm refund, BHIM debit, AutoPay debit, failed transaction, reversal, OTP, promotional offer. Unit-test amount, direction, counterparty, date, account last4, dedup, and status gate with `flutter test`.

---

## 6. Minimal offline data model

```json
// transactions.json (only parsed fields; no raw SMS)
{
  "id": "uuid",
  "dedupKey": "REF:418926741032|DEBIT|1500|SUCCESS",
  "ts": 1768195320000,
  "tsPrecision": "minute",
  "amountPaise": 1500,
  "direction": "DEBIT",           // or CREDIT
  "status": "SUCCESS",
  "txnType": "UPI",               // UPI | AUTOPAY | REFUND | CASHBACK | INTERNAL | UNKNOWN
  "counterparty": "Rahul Sharma",
  "counterpartyRaw": "rahul@okhdfcbank",
  "accountLast4": "1234",
  "bankCode": "HDFC",
  "senderId": "HDFCBK",
  "upiRef": "418926741032",
  "categoryId": null,             // null until user confirms
  "suggestedCategoryId": "food",
  "categorySource": "suggestion", // user | suggestion | rule
  "parseConf": 8,
  "isRecurring": false,
  "sourceCount": 2,
  "createdAt": 1768195325000
}
```

Other files:
- `categories.json`: `[{ "id", "name", "color", "createdAt", "archived" }]` — seeded empty; user creates their own. Optional starter suggestions offered as one-tap chips (Food & Drinks, Groceries, Transport, Bills & Utilities, Recharge, Shopping, Entertainment, Health, P2P, Income/Refunds, Other).
- `merchant_memory.json`: `{ "canonicalMerchant": { "categoryId", "hitCount", "lastSeenTs", "userConfirmed": true } }`
- `settings.json`: `{ "lastSyncTs", "schemaVersion": 1, "parserVersion": 1 }`

Privacy guarantees: no `INTERNET` permission, no raw SMS body persisted after parsing, no device identifiers, no third-party SDKs, app-private storage only. Optional user-initiated **Export JSON/CSV** via Android share sheet (no network).

---

## 7. Category suggestion engine (the ₹15 example)

All local, deterministic, no ML/network:

| Tier | Signal | Confidence |
|---|---|---|
| A | Exact user-confirmed merchant alias in `merchant_memory` | 0.95 |
| B | Canonical merchant fuzzy match (Jaro-Winkler ≥ 0.90) with consistent history | 0.80–0.95 |
| C | Same canonical merchant + same amount (±₹1) | 0.70–0.85 |
| D | **Amount-only recurrence**: same amount (±₹1), same direction, regular interval — e.g. ₹15 paid again | 0.55–0.70 |
| E | Offline keyword bootstrap (jio → Recharge, swiggy → Food, metro → Transport) | 0.50 |

- **Last-used category logic:** for a canonical merchant, weight last 12 transactions by `exp(-ageDays / 90)`, pick highest-weight category; require consistency ≥ 0.70 or downgrade confidence.
- **Surface as a suggestion, never silently assign**: Pending item displays e.g. *"₹15 → Rahul Sharma · Suggested: Tea & Snacks (last paid ₹15 on 18 Dec)"* with **[Use Tea & Snacks]** and **[Pick category]**.
- On confirm/override: write `userConfirmed = true` into `merchant_memory` (exact alias + canonical merchant), so the next identical payment gets Tier A. Overrides always win over auto rules.
- **Recurring badge:** group by `(canonicalMerchant, direction, roundedAmount)`; ≥ 3 occurrences with interval coefficient of variation < 0.25 → `isRecurring = true`.

---

## 8. Screens & UX (3 tabs, deliberately simple)

1. **Onboarding / Permission (first launch only)**
   - One short explanation: "Reads only UPI/bank payment SMS. Everything stays on your phone. No internet access."
   - Button → runtime request `READ_SMS` + `RECEIVE_SMS` together. If denied, show clear instructions to enable in Android Settings → Apps → Permissions → SMS.
   - Optional toggle: "Include incoming money / refunds" (on by default, per decision).
2. **Tab 1 — Needs category (default)**
   - Count badge of pending items; each card shows: amount (₹ with debit `−` / credit `+`), counterparty, date/time, account last-4, bank, and the **suggestion banner** if any.
   - Two actions: `[Use <Suggested Category>]` (one tap) and `[Choose category…]` (bottom sheet listing user's categories + "+ New category").
   - Small "Unparsed" expandable section for low-confidence messages.
3. **Tab 2 — History**
   - Categorized list grouped by month, totals for **Spent** and **Received** shown separately, filter by category / direction, recurring badge on repeat payments.
   - Tap any item → change category (updates memory).
4. **Tab 3 — Categories**
   - Create / rename / archive categories with a color dot; shows total spent per category for the current month.
   - Bottom of screen: "Offline & private" status + Export data button + "Rescan SMS" button (manual backfill trigger).

---

## 9. Implementation phases

| Phase | Deliverable | Notes |
|---|---|---|
| **0. Build readiness** | Writable Android SDK, `flutter doctor` green for Android | Copy Unity SDK essentials to `D:\AndroidSDK` (~600 MB), set `JAVA_HOME` to Unity OpenJDK |
| **1. Scaffold** | `flutter create --platforms=android --org com.manasdey .`, zero pub dependencies | `pubspec.yaml` uses only `flutter` SDK dep + `flutter_test` dev dep; disable diagnostics/analytics |
| **2. Native SMS bridge (Java)** | `SmsReceiver.java`, `SmsBridge.java` (MethodChannel `upi_expense/sms`), AndroidManifest permissions + receiver | `READ_SMS`, `RECEIVE_SMS`; strip `INTERNET` in release manifest; `minSdk 26`, `targetSdk 35` |
| **3. Parser + dedup + tests** | `lib/sms_parser.dart`, `lib/dedup.dart`, `test/*.dart` | Pure Dart; unit-tested against 20 synthetic UPI/bank messages |
| **4. Storage + suggestion engine** | `lib/store.dart`, `lib/suggestions.dart`, `lib/models.dart` | Atomic JSON writes (write temp + rename); threshold-based tiered scoring |
| **5. UI** | `lib/main.dart`, `lib/screens/*`, `lib/widgets/*` | Material 3, light/dark, 3 tabs, category sheet, no images/assets needed |
| **6. Test on phone** | `flutter build apk --debug` → `adb install -r` | Grant SMS permission, send/test real UPI messages, verify dedup and ₹15 suggestion flow |
| **7. Release APK** | Debug/release signing keystore (stored outside repo), `flutter build apk --release` | Sideload to own phone; keep keystore backup safe |

---

## 10. Risks & mitigations

| Risk | Mitigation |
|---|---|
| Unity SDK under `C:\Program Files` is read-only | Copy essential SDK folders to writable `D:\AndroidSDK` (Step 0) |
| Bank + UPI app send two SMS per payment | Multi-layer dedup (§5.3); merge into one transaction |
| Failed / pending / mandate-created SMS counted as spend | Status gate evaluated before direction/amount |
| Regional-language or unusual bank templates | Confidence score → "Unparsed / Review" instead of wrong amount |
| Android 15+ force-stop stops SMS broadcasts | Backfill `content://sms/inbox` on every launch + "Rescan SMS" button |
| Permission auto-reset after months of non-use | Check permission on launch/resume and re-request gracefully |
| Play Store SMS policy (if published later) | Personal sideload now; if publishing, declare "SMS-based money management", provide privacy policy + demo video, expect extended review; never transmit SMS off-device |
| Data loss on uninstall | User-initiated Export JSON/CSV; app-private storage is cleared on uninstall |

---

## 11. Out of scope (v1)

Budgets, charts, multi-device sync, cloud backup, notifications/reminders, OCR of payment screenshots, auto-categorization without confirmation, default SMS app replacement. All can be added later if the simple v1 works well.
