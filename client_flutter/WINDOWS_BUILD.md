# Chat-now Windows 客户端运行与打包

## 线上地址

API Base URL:

```text
https://fiforz.duckdns.org/fif-im
```

WebSocket:

```text
wss://fiforz.duckdns.org/fif-im/ws?token=<JWT>
```

## 开发运行

```powershell
cd "D:\Documents\Chat-now\client_flutter"
& "D:\SoftWare\flutter\flutter\bin\flutter.bat" pub get
& "D:\SoftWare\flutter\flutter\bin\flutter.bat" run -d windows
```

## Release 打包

```powershell
cd "D:\Documents\Chat-now\client_flutter"
& "D:\SoftWare\flutter\flutter\bin\flutter.bat" build windows --release
```

打包产物目录：

```text
D:\Documents\Chat-now\client_flutter\build\windows\x64\runner\Release
```

当前项目已放在全英文路径 `D:\Documents\Chat-now` 下，避免 Flutter/MSBuild 在中文路径下出现编码问题。

## 分发方式

不要只发送 `Chat-now.exe`。Flutter Windows 应用还需要同目录下的 `flutter_windows.dll`、`data` 文件夹和其他运行时文件。

正确做法：压缩整个 `Release` 文件夹为 zip 后再发给别人。
