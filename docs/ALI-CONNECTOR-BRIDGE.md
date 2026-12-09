# Ali Connector Android Bridge

Status: source integration prepared; runtime verification pending.
Date: 2026-12-09

## Architecture

- QX remains a standalone Flutter application.
- Ali Connector remains a separately installed Android application with package ID `io.ali.connector`.
- QX binds explicitly to `io.ali.connector/.AliConnectorEngineService`; it does not copy connector source, credentials, or data into QX.
- Android IPC uses Messenger protocol version 1.
- The QX Flutter layer accesses the native bridge through:
  - MethodChannel: `qx/ali_connector`
  - EventChannel: `qx/ali_connector/events`

## Implemented source files

- `android-host/qx-bridge/MainActivity.kt`: QX Android Messenger client, connection lifecycle, tool execution, approval decisions, and event forwarding.
- `lib/services/ali_connector_bridge.dart`: Dart API for connect/disconnect/status/events/tool execution/approval.
- `lib/screens/ali_connector_page.dart`: QX screen for connection state, service catalogue, tool execution, and approval decisions.
- `lib/screens/settings_page.dart`: entry point to the integration screen.
- `.github/workflows/build-android.yml`: copies the native host bridge into the generated Android platform and declares package visibility for `io.ali.connector`.

## Security boundaries

- The connector service remains responsible for authenticating the calling Android UID, QX package name, and the pinned signing certificate.
- QX does not receive connector credential-store access or storage-management actions through this client.
- Tool execution uses the fixed principal `user:default`; connector-side permission checks remain authoritative.
- Approval decisions are sent with the original pending approval request ID.
- IPC payload size remains bounded by the connector service.

## Not yet verified

- No APK was built, run, or installed.
- No Android/Kotlin compile or physical-device Messenger test was performed.
- The Dart bridge and integration screen are connected in source; the screen is accessible from Settings. They have not yet been compiled or exercised on Android.
- The installed QX build must have the signing certificate pinned by Ali Connector; otherwise the service correctly rejects the caller.
- The Android workflow was edited but was not dispatched, to avoid an APK build.

## Source corrections — 2026-12-09

- The QX Messenger client now reports an authenticated connection only after receiving the engine's `status` event. A successful Android bind alone is not treated as authentication.
- The QX screen now expands the engine's connector-grouped catalogue into individual operations, preserving each parent connector ID.
- Operations with declared input properties prompt for a JSON object; invalid JSON is rejected locally before any IPC request is sent.
- Source inspection confirmed the service component, protocol version, message IDs, event names, and request field names agree between the two applications.
- These are source-level corrections only. No Flutter analysis, Kotlin compilation, Android runtime test, APK build, launch, or installation has been performed.

## Signing gate

- The engine validates both the QX package name and its signing-certificate SHA-256 digest.
- The persistent QX release keystore was created locally and the four required repository secrets were added by the repository owner: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD`. Secret values are not readable through this repository inspection and were not copied into source.
- The Ali Connector service on `main` pins certificate SHA-256 `af50011946512e505f48ccffdc285cf9bab1b970ea44b6620b89cbbffb620502`. This matches the fingerprint reported when the QX keystore was created.
- The QX Android workflow now decodes the configured keystore, validates its alias/password, and compares its certificate fingerprint with the exact connector pin. A mismatch stops the workflow before dependency resolution, tests, or APK build.
- The keystore must remain private and must never be committed to the repository. The same key must be reused for future QX updates.
- No workflow has been dispatched. No APK has been built, run, or installed. Runtime signing and Messenger authentication remain unverified.

## Next steps

1. Complete source-only/static validation of the signing workflow and Android bridge without dispatching the APK workflow.
2. After validation, request explicit approval before dispatching any workflow that resolves packages, runs tests, or builds an APK.
3. Install and test both applications on Android only after the APK is produced with the verified persistent signing identity.
