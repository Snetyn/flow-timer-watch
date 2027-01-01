# Flow Watch 0.1.0 — dedicated Wear OS viewer

A separate native shell for Zoli's existing Flow Checklist. It does not replace the phone companion, change the backend, or import browser storage. The existing public Flow website remains the source of UI and features. Package: `io.github.snetyn.flowwatch`. Minimum Android API 28, watch-only feature, no third-party dependencies.

## First use

1. From the phone's Flow pairing screen, copy the existing Watch pairing link or the existing 36-character key. Treat the key as a password; don't send it in chat or publish it.
2. Install the signed APK on the watch using ADB over your normal paired debugging connection: `adb install -r Flow-Watch-0.1.0.apk`. Launch **Flow Watch** in the watch launcher or run `adb shell am start -n io.github.snetyn.flowwatch/.MainActivity`.
3. Tap **Pair Flow**, enter the key/link and tap **Connect**. The webpage stores its key and settings in the app's private WebView storage; this is separate from Samsung Internet, so pairing is needed once. It loads the live `checklist.html?watch=1&latest=1` path. No new backend account or data migration.
4. In Flow's list, put a finger on a reorder grip and drag diagonally/vertically. The app forwards original touch events without Samsung Internet's special diagonal-pan UI. Check that the task reorders and the root doesn't move. Check phone sync, check/uncheck, settings, and timer dial. Tap a grip for the Up/Down fallback if necessary.
5. The native Back action closes Flow's active overlay first; if no overlay is open, it opens a small native shell menu with Reload latest, Pair/change key, Return to Flow, Close.

Cold starts and explicit reloads check the latest build. The app does not force-refresh an active page on simple resume. A successful pinned checklist URL is remembered (without query secrets) for one cache fallback on a failed navigation. Offline availability depends on the device's WebView cache/service worker and Flow's existing offline behavior. If a valid provider is not present or cannot initialize, the app displays a native error instead of crashing. The firmware must support Android WebView. A precise test on Galaxy Watch4 is still required.

## Installation compatibility

Check `adb shell dumpsys webviewupdate` while connected to the watch. A current package is necessary for the embedded Android WebView. Do not sideload random WebView system providers or weaken security. If the watch has no valid provider, use the browser fallback, or a separately implemented native UI.

## Build

Open the folder in Android Studio (JDK 17, SDK 35), or Gradle 8.9: `gradle :app:assembleRelease`. The built release is unsigned; sign with your own development key using Android SDK apksigner. Preserve the private key for later native APK updates. Web UI updates don't need new APKs. Do not publish the keystore. The policy test is a plain Java test in tests/FlowPolicyTest.java.

## Privacy and security

Only HTTPS navigation within the existing Flow public origin and project path is allowed. JavaScript and DOM storage are enabled for Flow. Native JS bridges, file and content access, mixed content, external URL launches, cleartext networking and application backups are disabled. The pairing key is not embedded in the binary, not stored by the native menu, and is only passed as the local URL fragment; Flow handles its own synchronization. Internet and vibration permissions only. No background service, wake lock, location, microphone, contacts, or pass-through credential handling. Closing the shell does not change task completion or server data. Browser/phone apps are unaffected.
