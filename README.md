# UPI Expense Tracker

An **offline, private Android app** that reads UPI/bank payment SMS (with your permission), extracts only the payment essentials, and asks you to assign categories. Repeat payments (like a regular ₹15 transfer) get a suggested category from last time, with one-tap accept or a pick-from-your-categories option.

- 100% offline — no `INTERNET` permission, no accounts, no analytics
- Stores minimal parsed fields only (amount, direction, date, counterparty, account last-4, UPI ref) — never raw SMS bodies
- Debits + credits tracked separately
- Built with Flutter 3.24.4 + a small Java Android SMS bridge, using the Android SDK/OpenJDK bundled with Unity's Android Build Support (no extra tools to install)
- Personal sideload APK

See **[PLAN.md](PLAN.md)** for the complete architecture, parsing rules, data model, UX, and build steps.

## Status

**Implemented and building.** `flutter analyze` clean, 13/13 unit tests pass, both debug and release APKs build successfully.

- Release APK: `build/app/outputs/flutter-apk/app-release.apk` (43.7 MB)
- Verified permissions: only `READ_SMS` and `RECEIVE_SMS` (plus AndroidX's internal `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`) — **no `INTERNET` permission**

## Build locally

The Android SDK and OpenJDK from Unity's Android Build Support are used (copied to writable `D:\AndroidSDK` because `C:\Program Files` is read-only):

```powershell
$env:JAVA_HOME = 'C:\Program Files\Unity\Hub\Editor\6000.4.0f1\Editor\Data\PlaybackEngines\AndroidPlayer\OpenJDK'
$env:ANDROID_HOME = 'D:\AndroidSDK'
$env:PATH = "$env:JAVA_HOME\bin;$env:PATH"

flutter test
flutter build apk --release
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

Then open the app and grant SMS access. No internet connection is needed to use it.
