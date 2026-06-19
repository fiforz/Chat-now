# Chat-now Flutter Client

This client targets Windows and Android from one Flutter codebase.

## Server

API Base URL:

```text
https://fiforz.duckdns.org/fif-im
```

WebSocket URL:

```text
wss://fiforz.duckdns.org/fif-im/ws?token=<JWT>
```

The Windows client uses the production server by default. Old locally saved server addresses are ignored and removed on startup.

## Run Windows Development Build

```bash
cd D:\Documents\Chat-now\client_flutter
flutter pub get
flutter run -d windows
```

If `flutter` is not on `PATH`, use the local Flutter executable directly:

```powershell
& "D:\SoftWare\flutter\flutter\bin\flutter.bat" run -d windows
```

## Build Windows Release

```bash
flutter build windows --release
```

Release output:

```text
D:\Documents\Chat-now\client_flutter\build\windows\x64\runner\Release
```

Do not send only `Chat-now.exe`. A Flutter Windows app also needs `flutter_windows.dll`, the `data` folder, and other runtime DLLs in the same Release directory. Use the generated installer for distribution:

```text
D:\Documents\Chat-now\client_flutter\installer\dist\Chat-now-Setup-0.2.3.exe
```

The installer extracts the complete Release payload, creates shortcuts, registers a Windows uninstall entry, and installs `Chat-now-Uninstall.exe`. The uninstaller can either remove only program files while preserving user data, or completely remove local user data, login state, and chat cache.

This project is now under `D:\Documents\Chat-now` to avoid Flutter/MSBuild path encoding issues with Chinese directory names.

Android is intentionally out of scope for this pass because the local Android SDK is not installed.
