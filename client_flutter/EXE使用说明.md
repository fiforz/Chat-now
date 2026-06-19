# Chat-now.exe 使用说明

## 如何启动

打开下面的目录，双击 `Chat-now.exe`：

```text
D:\Documents\Chat-now\client_flutter\build\windows\x64\runner\Release
```

## 如何发给别人使用

不要只发送单独的 `Chat-now.exe`。这个程序运行时还需要同目录下的：

```text
flutter_windows.dll
data
其他必要 dll
```

正确做法是发送官网安装包：

```text
D:\Documents\Chat-now\client_flutter\installer\dist\Chat-now-Setup-0.2.3.exe
```

安装包会把完整 Release 文件安装到用户选择的位置。

## 如何卸载

安装完成后，安装目录里会有：

```text
Chat-now-Uninstall.exe
```

Windows“应用和功能”里也会出现 `Chat-now` 卸载入口。

卸载时可以选择只删除软件并保留用户信息，也可以选择彻底清除用户信息、登录状态和聊天缓存。

## 当前线上服务

API 地址：

```text
https://fiforz.duckdns.org/fif-im
```

WebSocket 地址：

```text
wss://fiforz.duckdns.org/fif-im/ws?token=<JWT>
```

## 常见问题

如果打开后无法登录，先确认电脑能访问网络，并确认线上服务没有停机。

如果 Windows 弹出防火墙提示，允许 Chat-now 访问网络即可。

如果要重新登录其他账号，可以在应用内退出登录；本机登录状态保存在当前 Windows 用户的应用数据目录中。
