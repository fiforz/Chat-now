# Chat-now 项目交接与继续开发说明

生成时间：2026-06-18  
当前主要目标：维护并继续开发 Chat-now / FIF IM 即时通讯项目，重点是 Windows Flutter 客户端、Windows 安装包、官网发布与自动更新。

> 给下一个 AI agent 的第一句话：先读本文，再读 `D:\Documents\Chat-now\client_flutter\README.md`、`D:\Documents\Chat-now\client_flutter\installer\安装包说明.txt`、`D:\Documents\Chat-now\web\downloads\latest.json`。不要直接改服务器后端、Nginx、数据库或重启线上服务，除非用户明确要求。

## 1. 项目当前状态

项目本地目录：

```text
D:\Documents\Chat-now
```

旧中文目录仍存在：

```text
D:\Documents\即时通讯软件
```

当前实际开发和打包使用的是英文目录 `D:\Documents\Chat-now`。这样做是为了避开 Flutter / MSBuild / Windows 构建链对中文路径的潜在兼容问题。不要再把新改动写回旧中文目录。

当前客户端版本：

```text
versionName: 0.2.3
buildNumber: 28
pubspec: 0.2.3+28
```

当前线上下载：

```text
https://fiforz.duckdns.org/downloads/Chat-now-Setup-0.2.3.exe
```

上一轮阻塞状态：

```text
0.2.1 发布时 SSH 曾短暂不可用，导致安装包未上传成功。
该问题已在 0.2.2 发布时修复。官网当前安装包为 Chat-now-Setup-0.2.3.exe。
```

当前线上版本 JSON：

```text
https://fiforz.duckdns.org/downloads/latest.json
```

当前线上 API：

```text
https://fiforz.duckdns.org/fif-im
```

当前线上 WebSocket：

```text
wss://fiforz.duckdns.org/fif-im/ws?token=<JWT>
```

## 2. 最重要的约束

1. 用户明确要求：本阶段主要处理 Windows 本机 Flutter 客户端、官网静态页面、安装包和更新发布。
2. 不要擅自修改服务器后端、Nginx、数据库或重启线上服务；但 0.2.0 已明确修改过后端上传接口和数据库迁移。
3. 如果必须上传官网文件，只改 `/opt/fif-im/web` 下的静态文件和下载文件。
4. 上传大文件时必须使用临时文件、校验 hash，再原子替换，避免用户下载到半截安装包。
5. 安装包是分发入口，官网不再提供 zip 压缩包下载。
6. Flutter Windows 应用不能只发单独 exe；安装包本质上是把完整 Release 目录解压到用户选择的位置。
7. 客户端登录态和缓存不在安装目录，也不在安装包里，而是在当前 Windows 用户目录：

```text
C:\Users\<用户名>\AppData\Roaming\Chat-now
```

## 3. 已实现功能总览

### 3.1 后端能力

后端已在线运行，当前不建议无授权修改。

已知能力：

1. 账号注册。
2. 登录并返回 JWT。
3. 获取当前用户 `/api/auth/me`。
4. 搜索用户。
5. 修改个人资料。
6. 好友列表。
7. 好友申请。
8. 接受好友申请。
9. 拒绝好友申请。
10. 会话列表。
11. 会话历史消息。
12. 发送一对一文本消息。
13. 上传头像，上传新头像会覆盖旧头像。
14. 上传聊天图片和文件。
15. 聊天附件下载。
16. 聊天附件服务器保留 7 天，过期后后台任务永久删除物理文件并标记记录。
17. WebSocket 私聊通道。
18. 注册账号必须绑定 QQ 号和手机号。
19. 一个 QQ 号、一个手机号只能注册一个账号。
20. 新注册账号默认头像使用 QQ 头像地址。
21. 登录页找回密码：校验用户名、昵称、绑定 QQ 号、绑定手机号后设置新密码。
22. 客户端内修改密码：同样校验用户名、昵称、绑定 QQ 号和绑定手机号。
23. 删除指定会话：服务端硬删除会话、消息和不再被引用的附件文件。
24. 删除好友：双向删除好友关系、清理双方好友申请记录，并硬删除两人直接会话。
25. 健康检查：

```text
https://fiforz.duckdns.org/fif-im/health
https://fiforz.duckdns.org/fif-im/health/db
https://fiforz.duckdns.org/fif-im/health/redis
```

FastAPI 后端入口：

```text
D:\Documents\Chat-now\backend\src\fif_im\main.py
```

后端路由文件：

```text
D:\Documents\Chat-now\backend\src\fif_im\routers\auth.py
D:\Documents\Chat-now\backend\src\fif_im\routers\users.py
D:\Documents\Chat-now\backend\src\fif_im\routers\friends.py
D:\Documents\Chat-now\backend\src\fif_im\routers\messages.py
D:\Documents\Chat-now\backend\src\fif_im\routers\uploads.py
D:\Documents\Chat-now\backend\src\fif_im\routers\ws.py
```

### 3.2 Flutter Windows 客户端能力

客户端主目录：

```text
D:\Documents\Chat-now\client_flutter
```

核心文件：

```text
D:\Documents\Chat-now\client_flutter\lib\main.dart
D:\Documents\Chat-now\client_flutter\lib\src\api_client.dart
D:\Documents\Chat-now\client_flutter\lib\src\attachment_cache.dart
D:\Documents\Chat-now\client_flutter\lib\src\app_environment.dart
D:\Documents\Chat-now\client_flutter\lib\src\session_store.dart
D:\Documents\Chat-now\client_flutter\lib\src\local_cache.dart
D:\Documents\Chat-now\client_flutter\lib\src\realtime_client.dart
D:\Documents\Chat-now\client_flutter\lib\src\update_service.dart
D:\Documents\Chat-now\client_flutter\lib\src\windows_file_picker.dart
```

客户端已实现：

1. 登录页面。
2. 注册页面。
3. 登录态本地保存。
4. 自动登录。
5. token 失效时清理本地登录态。
6. 中文界面基础化。
7. 好友列表。
8. 用户搜索。
9. 添加好友。
10. 好友申请列表。
11. 接受/拒绝好友申请。
12. 会话列表。
13. 单聊页面。
14. 发送消息。
15. 历史消息加载。
16. 本地消息缓存。
17. 本地好友缓存。
18. 本地会话缓存。
19. 本地已读标记。
20. Chats 页未读总数红点。
21. 单会话未读数量。
22. 网络失败时保留上一次列表，避免页面闪成空白。
23. REST 请求自动重试。
24. WebSocket 自动重连。
25. WebSocket 握手失败不再直接阻断主要流程。
26. 发送失败消息进入“待发送”队列，后台定时重试。
27. `client_message_id` 用于补发和去重。
28. 键盘回车快捷操作：
    - 回车登录。
    - 回车注册。
    - 回车搜索好友。
    - 回车发送消息。
29. Windows 托盘常驻：
    - 点右上角 `×` 隐藏到托盘，不直接退出。
    - 托盘左键/双击恢复窗口。
    - 托盘右键菜单包含显示和退出。
30. 启动时自动检查官网最新版本。
31. 新版本差距大于 5 个 build 时强制更新。
32. 新版本差距不超过 5 个 build 时提示可选更新。
33. `Profile/个人` 页面新增“关于”信息。
34. “关于”显示软件名、当前版本号、构建号和 GitHub 仓库链接。
35. “关于”中点击“当前版本”触发检查更新。
36. 个人页上传头像。
37. 新头像上传后服务器覆盖旧头像文件。
38. 聊天页发送图片。
39. 聊天页发送文件。
40. 聊天图片显示本地预览。
41. 聊天文件显示文件卡片并可点击打开。
42. 聊天附件自动缓存到安装目录下 `Chat-now-cache\attachments`。
43. 收到别人发来的附件消息后自动下载缓存。
44. 注册必须填写 QQ 号和手机号，默认头像使用 QQ 头像。
45. 登录页提供找回密码。
46. 个人页提供修改密码。
47. 聊天页右上角可删除与指定人的云端聊天记录。
48. 好友列表可删除好友，并同步清理双方好友关系和两人云端聊天记录。
49. 发送消息入队后输入框立即恢复焦点，可继续输入下一条。
50. 剪贴板粘贴支持图片、FileDropList 文件和文本路径文件。

### 3.3 客户端服务器配置

配置文件：

```text
D:\Documents\Chat-now\client_flutter\lib\src\app_environment.dart
```

当前配置：

```text
prodApiBaseUrl = https://fiforz.duckdns.org/fif-im
prodWsBaseUrl  = wss://fiforz.duckdns.org/fif-im/ws
devApiBaseUrl  = prodApiBaseUrl
devWsBaseUrl   = prodWsBaseUrl
```

不要把客户端改回：

```text
localhost
127.0.0.1
http://
ws://
服务器 IP 地址
```

### 3.4 登录态和本地缓存

登录态文件：

```text
%APPDATA%\Chat-now\session.json
```

缓存文件：

```text
%APPDATA%\Chat-now\cache_user_<userId>.json
```

重要结论：

1. 登录态没有被打入安装包。
2. 同一台电脑换安装目录后仍会自动登录，是因为 `%APPDATA%\Chat-now\session.json` 还在。
3. 新电脑首次安装不会自动登录，除非用户自己复制了该 AppData 目录。
4. 卸载器提供“只删除软件”和“彻底清除”两个选项；只有彻底清除会删除 `%APPDATA%\Chat-now`。

### 3.5 Windows 安装包能力

安装器源码：

```text
D:\Documents\Chat-now\client_flutter\installer\ChatNowInstaller.cs
```

安装包说明：

```text
D:\Documents\Chat-now\client_flutter\installer\安装包说明.txt
```

当前安装包：

```text
D:\Documents\Chat-now\client_flutter\installer\dist\Chat-now-Setup-0.2.3.exe
```

Release 目录：

```text
D:\Documents\Chat-now\client_flutter\build\windows\x64\runner\Release
```

安装包行为：

1. 双击运行。
2. 中文安装向导。
3. 可选择安装目录。
4. 检测到旧版本时默认使用旧安装目录。
5. 更新安装时覆盖旧版本。
6. 安装完整 Release 文件：
   - `Chat-now.exe`
   - `Chat-now-Uninstall.exe`
   - `flutter_windows.dll`
   - `data`
   - `native_assets.json`
   - `Chat-now.ico`
   - `使用说明.txt`
7. 创建桌面快捷方式。
8. 创建开始菜单快捷方式。
9. 创建开始菜单卸载快捷方式。
10. 写入 Windows“应用和功能”卸载入口。
11. 写入当前用户注册表：

```text
HKCU\Software\Chat-now
HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\Chat-now
```

卸载器行为：

1. 第一步自动结束所有正在运行的 `Chat-now.exe` 后台进程。
2. 用户可选择：
   - 只删除软件，保留用户信息、登录状态、聊天缓存。
   - 彻底清除软件、本机用户信息、登录状态、聊天缓存、快捷方式、安装记录。
3. 卸载器通过临时 helper 进程删除安装目录，避免正在运行的卸载器本身锁住文件。
4. “只删除软件”会保留安装目录下的 `Chat-now-cache` 附件缓存；“彻底清除”才会删除该缓存目录。

### 3.6 官网能力

官网目录：

```text
D:\Documents\Chat-now\web
```

线上根目录：

```text
/opt/fif-im/web
```

官网当前功能：

1. 中文首页。
2. Windows 安装包下载入口。
3. `latest.json` 版本信息。
4. 官网注册表单。
5. 官网登录表单。
6. GitHub 仓库入口。
7. 健康检查和接口文档入口。
8. 不再提供 zip 压缩包入口。

关键文件：

```text
D:\Documents\Chat-now\web\index.html
D:\Documents\Chat-now\web\assets\styles.css
D:\Documents\Chat-now\web\assets\hero-chat.png
D:\Documents\Chat-now\web\downloads\latest.json
D:\Documents\Chat-now\web\downloads\Chat-now-Setup-0.2.3.exe
```

线上下载目录当前只应包含：

```text
/opt/fif-im/web/downloads/Chat-now-Setup-0.2.3.exe
/opt/fif-im/web/downloads/latest.json
```

## 4. 最近一次重要更新：0.2.0 Build 20

目的：

1. 支持用户上传自定义头像。
2. 用户上传新头像时，服务器删除并覆盖旧头像。
3. 支持聊天发送图片。
4. 支持聊天发送文件。
5. 聊天附件自动缓存到本地安装目录。
6. 服务器聊天附件 7 天后永久删除，过期后无法再次下载。
7. 官网和自动更新元数据发布 0.2.0 安装包。

关键实现：

1. 后端新增 `uploaded_files` 表和 `messages.attachment_id` 字段。
2. 后端新增迁移：

```text
D:\Documents\Chat-now\backend\migrations\002_uploads.sql
```

3. 后端新增上传路由：

```text
D:\Documents\Chat-now\backend\src\fif_im\routers\uploads.py
```

4. 后端新增定时清理任务：

```text
D:\Documents\Chat-now\backend\src\fif_im\upload_cleanup.py
```

5. 后端新增依赖：

```text
python-multipart==0.0.20
```

6. 客户端新增附件缓存：

```text
D:\Documents\Chat-now\client_flutter\lib\src\attachment_cache.dart
```

7. 客户端新增 Windows 文件选择桥接：

```text
D:\Documents\Chat-now\client_flutter\lib\src\windows_file_picker.dart
```

8. 为避免 Flutter Windows 插件 symlink 问题，没有使用 `file_picker` 插件；文件选择通过 PowerShell 调用 Windows OpenFileDialog。

9. 附件缓存目录位于安装目录：

```text
<安装目录>\Chat-now-cache\attachments
```

10. 聊天附件服务器过期时间：

```text
上传时间 + 7 天
```

11. 过期后下载接口返回 `410 Gone`。

12. 服务器后台任务默认每小时扫描一次过期聊天附件。

### 4.1 上一阶段更新：0.1.9 Build 14

目的：

1. 在软件界面显示“关于”信息。
2. 最重要的是显示版本号和构建号。
3. 在“关于”中提供“检查更新”按钮。
4. 修复旧版本启动时新版提示弹窗可能不显示的问题。
5. 让旧版本客户端更可靠地进入更新提示。

关键修复：

旧版可选更新弹窗没有稳定显示，原因是 `showDialog` 使用的 `context` 在 `MaterialApp` 外层，可能没有正确的 `Navigator`。现在已改为使用 `navigatorKey`。

另一个体验原因：软件常驻托盘后，用户点 `×` 只是隐藏窗口，不是真正退出进程。如果旧进程在官网更新前已经启动过，它不会自动重跑启动检查。新版增加了窗口回到前台时重新检查版本，并在“关于”中加入手动检查按钮。

构建号为什么从 9 提到 14：

旧版客户端已有“版本差距大于 5 个 build 时强制更新”的逻辑。把官网 build 提到 14，是为了让旧版绕过有 bug 的“可选弹窗路径”，直接进入强制更新页面。版本名仍是 `0.1.9`。

## 5. 还亟待实现或修复的功能

按优先级排序：

1. 真正的后台通知。
   当前有未读红点，但没有 Windows 原生通知，也没有托盘气泡提醒。

2. 多端在线状态。
   现在没有好友在线/离线状态、正在输入状态。

3. 更完整的聊天体验。
   目前已支持图片和文件，但仍缺少语音、表情、复制、撤回、删除、引用回复、附件上传进度和大文件断点续传。

4. 消息可靠性协议。
   当前靠 REST 发送 + client_message_id + 本地待发送队列补发，已经比早期稳定，但仍缺少服务端级别的 ACK、投递状态、已读回执。

5. 客户端数据存储升级。
   现在本地缓存是 JSON 文件，适合 MVP；后续应换成 SQLite 或 Isar/Hive，并做索引和迁移。

6. 更新机制更专业化。
   当前是打开官网下载链接，用户手动运行安装包；后续可做内置下载、安装包校验、自动启动安装器、静默更新策略。

7. 卸载器增强。
   当前卸载器已可用；后续可加“修复安装”“打开安装目录”“导出日志”等入口。

8. 日志系统。
   客户端现在没有结构化日志文件。建议新增 `%APPDATA%\Chat-now\logs\client.log`，记录 API、WebSocket、更新检查、安装/卸载错误。

9. 用户体验中文化彻底化。
   还有部分 tab 文本和内部状态是英文，如 `Chats`、`Friends`、`Search`、`Requests`、`Profile`，应统一中文。

10. 好友与消息边界测试。
    需要更多集成测试覆盖：
    - A/B 双账号互加好友。
    - 请求重复接受。
    - 双客户端实时消息。
    - WebSocket 断线恢复。
    - 离线后重新登录拉历史。

11. 安全加固。
    - JWT 存储现在是普通 JSON 文件。
    - 后续建议用 Windows Credential Manager 或加密存储。
    - 安装包未签名，Windows 可能提示未知发布者。

12. 上传安全与容量策略。
    目前头像最大 5 MB，聊天附件最大 50 MB。后续建议增加文件类型黑名单、病毒扫描、用户容量上限、上传进度、取消上传和附件管理页面。

13. 发布产物清理。
    本地 `installer\dist` 里历史安装包仍可能存在，例如 `0.1.7`、`0.1.8`、`0.1.9`。线上已清理旧包，但本地可按需要归档或删除。

## 6. 本地项目目录结构

顶层：

```text
D:\Documents\Chat-now
├─ backend
├─ client_flutter
├─ deploy
├─ docs
├─ web
├─ .gitignore
└─ README.md
```

Flutter 客户端关键结构：

```text
D:\Documents\Chat-now\client_flutter
├─ lib
│  ├─ main.dart
│  └─ src
│     ├─ api_client.dart
│     ├─ attachment_cache.dart
│     ├─ app_environment.dart
│     ├─ local_cache.dart
│     ├─ realtime_client.dart
│     ├─ session_store.dart
│     ├─ update_service.dart
│     └─ windows_file_picker.dart
├─ windows
│  └─ runner
│     ├─ resources\app_icon.ico
│     ├─ main.cpp
│     ├─ win32_window.cpp
│     └─ win32_window.h
├─ installer
│  ├─ ChatNowInstaller.cs
│  ├─ 安装包说明.txt
│  ├─ build\payload.zip
│  └─ dist\Chat-now-Setup-0.2.3.exe
├─ build\windows\x64\runner\Release
│  ├─ Chat-now.exe
│  ├─ Chat-now-Uninstall.exe
│  ├─ Chat-now.ico
│  ├─ flutter_windows.dll
│  ├─ native_assets.json
│  ├─ data
│  └─ 使用说明.txt
├─ test\widget_test.dart
├─ pubspec.yaml
├─ pubspec.lock
├─ README.md
└─ EXE使用说明.md
```

后端关键结构：

```text
D:\Documents\Chat-now\backend
├─ Dockerfile
├─ pyproject.toml
├─ requirements.txt
├─ requirements-dev.txt
├─ migrations\001_init.sql
├─ scripts\migrate.py
├─ src\fif_im
│  ├─ main.py
│  ├─ config.py
│  ├─ database.py
│  ├─ deps.py
│  ├─ models.py
│  ├─ schemas.py
│  ├─ security.py
│  ├─ services.py
│  ├─ realtime.py
│  └─ routers
│     ├─ auth.py
│     ├─ users.py
│     ├─ friends.py
│     ├─ messages.py
│     └─ ws.py
└─ tests\test_api_flow.py
```

部署文件：

```text
D:\Documents\Chat-now\deploy
├─ docker-compose.yml
├─ init.sh
├─ backup.sh
├─ healthcheck.sh
├─ nginx.example.conf
└─ .env.example
```

官网：

```text
D:\Documents\Chat-now\web
├─ index.html
├─ assets
│  ├─ styles.css
│  └─ hero-chat.png
└─ downloads
   ├─ Chat-now-Setup-0.2.3.exe
   └─ latest.json
```

文档：

```text
D:\Documents\Chat-now\docs
├─ api.md
├─ architecture.md
├─ database.md
├─ deployment.md
├─ roadmap.md
└─ PROJECT_HANDOFF_2026-06-18.md
```

## 7. 服务器信息

SSH：

```powershell
ssh -i D:\Documents\Azure\fif002.pem fif@13.70.4.164
```

域名：

```text
https://fiforz.duckdns.org/
```

线上接口：

```text
首页：https://fiforz.duckdns.org/
API 文档：https://fiforz.duckdns.org/fif-im/docs
健康检查：https://fiforz.duckdns.org/fif-im/health
WebSocket：wss://fiforz.duckdns.org/fif-im/ws?token=<JWT>
```

服务器用户：

```text
user: fif
host: 13.70.4.164
hostname: fif
```

线上项目根目录：

```text
/opt/fif-im
```

线上主要目录：

```text
/opt/fif-im/backend
/opt/fif-im/client_flutter
/opt/fif-im/deploy
/opt/fif-im/docs
/opt/fif-im/logs
/opt/fif-im/web
/opt/fif-im/backups
```

线上官网目录：

```text
/opt/fif-im/web
├─ index.html
├─ assets
│  ├─ styles.css
│  └─ hero-chat.png
└─ downloads
   ├─ Chat-now-Setup-0.2.3.exe
   └─ latest.json
```

当前线上下载文件：

```text
/opt/fif-im/web/downloads/Chat-now-Setup-0.2.3.exe
size: 13032960 bytes
sha256: 8e11a70968a4e83fb54f0a21f0e36cdd70ccc1df13c03b9e53d14aaf0592d9e7
```

Nginx 配置：

```text
/etc/nginx/sites-available/fif-im-domain.conf
/etc/nginx/sites-enabled/fif-im-domain.conf -> /etc/nginx/sites-available/fif-im-domain.conf
```

Nginx 关键配置：

```nginx
server_name fiforz.duckdns.org;
root /opt/fif-im/web;

location /fif-im/ {
    proxy_pass http://127.0.0.1:8000/;
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_read_timeout 3600s;
    proxy_send_timeout 3600s;
}

location / {
    try_files $uri $uri/ /index.html;
}
```

监听端口：

```text
80   public nginx
443  public nginx
8000 127.0.0.1 backend
5432 127.0.0.1 postgres
6379 127.0.0.1 redis
```

运行状态观察到：

```text
nginx.service active running
uvicorn fif_im.main:app --host 0.0.0.0 --port 8000
postgres local
redis local
```

Docker Compose 服务定义位于：

```text
/opt/fif-im/deploy/docker-compose.yml
D:\Documents\Chat-now\deploy\docker-compose.yml
```

服务包括：

```text
postgres: postgres:16-alpine
redis: redis:7-alpine
backend: FastAPI / uvicorn / fif_im.main:app
```

线上日志：

```text
/opt/fif-im/logs/deploy.log
/var/log/nginx/fif-im-domain.access.log
/var/log/nginx/fif-im-domain.error.log
```

最近服务器备份：

```text
/opt/fif-im/backups/web-setup-019-build14-20260618-061046
/opt/fif-im/backups/web-setup-020-cache-preserve-20260618-073139
/opt/fif-im/backups/web-setup-020-20260618-071557
/opt/fif-im/backups/backend-before-uploads-20260618-071231
/opt/fif-im/backups/20260618-071230
/opt/fif-im/backups/docs-handoff-20260618-073752
/opt/fif-im/backups/web-setup-019-20260618-055622
/opt/fif-im/backups/web-setup-018-20260618-053906
/opt/fif-im/backups/web-no-zip-20260618-052546
/opt/fif-im/backups/web-installer-20260618-052022
/opt/fif-im/backups/web-20260618-130228
```

注意：`/opt/fif-im/backups/20260617-*` 中有 PostgreSQL 和 uploads 备份。

## 8. 构建、测试、打包命令

Flutter 本机路径：

```text
D:\SoftWare\flutter\flutter\bin\flutter.bat
```

进入客户端：

```powershell
cd D:\Documents\Chat-now\client_flutter
```

拉依赖：

```powershell
& "D:\SoftWare\flutter\flutter\bin\flutter.bat" pub get
```

格式化：

```powershell
& "D:\SoftWare\flutter\flutter\bin\dart.bat" format lib test
```

分析：

```powershell
& "D:\SoftWare\flutter\flutter\bin\flutter.bat" analyze
```

测试：

```powershell
& "D:\SoftWare\flutter\flutter\bin\flutter.bat" test
```

构建 Windows Release：

```powershell
& "D:\SoftWare\flutter\flutter\bin\flutter.bat" build windows --release
```

Release 输出：

```text
D:\Documents\Chat-now\client_flutter\build\windows\x64\runner\Release
```

当前安装器编译器：

```text
C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe
```

说明：

1. 本机没有 .NET SDK，只有 .NET Runtime。
2. 没有 Inno Setup / NSIS。
3. 所以安装器使用 .NET Framework C# 编译器 `csc.exe` 生成。
4. 安装器源码把 Release payload zip 嵌入 exe 资源。

编译卸载器：

```powershell
$project='D:\Documents\Chat-now\client_flutter'
$release=Join-Path $project 'build\windows\x64\runner\Release'
$installer=Join-Path $project 'installer'
$src=Join-Path $installer 'ChatNowInstaller.cs'
$csc='C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$icon=Join-Path $release 'Chat-now.ico'
$uninstaller=Join-Path $release 'Chat-now-Uninstall.exe'
& $csc /nologo /target:winexe /platform:x64 /codepage:65001 /define:UNINSTALL_ONLY /optimize+ /out:$uninstaller /win32icon:$icon /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll $src
```

生成安装包：

```powershell
$build=Join-Path $installer 'build'
$dist=Join-Path $installer 'dist'
$payload=Join-Path $build 'payload.zip'
$out=Join-Path $dist 'Chat-now-Setup-0.2.2.exe'
New-Item -ItemType Directory -Force -Path $build,$dist | Out-Null
Remove-Item -LiteralPath $payload,$out -Force -ErrorAction SilentlyContinue
Compress-Archive -Path (Join-Path $release '*') -DestinationPath $payload -CompressionLevel Optimal
& $csc /nologo /target:winexe /platform:x64 /codepage:65001 /optimize+ /out:$out /win32icon:$icon /resource:$payload,ChatNowPayload /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll $src
```

0.2.0 后端上传功能部署摘要：

```text
本次已部署，不需要重复执行。
涉及数据库迁移：002_uploads.sql
涉及 Docker 服务：backend
部署前备份：
/opt/fif-im/backups/20260618-071230
/opt/fif-im/backups/backend-before-uploads-20260618-071231
```

已新增线上上传接口：

```text
POST /fif-im/api/uploads/avatar
POST /fif-im/api/uploads/messages
GET  /fif-im/api/uploads/files/{file_id}
```

## 9. 官网发布流程

本地更新文件：

```text
D:\Documents\Chat-now\web\index.html
D:\Documents\Chat-now\web\downloads\latest.json
D:\Documents\Chat-now\web\downloads\Chat-now-Setup-0.2.2.exe
```

上传前备份服务器：

```powershell
$key='D:\Documents\Azure\fif002.pem'
$server='fif@13.70.4.164'
ssh -i $key -o StrictHostKeyChecking=no $server 'set -e; ts=$(date +%Y%m%d-%H%M%S); backup=/opt/fif-im/backups/web-next-$ts; mkdir -p $backup/downloads; cp /opt/fif-im/web/index.html $backup/index.html 2>/dev/null || true; cp /opt/fif-im/web/downloads/latest.json $backup/downloads/latest.json 2>/dev/null || true; cp /opt/fif-im/web/downloads/Chat-now-Setup-0.2.2.exe $backup/downloads/Chat-now-Setup-0.2.2.exe 2>/dev/null || true; echo $backup'
```

上传小文件：

```powershell
scp -i $key -o StrictHostKeyChecking=no D:\Documents\Chat-now\web\index.html "${server}:/opt/fif-im/web/index.html"
scp -i $key -o StrictHostKeyChecking=no D:\Documents\Chat-now\web\downloads\latest.json "${server}:/opt/fif-im/web/downloads/latest.json"
```

上传安装包必须走临时文件：

```powershell
scp -C -i $key -o StrictHostKeyChecking=no D:\Documents\Chat-now\web\downloads\Chat-now-Setup-0.2.2.exe "${server}:/opt/fif-im/web/downloads/Chat-now-Setup-0.2.2.exe.tmp"
```

校验并替换：

```powershell
Get-FileHash -LiteralPath D:\Documents\Chat-now\web\downloads\Chat-now-Setup-0.2.2.exe -Algorithm SHA256
ssh -i $key -o StrictHostKeyChecking=no $server 'stat -c %s /opt/fif-im/web/downloads/Chat-now-Setup-0.2.2.exe.tmp; sha256sum /opt/fif-im/web/downloads/Chat-now-Setup-0.2.2.exe.tmp'
ssh -i $key -o StrictHostKeyChecking=no $server 'mv /opt/fif-im/web/downloads/Chat-now-Setup-0.2.2.exe.tmp /opt/fif-im/web/downloads/Chat-now-Setup-0.2.2.exe; rm -f /opt/fif-im/web/downloads/Chat-now-Setup-0.2.1.exe /opt/fif-im/web/downloads/Chat-now-Setup-0.2.0.exe /opt/fif-im/web/downloads/Chat-now-Setup-0.1.9.exe /opt/fif-im/web/downloads/Chat-now-Setup-0.1.8.exe /opt/fif-im/web/downloads/Chat-now-Setup-0.1.7.exe /opt/fif-im/web/downloads/Chat-now-windows-release.zip'
```

线上验证：

```powershell
Invoke-RestMethod -Uri https://fiforz.duckdns.org/downloads/latest.json
Invoke-WebRequest -Uri https://fiforz.duckdns.org/downloads/Chat-now-Setup-0.2.2.exe -Method Head -UseBasicParsing
Invoke-RestMethod -Uri https://fiforz.duckdns.org/fif-im/health
```

## 10. 最近操作日志

### 10.1 0.1.7

主要内容：

1. 修复 Flutter 客户端线上 API / WebSocket 地址。
2. 改中文界面。
3. 增加本地缓存。
4. 增加消息待发送补发。
5. 增加未读提醒。
6. 增加 Windows 托盘常驻。
7. 增加自动版本检查。
8. 替换软件图标。
9. 官网增加下载、注册、登录入口。
10. 打包 Windows Release zip。

### 10.2 0.1.8

主要内容：

1. 生成 Windows 安装包。
2. 安装器支持选择安装目录。
3. 安装器支持覆盖旧版本。
4. 安装器创建桌面快捷方式。
5. 安装器生成 `Chat-now-Uninstall.exe`。
6. Windows“应用和功能”中增加卸载入口。
7. 卸载时可选择保留用户信息或彻底清除。
8. 卸载第一步自动结束后台 `Chat-now.exe` 进程。
9. 官网下载入口从 zip 改成安装包。

### 10.3 0.1.9 Build 14

主要内容：

1. `Profile/个人` 页面增加“关于”信息。
2. “关于”显示版本号和构建号。
3. “关于”增加“检查更新”按钮。
4. 修复启动时新版提示弹窗可能不显示的问题。
5. 增加 AppLifecycle resumed 时重新检查版本。
6. Build 提高到 14，让旧版走强制更新页面。

本次验证通过：

```text
flutter pub get
dart format lib test
flutter analyze
flutter test
flutter build windows --release
安装器窗口烟测
卸载器窗口烟测
客户端窗口烟测
线上 latest.json 验证
线上安装包 HEAD 验证
```

线上健康检查结果：

```json
{
  "status": "ok",
  "service": "FIF IM"
}
```

线上安装包 HEAD：

```text
status: 200
content-length: 13220864
content-type: application/octet-stream
```

### 10.4 0.2.0 Build 20

主要内容：

1. 后端新增头像上传接口，用户上传新头像时删除并覆盖旧头像。
2. 后端新增聊天图片/文件上传、下载接口。
3. 后端新增 `uploaded_files` 表和 `messages.attachment_id` 字段。
4. 后端新增聊天附件 7 天过期机制，后台任务每小时清理过期物理文件。
5. 客户端个人页支持上传头像。
6. 客户端聊天页支持发送图片和文件。
7. 客户端自动把聊天附件缓存到安装目录下 `Chat-now-cache\attachments`。
8. 官网下载入口更新为 `Chat-now-Setup-0.2.0.exe`。
9. 官网 `latest.json` 更新为 `versionName=0.2.0`、`buildNumber=20`。

后端发布备份：

```text
/opt/fif-im/backups/20260618-071230
/opt/fif-im/backups/backend-before-uploads-20260618-071231
```

官网发布备份：

```text
/opt/fif-im/backups/web-setup-020-cache-preserve-20260618-073139
/opt/fif-im/backups/web-setup-020-20260618-071557
```

交接文档同步备份：

```text
/opt/fif-im/backups/docs-handoff-20260618-073752
```

本次验证通过：

```text
flutter pub get
dart format lib test
flutter analyze
flutter test
flutter build windows --release
安装器窗口烟测
卸载器窗口烟测
客户端窗口烟测
后端 Docker 重建和迁移
线上 health/db/redis 验证
上传接口 401 鉴权验证
聊天附件上传/下载烟测
线上首页验证
线上 latest.json 验证
线上安装包 HEAD 验证
```

上传/下载烟测记录：

```text
UploadId: 1
FileType: file
Size: 31 bytes
ExpiresAt: 2026-06-25T07:22:41.388862Z
Downloaded content: chat-now upload smoke test
```

线上健康检查结果：

```json
{
  "status": "ok",
  "service": "FIF IM"
}
```

线上安装包 HEAD：

```text
status: 200
content-length: 13289984
content-type: application/octet-stream
sha256: 258382673568dce707e49809e73b5f4e8ae8036154e9489c8df5b616c473254c
```

### 10.5 0.2.1 Build 21

主要内容：

1. 修复聊天窗口打开后停在第一条历史消息的问题，进入聊天页后自动定位最新消息。
2. 图片消息支持左键查看，右键菜单支持查看、另存为、复制图片。
3. 附件下载改为流式下载，显示下载进度，避免 15 秒总超时导致大附件失败。
4. 新增好友备注功能，备注写入当前用户自己的 `friendships.remark`，只自己可见。
5. 顶部菜单中文化。
6. 个人页去掉“上传新头像”和“保存”按钮，改为点击头像弹出查看/另存为/更换；昵称回车或失焦自动保存。
7. 官网新增“更新日志”模块，新日志在上。
8. 使用 `D:\SoftWare\Chat-now\Chat-now.png` 重新生成无黑边 ICO 图标。

后端发布：

```text
已部署。
已应用迁移：003_friend_remarks.sql
备份：/opt/fif-im/backups/backend-remarks-20260618-102516
```

验证结果：

```text
dart format lib test
flutter analyze
flutter test
flutter build windows --release
python -m compileall backend/src/fif_im
线上 health/db 正常
好友备注接口独立烟测通过
```

当时阻塞：

```text
官网 index.html / styles.css / latest.json 已上传为 0.2.1。
安装包 Chat-now-Setup-0.2.1.exe 因 SSH 22 端口握手超时未上传成功。
当前线上 0.2.1 下载 URL 可能返回 HTML fallback。
恢复 SSH 后运行：
D:\Documents\Chat-now\deploy\publish-0.2.1.ps1
该阻塞已由 0.2.2 发布解决。
```

### 10.6 0.2.2 Build 22

主要内容：

1. 消息气泡显示发送时间。
2. 自己发送的消息显示已发送、已送达、已读状态。
3. 两分钟内发送的文字、图片、文件可在右键菜单撤回。
4. 右键菜单新增转发，可转发文字、图片和文件给好友。
5. 转发好友选择页支持搜索备注、昵称、用户名。
6. 上传附件前按文件名检索服务器已有文件；命中后复用该附件并刷新 7 天过期时间。
7. 输入框支持 Ctrl+V 或右键粘贴剪贴板图片/文件，先进入待发送区域，按回车发送。
8. 发送过程中输入框保持焦点，并允许继续输入下一条。
9. “关于”中去掉检查更新按钮，点击当前版本检查更新；连接失败时自动重试且不弹失败提示。
10. “关于”中移除线上服务条目，改为 GitHub 仓库链接。
11. 安装器选择普通目录时自动安装到其下的 `Chat-now` 子文件夹。
12. 修复转发附件后的下载权限判断：同一个附件被多条消息引用时，下载接口会检查所有关联会话，只要当前用户属于其中任一会话即可下载。
13. 官网项目入口改为展示 GitHub 仓库、健康检查和接口文档。

后端发布：

```text
已部署。
备份：/opt/fif-im/backups/backend-022-20260618-120754
补丁备份：/opt/fif-im/backups/backend-022b-20260618-122312
```

官网发布：

```text
已发布 Chat-now-Setup-0.2.2.exe。
备份：/opt/fif-im/backups/web-setup-022-20260618-120841
size: 13048320
sha256: 15780eec88b05ff3987ea7bdee19b0f8f5b4fecc1dbef6063b16dc13e8bbae0b
```

验证结果：

```text
python -m compileall backend/src/fif_im
dart format lib test
flutter analyze
flutter test
flutter build windows --release
线上 health 正常
线上 latest.json 为 0.2.2 Build 22
线上安装包 HEAD 为 13048320 / application/octet-stream
线上安装包 sha256 与本地一致
附件上传后按文件名复用接口烟测通过：UploadId=12，ReuseId=12
附件转发下载权限补丁已部署，线上 health 正常
附件转发下载链路烟测通过：A 上传并发送附件给 B，B 转发同一附件给 C，C 下载成功且内容匹配。UploadId=13，MessageId=69/70
```

### 10.7 0.2.3 Build 28

主要内容：

1. 注册必须绑定 QQ 号和手机号。
2. QQ 号、手机号增加唯一约束，一个号码只能注册一个账号。
3. 新注册账号默认头像使用 QQ 头像地址。
4. 登录页新增找回密码，需验证用户名、昵称、绑定 QQ 号、绑定手机号。
5. 个人页新增修改密码，校验字段同找回密码。
6. 聊天页支持删除与指定人的聊天记录；服务端硬删除会话、消息和不再引用的附件文件。
7. 好友列表支持删除好友；服务端双向删除好友关系、好友申请记录和两人直接会话。
8. 发送消息入队后输入框立即恢复焦点，可继续输入下一条。
9. 剪贴板粘贴增强：支持图片、Windows FileDropList 文件和文本路径文件。
10. 官网和自动更新元数据发布 0.2.3 Build 28。
11. 新增 `deploy/.env.example`，便于换服务器部署。

后端发布：

```text
已部署。
迁移：004_account_bindings.sql
备份：/opt/fif-im/backups/backend-023-20260618-152946
```

官网发布：

```text
已发布 Chat-now-Setup-0.2.3.exe。
备份：/opt/fif-im/backups/web-023-20260618-153137
size: 13055488
sha256: 5857230278edeb0937b41a8f84d784093ef0aaee4441a6e0b02675ce1dc8c53b
```

删档操作：

```text
删档前已导出旧用户 id、username、nickname、created_at 到本地：
D:\Documents\Chat-now\exports\users_before_purge_20260618-232912.csv

随后执行：
python scripts/purge_user_data.py --yes

线上确认：
users/messages/uploaded_files/friendships/friend_requests/conversations 均为 0。
/app/uploads 下文件数为 0。
```

重要约束：

```text
2026-06-18 晚间用户已在 0.2.3 官网安装包注册新账号。
不要再导出用户表。
不要备份数据库卷。
不要备份 /app/uploads。
不要把用户刚注册的信息放进开源备份或迁移备份。
后续验证只做 health/latest/installer HEAD 等无用户数据检查，除非用户明确要求注册测试账号。
```

验证结果：

```text
python -m compileall backend/src/fif_im backend/scripts
dart format lib test
flutter analyze
flutter test
flutter build windows --release
线上 health 正常
新协议烟测曾在删档前通过：注册绑定、QQ 唯一、找回密码、加好友、发消息、删除聊天、删除好友。
```

## 11. 使用过的插件、skills 和工具

### 11.1 Skills

本次生成交接文档时使用：

```text
doc
```

用途：生成 AI 可读、可维护的 Markdown 项目交接文档。

没有使用以下 skills：

```text
imagegen
browser
computer-use
github
zotero
matlab
pdf
```

### 11.2 插件

当前会话可用插件：

```text
Browser
Computer Use
GitHub
Zotero
```

本次主要开发没有依赖这些插件；实际使用的是本地 PowerShell、SSH、Flutter CLI、Windows C# 编译器、Codex 文件编辑工具。

### 11.3 主要工具与命令

使用过：

```text
PowerShell
ssh
scp
flutter.bat
dart.bat
C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe
Compress-Archive
Get-FileHash
Invoke-WebRequest
Invoke-RestMethod
```

## 12. Git 状态与注意事项

当前 `D:\Documents\Chat-now` 不是完整 git 工作树。原项目可能在旧中文目录中有 `.git`，但复制到英文目录时没有保留完整 git 元数据。不要假设可以在 `D:\Documents\Chat-now` 里直接提交。

如果后续要纳入版本管理，建议：

1. 在 `D:\Documents\Chat-now` 初始化新的 git 仓库，或从旧仓库正确迁移 `.git`。
2. 先写 `.gitignore` 排除：
   - `client_flutter/build/`
   - `client_flutter/.dart_tool/`
   - `client_flutter/windows/flutter/ephemeral/`
   - `client_flutter/installer/build/payload.zip`
   - 大型安装包历史产物，除非明确要跟踪 release。
3. 不要提交任何 `.env`、私钥、数据库备份。

## 13. 如果下个 agent 要继续开发，建议按这个顺序

1. 读本文。
2. 核对当前线上版本：

```powershell
Invoke-RestMethod -Uri https://fiforz.duckdns.org/downloads/latest.json
```

3. 核对本地版本：

```powershell
Get-Content D:\Documents\Chat-now\client_flutter\pubspec.yaml
Get-Content D:\Documents\Chat-now\client_flutter\lib\src\update_service.dart
```

4. 运行基础验证：

```powershell
cd D:\Documents\Chat-now\client_flutter
& "D:\SoftWare\flutter\flutter\bin\flutter.bat" analyze
& "D:\SoftWare\flutter\flutter\bin\flutter.bat" test
```

5. 如果改了 Flutter 代码，重新 build Windows。
6. 如果改了安装器，重新编译卸载器和安装包。
7. 如果发布到官网，先备份，再用临时文件上传安装包，hash 一致后替换。
8. 最后验证：

```powershell
Invoke-WebRequest -Uri https://fiforz.duckdns.org/ -UseBasicParsing
Invoke-RestMethod -Uri https://fiforz.duckdns.org/downloads/latest.json
Invoke-WebRequest -Uri https://fiforz.duckdns.org/downloads/Chat-now-Setup-0.2.2.exe -Method Head -UseBasicParsing
Invoke-RestMethod -Uri https://fiforz.duckdns.org/fif-im/health
```

## 14. 常见故障排查

### 14.1 换安装目录后仍自动登录

原因：登录态在 `%APPDATA%\Chat-now\session.json`，不是安装目录。

模拟新电脑首次安装：

```powershell
Remove-Item "$env:APPDATA\Chat-now\session.json" -Force
```

彻底清除全部本地数据：

```powershell
Remove-Item "$env:APPDATA\Chat-now" -Recurse -Force
```

### 14.2 点击右上角 × 软件没退出

这是预期行为。Windows 客户端实现了托盘常驻，点 `×` 只是隐藏窗口。真正退出请用托盘右键菜单 Exit，或任务管理器结束进程。

### 14.3 旧版没有弹出新版本提示

已知旧版问题：

1. 可选更新弹窗使用的 context 不稳定。
2. 常驻托盘进程不重启就不会重新跑启动检查。

解决方式：

1. 新版已修复 `navigatorKey`。
2. 新版已增加“关于 -> 检查更新”。
3. 历史上 0.1.9 曾把 build 提高到 14，让旧版进入强制更新页；当前客户端目标版本是 0.2.3 Build 28。

### 14.4 WebSocket 握手失败

当前客户端会自动重连，并且不再让 WebSocket 失败阻断 REST 发送。发送消息优先走 REST，失败消息进入待发送队列重试。

如果仍频繁失败，先检查：

```text
https://fiforz.duckdns.org/fif-im/health
Nginx /fif-im/ Upgrade header
后端 uvicorn 是否运行在 127.0.0.1:8000
```

### 14.5 好友列表偶尔加载不出来

当前客户端会保留上次缓存并显示网络提示。根因可能是后端瞬时握手/连接抖动。应优先继续补客户端日志，再看服务端日志。

### 14.6 安装包上传后官网下载坏包

原因：大文件 `scp` 中断时，服务器可能留下半截文件。

必须使用：

1. 上传到 `.tmp`。
2. `stat` 校验大小。
3. `sha256sum` 校验 hash。
4. `mv tmp official` 原子替换。

## 15. 版本发布 checklist

每次发布新版本都要做：

1. 修改 `pubspec.yaml`：

```text
version: x.y.z+build
```

2. 修改 `lib/src/update_service.dart`：

```text
currentVersionName
currentBuildNumber
```

3. 修改 `installer/ChatNowInstaller.cs`：

```text
VersionName
BuildNumber
```

4. 修改官网：

```text
web/index.html
web/downloads/latest.json
```

5. 运行：

```powershell
dart format lib test
flutter analyze
flutter test
flutter build windows --release
```

6. 编译 `Chat-now-Uninstall.exe`。
7. 生成 `Chat-now-Setup-x.y.z.exe`。
8. 本机打开安装器和卸载器烟测。
9. 复制安装包到 `web/downloads`。
10. 上传官网静态文件。
11. 临时文件上传安装包，hash 校验后替换。
12. 验证官网、`latest.json`、安装包 HEAD、健康检查。

## 16. 当前最新文件路径速查

本地安装包：

```text
D:\Documents\Chat-now\client_flutter\installer\dist\Chat-now-Setup-0.2.3.exe
```

本地 Release：

```text
D:\Documents\Chat-now\client_flutter\build\windows\x64\runner\Release
```

本地官网安装包：

```text
D:\Documents\Chat-now\web\downloads\Chat-now-Setup-0.2.3.exe
```

线上安装包：

```text
https://fiforz.duckdns.org/downloads/Chat-now-Setup-0.2.3.exe
```

线上版本 JSON：

```text
https://fiforz.duckdns.org/downloads/latest.json
```

线上静态目录：

```text
/opt/fif-im/web
```

线上最近备份：

```text
/opt/fif-im/backups/web-setup-020-20260618-071557
/opt/fif-im/backups/web-setup-020-cache-preserve-20260618-073139
/opt/fif-im/backups/backend-before-uploads-20260618-071231
/opt/fif-im/backups/20260618-071230
/opt/fif-im/backups/docs-handoff-20260618-073752
```

## 17. 给未来维护者的判断建议

如果用户反馈“功能没反应”，不要先猜 UI 问题，按这个顺序追：

1. 客户端是否真的退出过，还是托盘旧进程。
2. 客户端版本号和 build 是否符合官网 `latest.json`。
3. `%APPDATA%\Chat-now` 中是否有旧 session/cache。
4. API 是否返回错误。
5. WebSocket 是否只是握手失败，但 REST 仍可用。
6. 后端健康检查是否正常。
7. Nginx 是否正确反代 `/fif-im/` 和 Upgrade。

如果用户要求“直接更新官网”，不要先重启服务。官网下载和版本信息都是静态文件，正常只需要覆盖：

```text
/opt/fif-im/web/index.html
/opt/fif-im/web/downloads/latest.json
/opt/fif-im/web/downloads/Chat-now-Setup-*.exe
```

如果用户要求“修服务器”，先要求明确目标，除非故障已经由健康检查或日志证实。服务器端是已部署运行状态，误改 Nginx、数据库或 docker compose 的风险高。
