# Build & Release Commands

Run all commands from the Vaulta project root (`/home/zaheer/Antigravity/Wallet/vaulta`).

> **Note:** `secret.json` holds sensitive `--dart-define` keys (such as Tigris S3 storage credentials) and should stay git-ignored. Always include `--dart-define-from-file=secret.json` for release and patch builds so cloud receipt uploads and configured keys work in production.

---

## 1. Standard Flutter Release APK

```bash
flutter build apk --release --dart-define-from-file=secret.json
```

Output path:
`build/app/outputs/flutter-apk/app-release.apk`

---

## 2. Shorebird Release APK (with `--no-tree-shake-icons`)

Use `--no-tree-shake-icons` so `MaterialIcons-Regular.otf` and `CupertinoIcons.ttf` stay unchanged across future OTA patches and avoid asset-change warnings.

```bash
shorebird release android --artifact apk --dart-define-from-file=secret.json -- --no-tree-shake-icons
```

### Shorebird Release App Bundle (AAB, for Play Store)

```bash
shorebird release android --artifact aab --dart-define-from-file=secret.json -- --no-tree-shake-icons
```

---

## 3. Shorebird OTA Patch (for an existing release)

Replace `1.0.7+8` with the exact `version` from `pubspec.yaml` that matches the installed release binary:

```bash
shorebird patch --platforms=android --release-version=1.0.7+8 --track=stable --dart-define-from-file=secret.json -- --no-tree-shake-icons
```

---

## 4. Pre-Release Verification & Device Install

### Static Analysis & Tests
```bash
flutter analyze && flutter test
```

### Install Release APK to Connected Android Device (`adb`)
```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

### Shorebird Diagnostics & Preview
```bash
shorebird doctor --fix
shorebird preview
```
