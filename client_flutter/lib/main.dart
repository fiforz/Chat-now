import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/attachment_cache.dart';
import 'src/api_client.dart';
import 'src/app_environment.dart';
import 'src/local_cache.dart';
import 'src/realtime_client.dart';
import 'src/session_store.dart';
import 'src/update_service.dart';
import 'src/windows_file_picker.dart';
import 'src/windows_notifications.dart';

void main() {
  runApp(const FifImApp());
}

String friendlyOperationError(Object exc) {
  final text = exc.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
  if (text.contains('HandshakeException') ||
      text.contains('SocketException') ||
      text.contains('TimeoutException') ||
      text.contains('Connection closed') ||
      text.contains('Connection reset') ||
      text.contains('Failed host lookup')) {
    return '服务器连接超时，请稍后再试';
  }
  return switch (text) {
    'Username already exists' => '用户名已被注册',
    'QQ already exists' => '该 QQ 号已绑定其他账号',
    'Phone already exists' => '该手机号已绑定其他账号',
    'Invalid credentials' => '用户名或密码错误',
    'Account verification failed' => '账号验证失败，请核对用户名、昵称、QQ 号和手机号',
    'Friend not found' => '好友关系不存在或已删除',
    _ => text,
  };
}

Map<String, dynamic>? attachmentFrom(Map<String, dynamic>? message) {
  if (message == null || message['attachment'] == null) {
    return null;
  }
  return Map<String, dynamic>.from(message['attachment'] as Map);
}

String messagePreview(Map? message) {
  if (message == null) {
    return '暂无消息';
  }
  final attachment = attachmentFrom(Map<String, dynamic>.from(message));
  if (attachment != null) {
    final name = attachment['original_name'] as String? ?? '附件';
    return attachment['file_type'] == 'image' ? '[图片] $name' : '[文件] $name';
  }
  return message['content'] as String? ?? '';
}

String displayName(Map user) {
  final display = user['display_name'] as String?;
  if (display != null && display.trim().isNotEmpty) {
    return display;
  }
  final remark = user['remark'] as String?;
  if (remark != null && remark.trim().isNotEmpty) {
    return remark;
  }
  return user['nickname'] as String? ?? user['username'] as String? ?? '用户';
}

String formatBytes(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  final kb = bytes / 1024;
  if (kb < 1024) {
    return '${kb.toStringAsFixed(1)} KB';
  }
  final mb = kb / 1024;
  if (mb < 1024) {
    return '${mb.toStringAsFixed(1)} MB';
  }
  return '${(mb / 1024).toStringAsFixed(1)} GB';
}

DateTime? parseServerTime(Object? value) {
  if (value == null) {
    return null;
  }
  return DateTime.tryParse('$value')?.toLocal();
}

String formatMessageTime(Object? value) {
  final time = parseServerTime(value);
  if (time == null) {
    return '';
  }
  final now = DateTime.now();
  final hh = time.hour.toString().padLeft(2, '0');
  final mm = time.minute.toString().padLeft(2, '0');
  if (time.year == now.year && time.month == now.month && time.day == now.day) {
    return '$hh:$mm';
  }
  return '${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')} $hh:$mm';
}

String fileNameFromPath(String path) {
  return path.split(RegExp(r'[\\/]')).last;
}

int? intFromValue(Object? value) {
  if (value is int) {
    return value;
  }
  return int.tryParse('${value ?? ''}');
}

int? messageIdFrom(Map<dynamic, dynamic>? message) {
  return intFromValue(message?['id']);
}

String compactNotificationText(String value) {
  final compact = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (compact.length <= 120) {
    return compact;
  }
  return '${compact.substring(0, 117)}...';
}

Widget userAvatar(ApiClient api, Map user, {double radius = 20}) {
  final url = user['avatar_url'] as String?;
  final imageUrl =
      url == null || url.isEmpty ? null : api.absoluteUri(url).toString();
  return CircleAvatar(
    radius: radius,
    backgroundImage: imageUrl == null ? null : NetworkImage(imageUrl),
    child: imageUrl == null ? const Icon(Icons.person) : null,
  );
}

class AttachmentProgress {
  const AttachmentProgress(this.receivedBytes, this.totalBytes);

  final int receivedBytes;
  final int? totalBytes;

  double? get value {
    final total = totalBytes;
    if (total == null || total <= 0) {
      return null;
    }
    return (receivedBytes / total).clamp(0, 1).toDouble();
  }

  String get label {
    final total = totalBytes;
    if (total == null || total <= 0) {
      return '已下载 ${formatBytes(receivedBytes)}';
    }
    return '${formatBytes(receivedBytes)} / ${formatBytes(total)}';
  }
}

class FifImApp extends StatefulWidget {
  const FifImApp({super.key});

  @override
  State<FifImApp> createState() => _FifImAppState();
}

class _FifImAppState extends State<FifImApp> with WidgetsBindingObserver {
  final api = ApiClient();
  final navigatorKey = GlobalKey<NavigatorState>();
  bool loading = true;
  bool optionalUpdateShown = false;
  Map<String, dynamic>? me;
  AppVersion? latestVersion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshLatestVersion());
    }
  }

  Future<void> _restore() async {
    final session = await SessionStore.load();
    api.baseUrl = AppEnvironment.apiBaseUrl;
    api.token = session.token;
    if (api.token != null) {
      try {
        me = await api.me();
        api.currentUserId = me!['id'] as int;
      } catch (_) {
        await SessionStore.clearToken();
        api.token = null;
      }
    }
    await _refreshLatestVersion(updateState: false);
    setState(() => loading = false);
  }

  Future<void> _refreshLatestVersion({bool updateState = true}) async {
    AppVersion? version;
    try {
      version = await UpdateService.fetchLatest();
    } catch (_) {
      version = null;
    }
    if (!mounted) {
      return;
    }
    if (updateState) {
      setState(() => latestVersion = version);
    } else {
      latestVersion = version;
    }
  }

  Future<void> _signedIn(String token, Map<String, dynamic> user) async {
    api.token = token;
    api.currentUserId = user['id'] as int;
    await SessionStore.save(token: token);
    setState(() => me = user);
  }

  Future<void> _logout() async {
    await SessionStore.clearToken();
    api.token = null;
    api.currentUserId = null;
    setState(() => me = null);
  }

  @override
  Widget build(BuildContext context) {
    final update = latestVersion;
    final forceUpdate = update != null &&
        UpdateService.hasUpdate(update) &&
        UpdateService.mustUpdate(update);
    final optionalUpdate = update != null &&
        UpdateService.hasUpdate(update) &&
        !UpdateService.mustUpdate(update);

    if (!loading && optionalUpdate && !optionalUpdateShown) {
      optionalUpdateShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _showOptionalUpdate(update);
        }
      });
    }

    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Chat-now',
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: loading
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : forceUpdate
              ? UpdateRequiredPage(version: update)
              : me == null
                  ? LoginPage(api: api, onSignedIn: _signedIn)
                  : HomePage(
                      api: api,
                      me: me!,
                      onLogout: _logout,
                      onProfileChanged: (user) => setState(() => me = user)),
    );
  }

  Future<void> _showOptionalUpdate(AppVersion version) async {
    final dialogContext = navigatorKey.currentContext;
    if (dialogContext == null) {
      return;
    }
    await showDialog<void>(
      context: dialogContext,
      builder: (context) => AlertDialog(
        title: Text('发现新版本 ${version.versionName}'),
        content: Text(
          version.releaseNotes.isEmpty
              ? '当前版本 ${UpdateService.currentVersionName}，建议更新到最新版。'
              : version.releaseNotes,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () {
              UpdateService.openDownload(version.downloadUrl);
              Navigator.of(context).pop();
            },
            child: const Text('立即下载'),
          ),
        ],
      ),
    );
  }
}

class UpdateRequiredPage extends StatelessWidget {
  const UpdateRequiredPage({super.key, required this.version});

  final AppVersion version;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '必须更新后才能继续使用',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                Text(
                  '当前版本 ${UpdateService.currentVersionName}，官网最新版本 ${version.versionName}。版本差距超过 5 个构建号，需要更新客户端。',
                ),
                if (version.releaseNotes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(version.releaseNotes),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => UpdateService.openDownload(
                      version.downloadUrl,
                    ),
                    icon: const Icon(Icons.download),
                    label: const Text('下载最新版本'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.api, required this.onSignedIn});

  final ApiClient api;
  final Future<void> Function(String token, Map<String, dynamic> user)
      onSignedIn;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final username = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> _login() async {
    if (busy) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.login(username.text, password.text);
      await widget.onSignedIn(result['access_token'] as String,
          Map<String, dynamic>.from(result['user'] as Map));
    } catch (exc) {
      setState(() => error = friendlyOperationError(exc));
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  void dispose() {
    username.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Text('Chat-now',
                  style: Theme.of(context).textTheme.headlineLarge),
              Text(
                AppEnvironment.apiBaseUrl,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              TextField(
                  controller: username,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Username')),
              TextField(
                  controller: password,
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _login(),
                  decoration: const InputDecoration(labelText: 'Password')),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: busy ? null : _login,
                icon: const Icon(Icons.login),
                label: Text(busy ? '正在连接' : '登录'),
              ),
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => RegisterPage(
                              api: widget.api, onSignedIn: widget.onSignedIn),
                        )),
                icon: const Icon(Icons.person_add),
                label: const Text('创建账号'),
              ),
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => PasswordResetPage(api: widget.api),
                        )),
                icon: const Icon(Icons.lock_reset),
                label: const Text('找回密码'),
              ),
              if (error != null)
                Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
      ),
    );
  }
}

class PasswordResetPage extends StatefulWidget {
  const PasswordResetPage({
    super.key,
    required this.api,
    this.initialUser,
    this.changePassword = false,
  });

  final ApiClient api;
  final Map<String, dynamic>? initialUser;
  final bool changePassword;

  @override
  State<PasswordResetPage> createState() => _PasswordResetPageState();
}

class _PasswordResetPageState extends State<PasswordResetPage> {
  late final username = TextEditingController(
    text: widget.initialUser?['username'] as String? ?? '',
  );
  late final nickname = TextEditingController(
    text: widget.initialUser?['nickname'] as String? ?? '',
  );
  final qqNumber = TextEditingController();
  final phoneNumber = TextEditingController();
  final newPassword = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> _submit() async {
    if (busy) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (widget.changePassword) {
        await widget.api.changePassword(
          username: username.text.trim(),
          nickname: nickname.text.trim(),
          qqNumber: qqNumber.text.trim(),
          phoneNumber: phoneNumber.text.trim(),
          newPassword: newPassword.text,
        );
      } else {
        await widget.api.resetPassword(
          username: username.text.trim(),
          nickname: nickname.text.trim(),
          qqNumber: qqNumber.text.trim(),
          phoneNumber: phoneNumber.text.trim(),
          newPassword: newPassword.text,
        );
      }
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.changePassword ? '密码已修改' : '密码已重置')),
      );
      Navigator.of(context).pop();
    } catch (exc) {
      if (mounted) {
        setState(() => error = friendlyOperationError(exc));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  void dispose() {
    username.dispose();
    nickname.dispose();
    qqNumber.dispose();
    phoneNumber.dispose();
    newPassword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.changePassword ? '修改密码' : '找回密码')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              TextField(
                controller: username,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '用户名'),
              ),
              TextField(
                controller: nickname,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '昵称'),
              ),
              TextField(
                controller: qqNumber,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '绑定 QQ 号'),
              ),
              TextField(
                controller: phoneNumber,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '绑定手机号'),
              ),
              TextField(
                controller: newPassword,
                obscureText: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(labelText: '新密码'),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: busy ? null : _submit,
                icon: const Icon(Icons.lock_reset),
                label: Text(busy ? '正在提交' : '确认修改'),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key, required this.api, required this.onSignedIn});

  final ApiClient api;
  final Future<void> Function(String token, Map<String, dynamic> user)
      onSignedIn;

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final username = TextEditingController();
  final nickname = TextEditingController();
  final password = TextEditingController();
  final qqNumber = TextEditingController();
  final phoneNumber = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> _register() async {
    if (busy) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.register(
        username.text.trim(),
        password.text,
        nickname.text.trim(),
        qqNumber.text.trim(),
        phoneNumber.text.trim(),
      );
      await widget.onSignedIn(result['access_token'] as String,
          Map<String, dynamic>.from(result['user'] as Map));
      if (mounted) Navigator.of(context).pop();
    } catch (exc) {
      setState(() => error = friendlyOperationError(exc));
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  void dispose() {
    username.dispose();
    nickname.dispose();
    password.dispose();
    qqNumber.dispose();
    phoneNumber.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('注册')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              TextField(
                  controller: username,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: '用户名')),
              TextField(
                  controller: nickname,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: '昵称')),
              TextField(
                  controller: password,
                  obscureText: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: '密码')),
              TextField(
                  controller: qqNumber,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'QQ 号')),
              TextField(
                  controller: phoneNumber,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _register(),
                  decoration: const InputDecoration(labelText: '手机号')),
              const SizedBox(height: 16),
              FilledButton.icon(
                  onPressed: busy ? null : _register,
                  icon: const Icon(Icons.person_add),
                  label: Text(busy ? '正在注册' : '注册')),
              if (error != null)
                Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.api,
    required this.me,
    required this.onLogout,
    required this.onProfileChanged,
  });

  final ApiClient api;
  final Map<String, dynamic> me;
  final Future<void> Function() onLogout;
  final ValueChanged<Map<String, dynamic>> onProfileChanged;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final TabController tabController;
  int unreadTotal = 0;
  int conversationsRefreshSignal = 0;
  int friendsRefreshSignal = 0;
  int requestsRefreshSignal = 0;
  int pendingRequestCount = 0;
  final Map<int, int> lastConversationMessageIds = <int, int>{};
  final Map<int, String> friendDisplayNames = <int, String>{};
  final Set<int> notifiedMessageIds = <int>{};
  RealtimeClient? realtime;
  StreamSubscription<Map<String, dynamic>>? realtimeSubscription;
  StreamSubscription<Object>? realtimeErrorSubscription;
  Timer? backgroundRefreshTimer;
  bool backgroundRefreshing = false;
  bool conversationBaselineReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    tabController = TabController(length: 5, vsync: this);
    tabController.addListener(() {
      if (tabController.indexIsChanging) {
        return;
      }
      if (tabController.index == 0) {
        unawaited(_syncConversations(notify: false));
      } else if (tabController.index == 1) {
        unawaited(_syncFriends());
      } else if (tabController.index == 3) {
        unawaited(_syncFriendRequests());
      }
    });
    unawaited(_bootstrapBackgroundSync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    backgroundRefreshTimer?.cancel();
    realtimeSubscription?.cancel();
    realtimeErrorSubscription?.cancel();
    unawaited(realtime?.dispose() ?? Future<void>.value());
    tabController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncAll(notify: false));
    }
  }

  Future<void> _bootstrapBackgroundSync() async {
    await _syncAll(notify: false);
    if (!mounted) {
      return;
    }
    _connectRealtime();
    backgroundRefreshTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(_syncAll(notify: true)),
    );
  }

  void _connectRealtime() {
    realtime = RealtimeClient(widget.api);
    realtimeSubscription = realtime!.events.listen(_handleRealtimeEvent);
    realtimeErrorSubscription = realtime!.errors.listen((_) {
      unawaited(_syncAll(notify: false));
    });
    realtime!.connect();
  }

  Future<void> _syncAll({required bool notify}) async {
    if (backgroundRefreshing) {
      return;
    }
    backgroundRefreshing = true;
    try {
      await _syncFriends();
      await _syncFriendRequests();
      await _syncConversations(notify: notify);
    } finally {
      backgroundRefreshing = false;
    }
  }

  Future<void> _syncFriends() async {
    try {
      final items = await widget.api.friends();
      final next =
          items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
      await AppCache.saveFriends(widget.api.currentUserId, next);
      friendDisplayNames
        ..clear()
        ..addEntries(next.map(
          (friend) => MapEntry(friend['id'] as int, displayName(friend)),
        ));
      if (!mounted) {
        return;
      }
      setState(() => friendsRefreshSignal++);
    } catch (_) {
      // Page-level refresh keeps the last cached state visible.
    }
  }

  Future<void> _syncFriendRequests() async {
    try {
      final items = await widget.api.friendRequests();
      final next =
          items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
      await AppCache.saveFriendRequests(widget.api.currentUserId, next);
      final nextPending = next.where(_isIncomingPendingRequest).length;
      if (!mounted) {
        return;
      }
      setState(() {
        pendingRequestCount = nextPending;
        requestsRefreshSignal++;
      });
    } catch (_) {
      // Keep the existing badge and cached request list on transient failures.
    }
  }

  bool _isIncomingPendingRequest(Map<String, dynamic> request) {
    final toUser = request['to_user'];
    final toUserId = toUser is Map ? intFromValue(toUser['id']) : null;
    return request['status'] == 'pending' &&
        toUserId == widget.api.currentUserId;
  }

  Future<void> _syncConversations({required bool notify}) async {
    try {
      final items = await widget.api.conversations();
      final next =
          items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
      _rememberConversationMemberNames(next);
      await AppCache.saveConversations(widget.api.currentUserId, next);
      _observeConversationMessages(next, notify: notify);
      final nextUnreadTotal = await _calculateUnreadTotal(next);
      if (!mounted) {
        return;
      }
      setState(() {
        unreadTotal = nextUnreadTotal;
        conversationsRefreshSignal++;
      });
    } catch (_) {
      // The active page keeps showing its cached conversation list.
    }
  }

  void _rememberConversationMemberNames(
    List<Map<String, dynamic>> conversations,
  ) {
    for (final conversation in conversations) {
      final members = conversation['members'];
      if (members is! List) {
        continue;
      }
      for (final member in members) {
        if (member is! Map) {
          continue;
        }
        final memberId = intFromValue(member['id']);
        if (memberId == null || memberId == widget.api.currentUserId) {
          continue;
        }
        friendDisplayNames.putIfAbsent(memberId, () => displayName(member));
      }
    }
  }

  void _observeConversationMessages(
    List<Map<String, dynamic>> conversations, {
    required bool notify,
  }) {
    for (final conversation in conversations) {
      final conversationId = intFromValue(conversation['id']);
      final last = conversation['last_message'];
      if (conversationId == null || last is! Map) {
        continue;
      }
      final message = Map<String, dynamic>.from(last);
      final lastId = messageIdFrom(message);
      if (lastId == null) {
        continue;
      }

      final hadPrevious =
          lastConversationMessageIds.containsKey(conversationId);
      final previous = lastConversationMessageIds[conversationId];
      final isNew =
          hadPrevious ? lastId > (previous ?? 0) : conversationBaselineReady;
      if (previous == null || lastId > previous) {
        lastConversationMessageIds[conversationId] = lastId;
      }

      if (notify && isNew && _isIncomingMessage(message)) {
        unawaited(_notifyIncomingMessage(message, conversation));
      }
    }
    conversationBaselineReady = true;
  }

  bool _isIncomingMessage(Map<String, dynamic> message) {
    return intFromValue(message['sender_id']) != widget.api.currentUserId &&
        message['status'] != 'recalled' &&
        message['message_type'] != 'recalled';
  }

  Future<int> _calculateUnreadTotal(
    List<Map<String, dynamic>> conversations,
  ) async {
    final markers = await AppCache.loadReadMarkers(widget.api.currentUserId);
    var total = 0;

    for (final conversation in conversations) {
      final conversationId = intFromValue(conversation['id']);
      final last = conversation['last_message'];
      if (conversationId == null || last is! Map) {
        continue;
      }
      final lastMessage = Map<String, dynamic>.from(last);
      final lastId = messageIdFrom(lastMessage);
      final readId = markers[conversationId] ?? 0;
      if (lastId == null ||
          lastId <= readId ||
          intFromValue(lastMessage['sender_id']) == widget.api.currentUserId) {
        continue;
      }

      try {
        final history = await widget.api.messages(conversationId);
        final messages = history
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        await AppCache.saveMessages(
          widget.api.currentUserId,
          conversationId,
          messages,
        );
        total += messages
            .where((message) =>
                intFromValue(message['sender_id']) !=
                    widget.api.currentUserId &&
                (messageIdFrom(message) ?? 0) > readId)
            .length;
      } catch (_) {
        total += 1;
      }
    }
    return total;
  }

  void _handleRealtimeEvent(Map<String, dynamic> event) {
    if (event['type'] == 'message') {
      final rawMessage = event['message'];
      if (rawMessage is Map) {
        final message = Map<String, dynamic>.from(rawMessage);
        if (_isIncomingMessage(message)) {
          unawaited(_notifyIncomingMessage(message));
        }
        unawaited(_cacheRealtimeMessage(message));
      }
      unawaited(_syncConversations(notify: false));
      return;
    }

    if (event['type'] == 'message_recalled' ||
        event['type'] == 'messages_read' ||
        event['type'] == 'conversation_deleted') {
      unawaited(_syncConversations(notify: false));
      return;
    }

    if (event['type'] == 'friend_deleted') {
      unawaited(_syncAll(notify: false));
    }
  }

  Future<void> _cacheRealtimeMessage(Map<String, dynamic> message) async {
    final conversationId = intFromValue(message['conversation_id']);
    if (conversationId == null) {
      return;
    }
    final messages = await AppCache.loadMessages(
      widget.api.currentUserId,
      conversationId,
    );
    final id = messageIdFrom(message);
    final clientMessageId = message['client_message_id'];
    var replaced = false;
    for (var i = 0; i < messages.length; i++) {
      final existing = messages[i];
      if ((id != null && messageIdFrom(existing) == id) ||
          (clientMessageId != null &&
              existing['client_message_id'] == clientMessageId)) {
        messages[i] = message;
        replaced = true;
        break;
      }
    }
    if (!replaced) {
      messages.add(message);
    }
    await AppCache.saveMessages(
      widget.api.currentUserId,
      conversationId,
      messages,
    );
  }

  Future<void> _notifyIncomingMessage(
    Map<String, dynamic> message, [
    Map<String, dynamic>? conversation,
  ]) async {
    final messageId = messageIdFrom(message);
    if (messageId != null && !notifiedMessageIds.add(messageId)) {
      return;
    }
    final senderId = intFromValue(message['sender_id']);
    final title = _displayNameForSender(senderId, conversation);
    final preview = compactNotificationText(messagePreview(message));
    await WindowsNotifications.showBackgroundMessage(
      title: title,
      body: preview.isEmpty ? '收到一条新消息' : preview,
    );
  }

  String _displayNameForSender(
    int? senderId, [
    Map<String, dynamic>? conversation,
  ]) {
    if (senderId != null) {
      final cached = friendDisplayNames[senderId];
      if (cached != null && cached.trim().isNotEmpty) {
        return cached;
      }
    }
    final members = conversation?['members'];
    if (senderId != null && members is List) {
      for (final member in members) {
        if (member is Map && intFromValue(member['id']) == senderId) {
          return displayName(member);
        }
      }
    }
    return 'Chat-now';
  }

  void _setUnreadTotal(int count) {
    if (count == unreadTotal || !mounted) {
      return;
    }
    setState(() => unreadTotal = count);
  }

  Widget _badgedIcon(IconData icon, int count) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        if (count > 0)
          Positioned(
            right: -10,
            top: -8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.red,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                count > 99 ? '99+' : '$count',
                style: const TextStyle(color: Colors.white, fontSize: 10),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.me['nickname'] as String? ?? 'Chat-now'),
        bottom: TabBar(
          controller: tabController,
          isScrollable: true,
          tabs: [
            Tab(icon: _badgedIcon(Icons.forum, unreadTotal), text: '聊天'),
            const Tab(icon: Icon(Icons.people), text: '好友'),
            const Tab(icon: Icon(Icons.search), text: '搜索'),
            Tab(
                icon: _badgedIcon(Icons.inbox, pendingRequestCount),
                text: '申请'),
            const Tab(icon: Icon(Icons.person), text: '个人'),
          ],
        ),
      ),
      body: TabBarView(
        controller: tabController,
        children: [
          ConversationsPage(
            api: widget.api,
            refreshSignal: conversationsRefreshSignal,
            onUnreadTotalChanged: _setUnreadTotal,
          ),
          FriendsPage(
            api: widget.api,
            refreshSignal: friendsRefreshSignal,
          ),
          SearchPage(api: widget.api),
          RequestsPage(
            api: widget.api,
            refreshSignal: requestsRefreshSignal,
            onChanged: () => unawaited(_syncAll(notify: false)),
          ),
          ProfilePage(
            api: widget.api,
            me: widget.me,
            onLogout: widget.onLogout,
            onChanged: widget.onProfileChanged,
          ),
        ],
      ),
    );
  }
}

class ConversationsPage extends StatefulWidget {
  const ConversationsPage({
    super.key,
    required this.api,
    required this.refreshSignal,
    required this.onUnreadTotalChanged,
  });

  final ApiClient api;
  final int refreshSignal;
  final ValueChanged<int> onUnreadTotalChanged;

  @override
  State<ConversationsPage> createState() => _ConversationsPageState();
}

class _ConversationsPageState extends State<ConversationsPage> {
  final List<Map<String, dynamic>> conversations = <Map<String, dynamic>>[];
  final Map<int, int> unreadCounts = <int, int>{};
  final Map<int, String> friendDisplayNames = <int, String>{};
  Timer? refreshTimer;
  bool loading = true;
  bool refreshing = false;
  String? error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCached());
    unawaited(_reload());
    refreshTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_reload(silent: true)),
    );
  }

  @override
  void didUpdateWidget(covariant ConversationsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshSignal != oldWidget.refreshSignal) {
      unawaited(_loadCached());
    }
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadCached() async {
    await _loadCachedFriendNames();
    final cached = await AppCache.loadConversations(widget.api.currentUserId);
    if (!mounted || cached.isEmpty) {
      return;
    }
    setState(() {
      conversations
        ..clear()
        ..addAll(cached);
      loading = false;
    });
    unawaited(_refreshUnreadCounts());
  }

  Future<void> _loadCachedFriendNames() async {
    final friends = await AppCache.loadFriends(widget.api.currentUserId);
    if (!mounted || friends.isEmpty) {
      return;
    }
    setState(() {
      friendDisplayNames
        ..clear()
        ..addEntries(friends.map(
          (friend) => MapEntry(friend['id'] as int, displayName(friend)),
        ));
    });
  }

  String _friendlyError(Object exc) {
    final text = friendlyOperationError(exc);
    if (text == '服务器连接超时，请稍后再试') {
      return '服务器连接超时，正在保留上一次对话列表';
    }
    return text;
  }

  Future<void> _reload({bool silent = false}) async {
    if (!mounted) {
      return;
    }
    if (!silent) {
      setState(() {
        refreshing = true;
        error = null;
      });
    }
    try {
      final items = await widget.api.conversations();
      unawaited(_loadCachedFriendNames());
      final next =
          items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
      await AppCache.saveConversations(widget.api.currentUserId, next);
      if (!mounted) {
        return;
      }
      setState(() {
        conversations
          ..clear()
          ..addAll(next);
        loading = false;
        refreshing = false;
        error = null;
      });
      unawaited(_refreshUnreadCounts());
    } catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        loading = false;
        refreshing = false;
        error = _friendlyError(exc);
      });
    }
  }

  int? _messageId(Map<dynamic, dynamic>? message) {
    final raw = message?['id'];
    return raw is int ? raw : int.tryParse('${raw ?? ''}');
  }

  Future<void> _refreshUnreadCounts() async {
    final markers = await AppCache.loadReadMarkers(widget.api.currentUserId);
    final nextCounts = <int, int>{};

    for (final conversation in conversations) {
      final conversationId = conversation['id'] as int;
      final last = conversation['last_message'] as Map?;
      final lastId = _messageId(last);
      if (last == null || lastId == null) {
        nextCounts[conversationId] = 0;
        continue;
      }

      final lastSenderId = last['sender_id'];
      final readId = markers[conversationId] ?? 0;
      if (lastSenderId == widget.api.currentUserId || lastId <= readId) {
        nextCounts[conversationId] = 0;
        continue;
      }

      try {
        final history = await widget.api.messages(conversationId);
        final messages = history
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        await AppCache.saveMessages(
          widget.api.currentUserId,
          conversationId,
          messages,
        );
        nextCounts[conversationId] = messages
            .where((message) =>
                (message['sender_id'] != widget.api.currentUserId) &&
                ((_messageId(message) ?? 0) > readId))
            .length;
      } catch (_) {
        nextCounts[conversationId] = 1;
      }
    }

    if (!mounted) {
      return;
    }
    final total = nextCounts.values.fold<int>(0, (sum, count) => sum + count);
    setState(() {
      unreadCounts
        ..clear()
        ..addAll(nextCounts);
    });
    widget.onUnreadTotalChanged(total);
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        children: [
          if (loading || refreshing) const LinearProgressIndicator(),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (!loading && conversations.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('暂无对话'),
            ),
          for (final conversation in conversations)
            _buildConversationTile(context, conversation),
        ],
      ),
    );
  }

  Widget _buildConversationTile(
    BuildContext context,
    Map<String, dynamic> conversation,
  ) {
    final members = List<dynamic>.from(conversation['members'] as List);
    final other = members.cast<Map>().firstWhere(
          (member) => member['id'] != widget.api.currentUserId,
          orElse: () => members.first as Map,
        );
    final last = conversation['last_message'] as Map?;
    final lastId = _messageId(last);
    final otherId = other['id'] as int;
    final title = friendDisplayNames[otherId] ?? displayName(other);
    final unread = unreadCounts[conversation['id'] as int] ?? 0;
    return ListTile(
      leading: userAvatar(widget.api, other),
      title: Text(title),
      subtitle: Text(messagePreview(last)),
      trailing: unread > 0
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.red,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                unread > 99 ? '99+' : '$unread',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            )
          : null,
      onTap: () async {
        final currentConversationId = conversation['id'] as int;
        final receiverId = otherId;
        unawaited(AppCache.markConversationRead(
          widget.api.currentUserId,
          currentConversationId,
          lastId,
        ));
        setState(() => unreadCounts[currentConversationId] = 0);
        widget.onUnreadTotalChanged(
          unreadCounts.values.fold<int>(0, (sum, count) => sum + count),
        );
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ChatPage(
            api: widget.api,
            title: title,
            conversationId: currentConversationId,
            receiverId: receiverId,
          ),
        ));
        unawaited(_reload(silent: true));
      },
    );
  }
}

class FriendsPage extends StatefulWidget {
  const FriendsPage({
    super.key,
    required this.api,
    required this.refreshSignal,
  });

  final ApiClient api;
  final int refreshSignal;

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  final List<Map<String, dynamic>> friends = <Map<String, dynamic>>[];
  Timer? refreshTimer;
  bool loading = true;
  bool refreshing = false;
  String? error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCached());
    unawaited(_reload());
    refreshTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_reload(silent: true)),
    );
  }

  @override
  void didUpdateWidget(covariant FriendsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshSignal != oldWidget.refreshSignal) {
      unawaited(_loadCached());
    }
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadCached() async {
    final cached = await AppCache.loadFriends(widget.api.currentUserId);
    if (!mounted || cached.isEmpty) {
      return;
    }
    setState(() {
      friends
        ..clear()
        ..addAll(cached);
      loading = false;
    });
  }

  String _friendlyError(Object exc) {
    final text = friendlyOperationError(exc);
    if (text == '服务器连接超时，请稍后再试') {
      return '服务器连接超时，正在保留上一次好友列表';
    }
    return text;
  }

  Future<void> _reload({bool silent = false}) async {
    if (!mounted) {
      return;
    }
    if (!silent) {
      setState(() {
        refreshing = true;
        error = null;
      });
    }
    try {
      final items = await widget.api.friends();
      final next =
          items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
      await AppCache.saveFriends(widget.api.currentUserId, next);
      if (!mounted) {
        return;
      }
      setState(() {
        friends
          ..clear()
          ..addAll(next);
        loading = false;
        refreshing = false;
        error = null;
      });
    } catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        loading = false;
        refreshing = false;
        error = _friendlyError(exc);
      });
    }
  }

  Future<void> _editRemark(Map<String, dynamic> friend) async {
    final controller =
        TextEditingController(text: friend['remark'] as String? ?? '');
    final remark = await showDialog<String?>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('设置 ${displayName(friend)} 的备注'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 64,
          decoration: const InputDecoration(
            labelText: '备注',
            hintText: '留空则显示对方昵称',
          ),
          onSubmitted: (_) => Navigator.of(context).pop(controller.text.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(null),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (remark == null) {
      return;
    }
    try {
      final updated = await widget.api.updateFriendRemark(
        friend['id'] as int,
        remark.isEmpty ? null : remark,
      );
      final index = friends.indexWhere((item) => item['id'] == updated['id']);
      if (!mounted) {
        return;
      }
      setState(() {
        if (index >= 0) {
          friends[index] = updated;
        }
      });
      await AppCache.saveFriends(widget.api.currentUserId, friends);
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('备注保存失败：${_friendlyError(exc)}')),
      );
    }
  }

  Future<void> _deleteFriend(Map<String, dynamic> friend) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除 ${displayName(friend)}'),
        content: const Text('删除好友会同时删除双方云端聊天记录，删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    try {
      await widget.api.deleteFriend(friend['id'] as int);
      if (!mounted) {
        return;
      }
      setState(() => friends.removeWhere((item) => item['id'] == friend['id']));
      await AppCache.saveFriends(widget.api.currentUserId, friends);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('好友已删除，云端聊天记录已清除')),
      );
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除好友失败：${_friendlyError(exc)}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        children: [
          if (loading || refreshing) const LinearProgressIndicator(),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (!loading && friends.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('暂无好友'),
            ),
          for (final friend in friends)
            ListTile(
              leading: userAvatar(widget.api, friend),
              title: Text(displayName(friend)),
              subtitle: Text(
                friend['remark'] == null || '${friend['remark']}'.isEmpty
                    ? friend['username'] as String
                    : '${friend['nickname']} · ${friend['username']}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: '设置备注',
                    icon: const Icon(Icons.edit_note),
                    onPressed: () => _editRemark(friend),
                  ),
                  IconButton(
                    tooltip: '聊天',
                    icon: const Icon(Icons.chat),
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => ChatPage(
                        api: widget.api,
                        title: displayName(friend),
                        receiverId: friend['id'] as int,
                      ),
                    )),
                  ),
                  IconButton(
                    tooltip: '删除好友',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _deleteFriend(friend),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final keyword = TextEditingController();
  List<dynamic> results = [];
  final Set<int> pendingUserIds = <int>{};
  final Set<int> friendUserIds = <int>{};
  int? busyUserId;
  bool searching = false;
  String? message;
  String? error;

  @override
  void initState() {
    super.initState();
    _loadRelationshipState();
  }

  @override
  void dispose() {
    keyword.dispose();
    super.dispose();
  }

  String _friendlyError(Object exc) {
    final text = friendlyOperationError(exc);
    return switch (text) {
      'Already friends' => '你们已经是好友了',
      'Cannot add yourself' => '不能添加自己为好友',
      'Target user not found' => '找不到这个用户',
      _ => text,
    };
  }

  Future<void> _loadRelationshipState() async {
    try {
      final data = await Future.wait<List<dynamic>>([
        widget.api.friendRequests(),
        widget.api.friends(),
      ]);
      if (!mounted) {
        return;
      }

      final nextPending = <int>{};
      for (final raw in data[0]) {
        final request = Map<String, dynamic>.from(raw as Map);
        final from = Map<String, dynamic>.from(request['from_user'] as Map);
        final to = Map<String, dynamic>.from(request['to_user'] as Map);
        if (request['status'] == 'pending' &&
            from['id'] == widget.api.currentUserId) {
          nextPending.add(to['id'] as int);
        }
      }

      final nextFriends = <int>{};
      for (final raw in data[1]) {
        final friend = Map<String, dynamic>.from(raw as Map);
        nextFriends.add(friend['id'] as int);
      }

      setState(() {
        pendingUserIds
          ..clear()
          ..addAll(nextPending);
        friendUserIds
          ..clear()
          ..addAll(nextFriends);
      });
    } catch (_) {
      // The search page can still work if this preflight state refresh fails.
    }
  }

  Future<void> _search() async {
    final term = keyword.text.trim();
    if (term.isEmpty) {
      setState(() {
        results = [];
        message = null;
        error = '请输入用户名或昵称';
      });
      return;
    }

    setState(() {
      searching = true;
      message = null;
      error = null;
    });

    try {
      final items = await widget.api.searchUsers(term);
      if (!mounted) {
        return;
      }
      setState(() => results = items);
      await _loadRelationshipState();
    } catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() => error = '搜索失败：${_friendlyError(exc)}');
    } finally {
      if (mounted) {
        setState(() => searching = false);
      }
    }
  }

  Future<void> _add(int userId) async {
    if (friendUserIds.contains(userId) || pendingUserIds.contains(userId)) {
      return;
    }

    setState(() {
      busyUserId = userId;
      message = null;
      error = null;
    });

    try {
      await widget.api.sendFriendRequest(userId);
      if (!mounted) {
        return;
      }
      setState(() {
        pendingUserIds.add(userId);
        message = '好友申请已发送。对方会在“申请”页看到并接受。';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('好友申请已发送')),
      );
    } catch (exc) {
      if (!mounted) {
        return;
      }
      final friendly = _friendlyError(exc);
      setState(() => error = '添加失败：$friendly');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('添加失败：$friendly')),
      );
    } finally {
      if (mounted) {
        setState(() => busyUserId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
                child: TextField(
                    controller: keyword,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: const InputDecoration(labelText: '用户名或昵称'))),
            IconButton(
                tooltip: '搜索',
                onPressed: searching ? null : _search,
                icon: searching
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search)),
          ],
        ),
        if (message != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              message!,
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (!searching && results.isEmpty && keyword.text.trim().isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: Text('没有搜索到用户'),
          ),
        for (final item in results) _buildResultTile(item),
      ],
    );
  }

  Widget _buildResultTile(dynamic raw) {
    final item = Map<String, dynamic>.from(raw as Map);
    final userId = item['id'] as int;
    final isBusy = busyUserId == userId;
    final isPending = pendingUserIds.contains(userId);
    final isFriend = friendUserIds.contains(userId);
    final disabled = isBusy || isPending || isFriend;

    return ListTile(
      leading: userAvatar(widget.api, item),
      title: Text(item['nickname'] as String),
      subtitle: Text(item['username'] as String),
      trailing: TextButton.icon(
        onPressed: disabled ? null : () => _add(userId),
        icon: isBusy
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(isFriend
                ? Icons.check
                : isPending
                    ? Icons.schedule
                    : Icons.person_add),
        label: Text(isFriend
            ? '已是好友'
            : isPending
                ? '已发送'
                : '添加'),
      ),
    );
  }
}

class RequestsPage extends StatefulWidget {
  const RequestsPage({
    super.key,
    required this.api,
    required this.refreshSignal,
    required this.onChanged,
  });

  final ApiClient api;
  final int refreshSignal;
  final VoidCallback onChanged;

  @override
  State<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends State<RequestsPage> {
  final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];
  Timer? refreshTimer;
  bool loading = true;
  bool refreshing = false;
  int? busyRequestId;
  String? error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCached());
    unawaited(_reload());
    refreshTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_reload(silent: true)),
    );
  }

  @override
  void didUpdateWidget(covariant RequestsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshSignal != oldWidget.refreshSignal) {
      unawaited(_loadCached());
    }
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadCached() async {
    final cached = await AppCache.loadFriendRequests(widget.api.currentUserId);
    if (!mounted || cached.isEmpty) {
      return;
    }
    setState(() {
      requests
        ..clear()
        ..addAll(cached);
      loading = false;
    });
  }

  Future<void> _reload({bool silent = false}) async {
    if (!mounted) {
      return;
    }
    if (!silent) {
      setState(() {
        refreshing = true;
        error = null;
      });
    }
    try {
      final items = await widget.api.friendRequests();
      final next =
          items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
      await AppCache.saveFriendRequests(widget.api.currentUserId, next);
      if (!mounted) {
        return;
      }
      setState(() {
        requests
          ..clear()
          ..addAll(next);
        loading = false;
        refreshing = false;
        error = null;
      });
    } catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        loading = false;
        refreshing = false;
        error = _friendlyError(exc);
      });
    }
  }

  String _friendlyError(Object exc) {
    final text = friendlyOperationError(exc);
    if (text == '服务器连接超时，请稍后再试') {
      return '服务器连接超时，正在保留上一次申请列表';
    }
    return switch (text) {
      'Cannot accept this request' => '你不能接受这条申请',
      'Cannot reject this request' => '你不能拒绝这条申请',
      'Request is not pending' => '这条申请已经处理过了',
      'Friend request not found' => '找不到这条好友申请',
      _ => text,
    };
  }

  Future<void> _accept(int requestId) async {
    try {
      setState(() => busyRequestId = requestId);
      await widget.api.acceptRequest(requestId);
      if (!mounted) {
        return;
      }
      setState(() {
        for (final request in requests) {
          if (request['id'] == requestId) {
            request['status'] = 'accepted';
          }
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已接受好友申请')),
      );
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('接受失败：${_friendlyError(exc)}')),
      );
    } finally {
      if (mounted) {
        setState(() => busyRequestId = null);
        widget.onChanged();
        unawaited(_reload(silent: true));
      }
    }
  }

  Future<void> _reject(int requestId) async {
    try {
      setState(() => busyRequestId = requestId);
      await widget.api.rejectRequest(requestId);
      if (!mounted) {
        return;
      }
      setState(() {
        for (final request in requests) {
          if (request['id'] == requestId) {
            request['status'] = 'rejected';
          }
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已拒绝好友申请')),
      );
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('拒绝失败：${_friendlyError(exc)}')),
      );
    } finally {
      if (mounted) {
        setState(() => busyRequestId = null);
        widget.onChanged();
        unawaited(_reload(silent: true));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        children: [
          if (loading || refreshing) const LinearProgressIndicator(),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (!loading && requests.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('暂无好友申请'),
            ),
          for (final request in requests) _buildRequestTile(request),
        ],
      ),
    );
  }

  Widget _buildRequestTile(Map<String, dynamic> request) {
    final from = Map<String, dynamic>.from(request['from_user'] as Map);
    final incoming =
        (request['to_user'] as Map)['id'] == widget.api.currentUserId;
    final pending = request['status'] == 'pending';
    final busy = busyRequestId == request['id'];
    return ListTile(
      leading: userAvatar(widget.api, from),
      title: Text(from['nickname'] as String),
      subtitle: Text('${request['status']}'),
      trailing: incoming && pending
          ? Wrap(
              spacing: 8,
              children: [
                IconButton(
                  tooltip: '接受',
                  onPressed: busy ? null : () => _accept(request['id'] as int),
                  icon: busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check),
                ),
                IconButton(
                  tooltip: '拒绝',
                  onPressed: busy ? null : () => _reject(request['id'] as int),
                  icon: const Icon(Icons.close),
                ),
              ],
            )
          : null,
    );
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.api,
    required this.me,
    required this.onLogout,
    required this.onChanged,
  });

  final ApiClient api;
  final Map<String, dynamic> me;
  final Future<void> Function() onLogout;
  final ValueChanged<Map<String, dynamic>> onChanged;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late final nickname =
      TextEditingController(text: widget.me['nickname'] as String?);
  late final FocusNode nicknameFocusNode;
  late String savedNickname = widget.me['nickname'] as String? ?? '';
  late String? avatarUrl = widget.me['avatar_url'] as String?;
  String? message;
  bool checkingUpdate = false;
  bool uploadingAvatar = false;

  @override
  void initState() {
    super.initState();
    nicknameFocusNode = FocusNode();
    nicknameFocusNode.addListener(() {
      if (!nicknameFocusNode.hasFocus) {
        unawaited(_saveNicknameIfChanged());
      }
    });
  }

  Future<void> _saveNicknameIfChanged() async {
    final nextNickname = nickname.text.trim();
    if (nextNickname.isEmpty || nextNickname == savedNickname) {
      return;
    }
    try {
      final user = await widget.api.updateMe(nickname: nextNickname);
      savedNickname = user['nickname'] as String? ?? nextNickname;
      avatarUrl = user['avatar_url'] as String?;
      widget.onChanged(user);
      if (mounted) {
        setState(() => message = '昵称已保存');
      }
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('昵称保存失败：${friendlyOperationError(exc)}')),
      );
    }
  }

  Future<void> _uploadAvatar() async {
    if (uploadingAvatar) {
      return;
    }
    final path = await WindowsFilePicker.pickFile(imagesOnly: true);
    if (path == null) {
      return;
    }
    setState(() {
      uploadingAvatar = true;
      message = null;
    });
    try {
      final asset = await widget.api.uploadAvatar(path);
      final nextUser = Map<String, dynamic>.from(widget.me);
      nextUser['nickname'] = savedNickname;
      nextUser['avatar_url'] = asset['download_url'];
      avatarUrl = asset['download_url'] as String?;
      widget.onChanged(nextUser);
      if (!mounted) {
        return;
      }
      setState(() => message = '头像已上传并覆盖旧头像');
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('上传头像失败：${friendlyOperationError(exc)}')),
      );
    } finally {
      if (mounted) {
        setState(() => uploadingAvatar = false);
      }
    }
  }

  Future<void> _showAvatarOptions() async {
    final hasAvatar = avatarUrl != null && avatarUrl!.isNotEmpty;
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasAvatar)
              ListTile(
                leading: const Icon(Icons.visibility),
                title: const Text('查看当前头像'),
                onTap: () => Navigator.of(context).pop('view'),
              ),
            if (hasAvatar)
              ListTile(
                leading: const Icon(Icons.save_alt),
                title: const Text('另存为'),
                onTap: () => Navigator.of(context).pop('save'),
              ),
            ListTile(
              leading: const Icon(Icons.image),
              title: Text(hasAvatar ? '更换新头像' : '上传头像'),
              onTap: () => Navigator.of(context).pop('change'),
            ),
          ],
        ),
      ),
    );
    if (selected == 'view') {
      await _viewAvatar();
    } else if (selected == 'save') {
      await _saveAvatarAs();
    } else if (selected == 'change') {
      await _uploadAvatar();
    }
  }

  Future<void> _viewAvatar() async {
    final url = avatarUrl;
    if (url == null || url.isEmpty) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: SizedBox(
          width: 520,
          height: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: InteractiveViewer(
                    child: Image.network(
                      widget.api.absoluteUri(url).toString(),
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        unawaited(_saveAvatarAs());
                      },
                      icon: const Icon(Icons.save_alt),
                      label: const Text('另存为'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _saveAvatarAs() async {
    final url = avatarUrl;
    if (url == null || url.isEmpty) {
      return;
    }
    final target = await WindowsFilePicker.saveFile(
      suggestedName: 'Chat-now-avatar.png',
      imagesOnly: true,
    );
    if (target == null) {
      return;
    }
    try {
      final bytes = await widget.api.downloadFile(url);
      await File(target).writeAsBytes(bytes);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('头像已保存')),
      );
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('头像保存失败：${friendlyOperationError(exc)}')),
      );
    }
  }

  Future<void> _checkForUpdates() async {
    if (checkingUpdate) {
      return;
    }
    setState(() => checkingUpdate = true);
    try {
      final version = await UpdateService.fetchLatest();
      if (!mounted) {
        return;
      }
      if (version == null) {
        return;
      }
      if (!UpdateService.hasUpdate(version)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '当前已是最新版 ${UpdateService.currentVersionName}（Build ${UpdateService.currentBuildNumber}）',
            ),
          ),
        );
        return;
      }
      await _showUpdateDialog(version);
    } catch (_) {
      // Version checks are opportunistic. Network failures retry inside
      // UpdateService and stay silent if the server is temporarily unreachable.
    } finally {
      if (mounted) {
        setState(() => checkingUpdate = false);
      }
    }
  }

  Future<void> _showUpdateDialog(AppVersion version) async {
    final mustUpdate = UpdateService.mustUpdate(version);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(mustUpdate
            ? '必须更新到 ${version.versionName}'
            : '发现新版本 ${version.versionName}'),
        content: Text(
          version.releaseNotes.isEmpty
              ? '当前版本 ${UpdateService.currentVersionName}（Build ${UpdateService.currentBuildNumber}），官网最新版本 ${version.versionName}（Build ${version.buildNumber}）。'
              : version.releaseNotes,
        ),
        actions: [
          if (!mustUpdate)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('稍后'),
            ),
          FilledButton.icon(
            onPressed: () {
              UpdateService.openDownload(version.downloadUrl);
              Navigator.of(context).pop();
            },
            icon: const Icon(Icons.download),
            label: const Text('下载最新版'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    nicknameFocusNode.dispose();
    nickname.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: GestureDetector(
            onTap: uploadingAvatar ? null : _showAvatarOptions,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                userAvatar(
                  widget.api,
                  {...widget.me, 'avatar_url': avatarUrl},
                  radius: 42,
                ),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    child: uploadingAvatar
                        ? const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(
                            Icons.camera_alt,
                            size: 16,
                            color: Colors.white,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
            controller: nickname,
            focusNode: nicknameFocusNode,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _saveNicknameIfChanged(),
            onTapOutside: (_) {
              nicknameFocusNode.unfocus();
              unawaited(_saveNicknameIfChanged());
            },
            decoration: const InputDecoration(labelText: '昵称')),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout),
            label: const Text('退出登录')),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => PasswordResetPage(
              api: widget.api,
              initialUser: widget.me,
              changePassword: true,
            ),
          )),
          icon: const Icon(Icons.lock_reset),
          label: const Text('修改密码'),
        ),
        if (message != null) Text(message!),
        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 12),
        Text('关于', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.info_outline),
          title: Text('Chat-now'),
          subtitle: Text(
            '轻量 Windows 即时通讯客户端',
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.verified),
          title: Text(checkingUpdate ? '正在检查更新' : '当前版本'),
          subtitle: Text(
            '${UpdateService.currentVersionName}（Build ${UpdateService.currentBuildNumber}）',
          ),
          onTap: _checkForUpdates,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.code),
          title: const Text('GitHub 仓库'),
          subtitle: const Text('fiforz/Chat-now.git'),
          onTap: () => UpdateService.openDownload(
            'https://github.com/fiforz/Chat-now.git',
          ),
        ),
      ],
    );
  }
}

class ForwardMessageDialog extends StatefulWidget {
  const ForwardMessageDialog({super.key, required this.api});

  final ApiClient api;

  @override
  State<ForwardMessageDialog> createState() => _ForwardMessageDialogState();
}

class _ForwardMessageDialogState extends State<ForwardMessageDialog> {
  final search = TextEditingController();
  final friends = <Map<String, dynamic>>[];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    search.addListener(() => setState(() {}));
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.api.friends();
      if (!mounted) {
        return;
      }
      setState(() {
        friends
          ..clear()
          ..addAll(items.map((item) => Map<String, dynamic>.from(item as Map)));
        loading = false;
      });
    } catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        loading = false;
        error = friendlyOperationError(exc);
      });
    }
  }

  List<Map<String, dynamic>> get filteredFriends {
    final keyword = search.text.trim().toLowerCase();
    if (keyword.isEmpty) {
      return friends;
    }
    return friends.where((friend) {
      final haystack = [
        friend['remark'],
        friend['display_name'],
        friend['nickname'],
        friend['username'],
      ].whereType<Object>().join(' ').toLowerCase();
      return haystack.contains(keyword);
    }).toList();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = filteredFriends;
    return AlertDialog(
      title: const Text('转发给好友'),
      content: SizedBox(
        width: 420,
        height: 480,
        child: Column(
          children: [
            TextField(
              controller: search,
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '搜索备注、昵称或用户名',
              ),
            ),
            const SizedBox(height: 12),
            if (loading) const LinearProgressIndicator(),
            if (error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final friend = items[index];
                  return ListTile(
                    leading: userAvatar(widget.api, friend),
                    title: Text(displayName(friend)),
                    subtitle: Text(friend['username'] as String? ?? ''),
                    onTap: () => Navigator.of(context).pop(friend),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    );
  }
}

class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.api,
    required this.title,
    this.conversationId,
    this.receiverId,
  });

  final ApiClient api;
  final String title;
  final int? conversationId;
  final int? receiverId;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final input = TextEditingController();
  final inputFocusNode = FocusNode();
  final scrollController = ScrollController();
  final messages = <Map<String, dynamic>>[];
  final Map<int, AttachmentProgress> attachmentProgress =
      <int, AttachmentProgress>{};
  RealtimeClient? realtime;
  StreamSubscription<Map<String, dynamic>>? subscription;
  StreamSubscription<Object>? realtimeErrorSubscription;
  Timer? resendTimer;
  final Set<String> retryingClientIds = <String>{};
  int? conversationId;
  bool loading = true;
  int activeSends = 0;
  String? pendingAttachmentPath;
  String? error;
  String? realtimeWarning;

  bool get sending => activeSends > 0;

  @override
  void initState() {
    super.initState();
    conversationId = widget.conversationId;
    _bootstrap();
    resendTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_retryQueuedMessages()),
    );
  }

  Future<void> _bootstrap() async {
    await _loadCachedConversation();
    await _loadCachedMessages();
    await _loadHistory();
    _connectRealtime();
  }

  Future<void> _loadCachedConversation() async {
    if (conversationId != null || widget.receiverId == null) {
      return;
    }
    final cached = await AppCache.loadConversations(widget.api.currentUserId);
    for (final conversation in cached) {
      final members = List<dynamic>.from(conversation['members'] as List);
      if (members.any((member) => (member as Map)['id'] == widget.receiverId)) {
        conversationId = conversation['id'] as int;
        return;
      }
    }
  }

  Future<void> _loadCachedMessages() async {
    final cached = await AppCache.loadMessages(
      widget.api.currentUserId,
      conversationId,
    );
    if (!mounted || cached.isEmpty) {
      return;
    }
    for (final message in cached) {
      if (message['status'] == '发送中') {
        message['status'] = '待发送';
      }
    }
    setState(() {
      messages
        ..clear()
        ..addAll(cached);
      loading = false;
    });
    _scrollToLatest(animated: false);
    unawaited(_cacheAttachments(messages));
    unawaited(_retryQueuedMessages());
  }

  Future<void> _loadHistory() async {
    try {
      if (conversationId == null && widget.receiverId != null) {
        final conversations = await widget.api.conversations();
        final conversationMaps = conversations
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        await AppCache.saveConversations(
          widget.api.currentUserId,
          conversationMaps,
        );
        for (final item in conversations) {
          final conversation = Map<String, dynamic>.from(item as Map);
          final members = List<dynamic>.from(conversation['members'] as List);
          if (members
              .any((member) => (member as Map)['id'] == widget.receiverId)) {
            conversationId = conversation['id'] as int;
            break;
          }
        }
      }
      if (conversationId != null) {
        final history = await widget.api.messages(conversationId!);
        final next = history
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        await AppCache.saveMessages(
          widget.api.currentUserId,
          conversationId,
          next,
        );
        messages
          ..clear()
          ..addAll(next);
        unawaited(_cacheAttachments(messages));
        await _markReadFromMessages();
      }
      if (!mounted) {
        return;
      }
      setState(() {
        loading = false;
        error = null;
      });
      _scrollToLatest(animated: false);
    } catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        loading = false;
        error = messages.isEmpty
            ? '加载聊天失败：${_friendlyError(exc)}'
            : '刷新聊天失败：${_friendlyError(exc)}，正在显示本地历史';
      });
    }
  }

  void _connectRealtime() {
    realtime = RealtimeClient(widget.api);
    subscription = realtime!.events.listen(_handleRealtime);
    realtimeErrorSubscription = realtime!.errors.listen((_) {
      if (!mounted) {
        return;
      }
      setState(() => realtimeWarning = '实时连接不稳定，正在重试；消息仍会通过普通接口发送。');
    });
    realtime!.connect();
  }

  String _friendlyError(Object exc) {
    final text = friendlyOperationError(exc);
    return switch (text) {
      'Users are not friends' => '你们还不是好友，请先添加并接受好友申请',
      _ => text,
    };
  }

  bool _isRetryableSendError(Object exc) {
    final text = exc.toString();
    return text.contains('HandshakeException') ||
        text.contains('SocketException') ||
        text.contains('TimeoutException') ||
        text.contains('Connection closed') ||
        text.contains('Connection reset') ||
        text.contains('Failed host lookup');
  }

  void _handleRealtime(Map<String, dynamic> event) {
    if (event['type'] == 'conversation_deleted') {
      final eventConversationId = event['conversation_id'];
      if (eventConversationId != conversationId) {
        return;
      }
      setState(() {
        messages.clear();
        error = '这段聊天记录已从云端删除';
      });
      unawaited(AppCache.deleteConversation(
        widget.api.currentUserId,
        conversationId,
      ));
      return;
    }

    if (event['type'] == 'friend_deleted' &&
        event['friend_id'] == widget.receiverId) {
      setState(() => error = '好友关系已删除，无法继续发送消息');
      return;
    }

    if (event['type'] == 'messages_read') {
      final eventConversationId = event['conversation_id'];
      if (eventConversationId != conversationId) {
        return;
      }
      final ids = (event['message_ids'] as List? ?? const [])
          .map((item) => item is int ? item : int.tryParse('$item'))
          .whereType<int>()
          .toSet();
      if (ids.isEmpty) {
        return;
      }
      setState(() {
        for (final message in messages) {
          if (ids.contains(message['id'])) {
            message['read_at'] = event['read_at'];
          }
        }
      });
      unawaited(_saveCurrentMessages());
      return;
    }

    if (event['type'] != 'message' &&
        event['type'] != 'message_ack' &&
        event['type'] != 'message_recalled') {
      return;
    }
    final message = Map<String, dynamic>.from(event['message'] as Map);
    conversationId ??= message['conversation_id'] as int;
    if (message['conversation_id'] == conversationId) {
      setState(() {
        realtimeWarning = null;
        _upsertMessage(message);
      });
      _scrollToLatest();
      unawaited(AppCache.saveMessages(
        widget.api.currentUserId,
        conversationId,
        messages,
      ));
      unawaited(_cacheAttachmentForMessage(message));
      unawaited(_markReadFromMessages());
    }
  }

  void _upsertMessage(Map<String, dynamic> message) {
    final id = message['id'];
    if (id != null) {
      final index = messages.indexWhere((item) => item['id'] == id);
      if (index >= 0) {
        messages[index] = message;
        return;
      }
    }
    final clientMessageId = message['client_message_id'];
    if (clientMessageId != null) {
      final index = messages.indexWhere(
        (item) => item['client_message_id'] == clientMessageId,
      );
      if (index >= 0) {
        messages[index] = message;
        return;
      }
    }
    messages.add(message);
  }

  void _scrollToLatest({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scrollController.hasClients) {
        return;
      }
      final target = scrollController.position.maxScrollExtent;
      if (animated) {
        unawaited(scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        ));
      } else {
        scrollController.jumpTo(target);
      }
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (!mounted || !scrollController.hasClients) {
          return;
        }
        scrollController.jumpTo(scrollController.position.maxScrollExtent);
      });
    });
  }

  Future<void> _saveCurrentMessages() {
    return AppCache.saveMessages(
      widget.api.currentUserId,
      conversationId,
      messages,
    );
  }

  Future<void> _cacheAttachments(Iterable<Map<String, dynamic>> items) async {
    for (final message in items) {
      await _cacheAttachmentForMessage(message);
    }
  }

  Future<void> _cacheAttachmentForMessage(Map<String, dynamic> message) async {
    final attachment = attachmentFrom(message);
    if (attachment == null || attachment['deleted_at'] != null) {
      return;
    }
    try {
      final existing = await AttachmentCache.existingPath(attachment);
      final path =
          existing ?? await AttachmentCache.download(widget.api, attachment);
      if (path == null || !mounted) {
        return;
      }
      setState(() {
        message['local_path'] = path;
        _upsertMessage(message);
      });
      await _saveCurrentMessages();
    } catch (_) {
      // The file may have expired or the network may be temporarily unavailable.
      // The user can still retry by opening the attachment.
    }
  }

  int? _latestMessageId() {
    var latest = 0;
    for (final message in messages) {
      final raw = message['id'];
      final id = raw is int ? raw : int.tryParse('${raw ?? ''}');
      if (id != null && id > latest) {
        latest = id;
      }
    }
    return latest == 0 ? null : latest;
  }

  Future<void> _markReadFromMessages() async {
    await AppCache.markConversationRead(
      widget.api.currentUserId,
      conversationId,
      _latestMessageId(),
    );
    final id = conversationId;
    if (id == null) {
      return;
    }
    try {
      final updated = await widget.api.markConversationRead(id);
      if (!mounted || updated.isEmpty) {
        return;
      }
      setState(() {
        for (final raw in updated) {
          _upsertMessage(Map<String, dynamic>.from(raw as Map));
        }
      });
      await _saveCurrentMessages();
    } catch (_) {
      // Local read markers still prevent repeated unread badges; server read
      // receipts will retry when history is refreshed.
    }
  }

  String _newClientMessageId() {
    return [
      'chat-now',
      widget.api.currentUserId ?? 0,
      DateTime.now().microsecondsSinceEpoch,
    ].join('-');
  }

  Map<String, dynamic> _localMessage(String text, String clientMessageId) {
    return <String, dynamic>{
      'conversation_id': conversationId,
      'sender_id': widget.api.currentUserId,
      'content': text,
      'message_type': 'text',
      'status': '发送中',
      'client_message_id': clientMessageId,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };
  }

  Map<String, dynamic> _localAttachmentMessage({
    required Map<String, dynamic> attachment,
    required String clientMessageId,
    required String? localPath,
  }) {
    final content = attachment['original_name'] as String? ?? '附件';
    return <String, dynamic>{
      'conversation_id': conversationId,
      'sender_id': widget.api.currentUserId,
      'attachment_id': attachment['id'],
      'content': content,
      'message_type': attachment['file_type'] ?? 'file',
      'status': '发送中',
      'client_message_id': clientMessageId,
      'attachment': attachment,
      if (localPath != null) 'local_path': localPath,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };
  }

  void _beginSend() {
    if (!mounted) {
      return;
    }
    setState(() => activeSends++);
  }

  void _endSend() {
    if (!mounted) {
      return;
    }
    setState(() {
      if (activeSends > 0) {
        activeSends--;
      }
    });
    inputFocusNode.requestFocus();
  }

  void _setPendingAttachment(String path) {
    setState(() {
      pendingAttachmentPath = path;
      error = null;
    });
    inputFocusNode.requestFocus();
  }

  Future<void> _send() async {
    final pendingPath = pendingAttachmentPath;
    if (pendingPath != null) {
      setState(() => pendingAttachmentPath = null);
      inputFocusNode.requestFocus();
      unawaited(_sendAttachmentPath(pendingPath));
      return;
    }

    final text = input.text.trim();
    if (text.isEmpty) {
      return;
    }
    input.clear();
    final clientMessageId = _newClientMessageId();
    final localMessage = _localMessage(text, clientMessageId);
    setState(() {
      error = null;
      _upsertMessage(localMessage);
    });
    _beginSend();
    _scrollToLatest();
    inputFocusNode.requestFocus();
    unawaited(_saveCurrentMessages());
    unawaited(
      _sendQueuedMessage(localMessage, showSnackBar: true)
          .whenComplete(_endSend),
    );
  }

  Future<void> _pickAttachment({required bool imagesOnly}) async {
    final path = await WindowsFilePicker.pickFile(imagesOnly: imagesOnly);
    if (path == null) {
      return;
    }
    _setPendingAttachment(path);
  }

  Future<void> _pasteAttachmentFromClipboard() async {
    final path = await WindowsFilePicker.attachmentPathFromClipboard();
    if (path == null) {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text;
      if (text != null && text.isNotEmpty) {
        final selection = input.selection;
        final start = selection.start < 0 ? input.text.length : selection.start;
        final end = selection.end < 0 ? input.text.length : selection.end;
        input.text = input.text.replaceRange(start, end, text);
        input.selection = TextSelection.collapsed(offset: start + text.length);
      }
      inputFocusNode.requestFocus();
      return;
    }
    _setPendingAttachment(path);
  }

  Future<void> _sendAttachmentPath(String path) async {
    setState(() {
      error = null;
    });
    _beginSend();
    inputFocusNode.requestFocus();
    try {
      final fileName = fileNameFromPath(path);
      final attachment = await widget.api.reuseMessageFile(fileName) ??
          await widget.api.uploadMessageFile(path);
      final localPath = await AttachmentCache.copyFromLocal(attachment, path);
      final clientMessageId = _newClientMessageId();
      final localMessage = _localAttachmentMessage(
        attachment: attachment,
        clientMessageId: clientMessageId,
        localPath: localPath,
      );
      if (!mounted) {
        return;
      }
      setState(() => _upsertMessage(localMessage));
      _scrollToLatest();
      unawaited(_saveCurrentMessages());
      await _sendQueuedMessage(localMessage, showSnackBar: true);
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('上传附件失败：${_friendlyError(exc)}')),
      );
    } finally {
      _endSend();
    }
  }

  Future<Map<String, dynamic>?> _findServerMessage(
    String clientMessageId,
  ) async {
    if (conversationId == null && widget.receiverId != null) {
      final conversations = await widget.api.conversations();
      for (final item in conversations) {
        final conversation = Map<String, dynamic>.from(item as Map);
        final members = List<dynamic>.from(conversation['members'] as List);
        if (members
            .any((member) => (member as Map)['id'] == widget.receiverId)) {
          conversationId = conversation['id'] as int;
          break;
        }
      }
    }
    if (conversationId == null) {
      return null;
    }
    final history = await widget.api.messages(conversationId!);
    for (final item in history) {
      final message = Map<String, dynamic>.from(item as Map);
      if (message['client_message_id'] == clientMessageId) {
        return message;
      }
    }
    return null;
  }

  Future<void> _sendQueuedMessage(
    Map<String, dynamic> localMessage, {
    required bool showSnackBar,
  }) async {
    final clientMessageId = localMessage['client_message_id'] as String?;
    if (clientMessageId == null ||
        retryingClientIds.contains(clientMessageId)) {
      return;
    }
    retryingClientIds.add(clientMessageId);
    try {
      if (localMessage['status'] == '待发送') {
        final recovered = await _findServerMessage(clientMessageId);
        if (recovered != null) {
          conversationId ??= recovered['conversation_id'] as int;
          if (!mounted) {
            return;
          }
          setState(() {
            error = null;
            _upsertMessage(recovered);
          });
          _scrollToLatest();
          await _saveCurrentMessages();
          unawaited(_refreshConversationCache());
          return;
        }
      }

      final content = localMessage['content'] as String;
      final message = await widget.api.sendMessage(
          conversationId: conversationId,
          receiverId: widget.receiverId,
          content: content,
          messageType: localMessage['message_type'] as String? ?? 'text',
          attachmentId: localMessage['attachment_id'] as int?,
          clientMessageId: clientMessageId);
      if (localMessage['local_path'] != null && message['attachment'] != null) {
        message['local_path'] = localMessage['local_path'];
      }
      conversationId ??= message['conversation_id'] as int;
      if (!mounted) {
        return;
      }
      setState(() {
        error = null;
        _upsertMessage(message);
      });
      _scrollToLatest();
      await _saveCurrentMessages();
      unawaited(_cacheAttachmentForMessage(message));
      unawaited(_refreshConversationCache());
      unawaited(_markReadFromMessages());
    } catch (exc) {
      if (!mounted) {
        return;
      }
      final retryable = _isRetryableSendError(exc);
      setState(() {
        localMessage['status'] = retryable ? '待发送' : '发送失败';
        _upsertMessage(localMessage);
        error = retryable
            ? '发送暂时失败：${_friendlyError(exc)}。已加入待发送，会自动重试。'
            : '发送失败：${_friendlyError(exc)}';
      });
      unawaited(_saveCurrentMessages());
      if (showSnackBar && retryable) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('网络不稳定，消息已加入待发送队列')),
        );
      } else if (showSnackBar) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('发送失败：${_friendlyError(exc)}')),
        );
      }
    } finally {
      retryingClientIds.remove(clientMessageId);
    }
  }

  Future<void> _retryQueuedMessages() async {
    final queued = messages
        .where((message) => message['status'] == '待发送')
        .map((message) => Map<String, dynamic>.from(message))
        .toList();
    for (final message in queued) {
      await _sendQueuedMessage(message, showSnackBar: false);
    }
  }

  Future<void> _refreshConversationCache() async {
    try {
      final conversations = await widget.api.conversations();
      final next = conversations
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      await AppCache.saveConversations(widget.api.currentUserId, next);
    } catch (_) {
      // Message history is already cached. The conversations tab will retry.
    }
  }

  int? _attachmentId(Map<String, dynamic> message) {
    final attachment = attachmentFrom(message);
    final raw = attachment?['id'];
    return raw is int ? raw : int.tryParse('${raw ?? ''}');
  }

  void _setAttachmentProgress(
    int attachmentId,
    int receivedBytes,
    int? totalBytes,
  ) {
    if (!mounted) {
      return;
    }
    setState(() {
      attachmentProgress[attachmentId] =
          AttachmentProgress(receivedBytes, totalBytes);
    });
  }

  Future<String?> _ensureAttachmentLocal(
    Map<String, dynamic> message, {
    bool showErrors = true,
  }) async {
    final attachment = attachmentFrom(message);
    if (attachment == null || attachment['deleted_at'] != null) {
      return null;
    }
    final id = _attachmentId(message);
    try {
      var path = message['local_path'] as String?;
      if (path != null && await File(path).exists()) {
        return path;
      }

      path = await AttachmentCache.download(
        widget.api,
        attachment,
        onProgress: id == null
            ? null
            : (received, total) => _setAttachmentProgress(id, received, total),
      );
      if (path != null && mounted) {
        setState(() {
          message['local_path'] = path;
          if (id != null) {
            attachmentProgress.remove(id);
          }
          _upsertMessage(message);
        });
        unawaited(_saveCurrentMessages());
      }
      return path;
    } catch (exc) {
      if (id != null && mounted) {
        setState(() => attachmentProgress.remove(id));
      }
      if (showErrors && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('下载附件失败：${_friendlyError(exc)}')),
        );
      }
      return null;
    }
  }

  Future<void> _openLocalPath(String path) async {
    if (Platform.isWindows) {
      await Process.start('cmd', ['/c', 'start', '', path]);
    } else {
      await Process.start('xdg-open', [path]);
    }
  }

  Future<void> _openAttachment(Map<String, dynamic> message) async {
    final attachment = attachmentFrom(message);
    if (attachment == null || attachment['deleted_at'] != null) {
      return;
    }
    try {
      final path = await _ensureAttachmentLocal(message);
      if (path == null) {
        return;
      }
      await _openLocalPath(path);
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('打开附件失败：${_friendlyError(exc)}')),
      );
    }
  }

  Future<void> _saveAttachmentAs(Map<String, dynamic> message) async {
    final attachment = attachmentFrom(message);
    if (attachment == null) {
      return;
    }
    final name = attachment['original_name'] as String? ?? '附件';
    final isImage = attachment['file_type'] == 'image';
    final source = await _ensureAttachmentLocal(message);
    if (source == null) {
      return;
    }
    final target = await WindowsFilePicker.saveFile(
      suggestedName: name,
      imagesOnly: isImage,
    );
    if (target == null) {
      return;
    }
    try {
      await File(source).copy(target);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('文件已保存')),
      );
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('另存为失败：${_friendlyError(exc)}')),
      );
    }
  }

  Future<void> _copyImage(Map<String, dynamic> message) async {
    final path = await _ensureAttachmentLocal(message);
    if (path == null) {
      return;
    }
    final ok = await WindowsFilePicker.copyImageToClipboard(path);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? '图片已复制到剪贴板' : '复制图片失败')),
    );
  }

  Future<void> _showImageViewer(Map<String, dynamic> message) async {
    final path = await _ensureAttachmentLocal(message);
    if (path == null || !mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: SizedBox(
          width: 760,
          height: 620,
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: InteractiveViewer(
                    child: Image.file(File(path), fit: BoxFit.contain),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: () => _copyImage(message),
                      icon: const Icon(Icons.copy),
                      label: const Text('复制图片'),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: () => _saveAttachmentAs(message),
                      icon: const Icon(Icons.save_alt),
                      label: const Text('另存为'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _canRecall(Map<String, dynamic> message) {
    if (message['sender_id'] != widget.api.currentUserId ||
        message['status'] == 'recalled' ||
        message['id'] == null) {
      return false;
    }
    final createdAt = parseServerTime(message['created_at']);
    if (createdAt == null) {
      return false;
    }
    return DateTime.now().difference(createdAt) <= const Duration(minutes: 2);
  }

  Future<void> _recallMessage(Map<String, dynamic> message) async {
    final rawId = message['id'];
    final id = rawId is int ? rawId : int.tryParse('${rawId ?? ''}');
    if (id == null) {
      return;
    }
    try {
      final recalled = await widget.api.recallMessage(id);
      if (!mounted) {
        return;
      }
      setState(() => _upsertMessage(recalled));
      await _saveCurrentMessages();
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('撤回失败：${_friendlyError(exc)}')),
      );
    }
  }

  Future<void> _forwardMessage(Map<String, dynamic> message) async {
    final friend = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => ForwardMessageDialog(api: widget.api),
    );
    if (friend == null) {
      return;
    }
    try {
      final attachment = attachmentFrom(message);
      final clientMessageId = _newClientMessageId();
      if (attachment != null) {
        final content = (attachment['original_name'] as String?) ??
            (message['content'] as String?) ??
            '附件';
        await widget.api.sendMessage(
          receiverId: friend['id'] as int,
          content: content,
          messageType: attachment['file_type'] as String? ?? 'file',
          attachmentId: attachment['id'] as int?,
          clientMessageId: clientMessageId,
        );
      } else {
        await widget.api.sendMessage(
          receiverId: friend['id'] as int,
          content: message['content'] as String? ?? '',
          clientMessageId: clientMessageId,
        );
      }
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已转发给 ${displayName(friend)}')),
      );
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('转发失败：${_friendlyError(exc)}')),
      );
    }
  }

  Future<void> _showAttachmentMenu(
    Map<String, dynamic> message,
    Offset position,
  ) async {
    final attachment = attachmentFrom(message);
    final isImage = attachment?['file_type'] == 'image';
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: [
        if (attachment != null)
          PopupMenuItem(
            value: isImage ? 'view' : 'open',
            child: Text(isImage ? '查看图片' : '打开文件'),
          ),
        if (attachment != null)
          const PopupMenuItem(value: 'save', child: Text('另存为')),
        if (isImage) const PopupMenuItem(value: 'copy', child: Text('复制图片')),
        const PopupMenuItem(value: 'forward', child: Text('转发')),
        if (_canRecall(message))
          const PopupMenuItem(value: 'recall', child: Text('撤回')),
      ],
    );
    if (selected == 'view') {
      await _showImageViewer(message);
    } else if (selected == 'open') {
      await _openAttachment(message);
    } else if (selected == 'save') {
      await _saveAttachmentAs(message);
    } else if (selected == 'copy') {
      await _copyImage(message);
    } else if (selected == 'forward') {
      await _forwardMessage(message);
    } else if (selected == 'recall') {
      await _recallMessage(message);
    }
  }

  Widget _buildMessageContent(Map<String, dynamic> message) {
    if (message['status'] == 'recalled' ||
        message['message_type'] == 'recalled') {
      return Text(
        message['sender_id'] == widget.api.currentUserId
            ? '你撤回了一条消息'
            : '对方撤回了一条消息',
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    final attachment = attachmentFrom(message);
    if (attachment == null) {
      return Text(message['content'] as String? ?? '');
    }

    final expired = attachment['deleted_at'] != null;
    final name = attachment['original_name'] as String? ?? '附件';
    final localPath = message['local_path'] as String?;
    final isImage = attachment['file_type'] == 'image';
    final progress = _attachmentId(message) == null
        ? null
        : attachmentProgress[_attachmentId(message)];

    if (expired) {
      return Text('$name\n文件已过期，服务器已删除，无法再次下载');
    }

    if (isImage) {
      return GestureDetector(
        onTap: () => _showImageViewer(message),
        onSecondaryTapDown: (details) =>
            _showAttachmentMenu(message, details.globalPosition),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (localPath != null && File(localPath).existsSync())
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.file(
                  File(localPath),
                  width: 240,
                  fit: BoxFit.contain,
                ),
              )
            else if (progress != null) ...[
              SizedBox(
                width: 240,
                child: LinearProgressIndicator(value: progress.value),
              ),
              const SizedBox(height: 6),
              Text(
                '正在下载图片 ${progress.label}',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ] else
              const Text('图片未缓存，点击下载查看'),
            const SizedBox(height: 8),
            Text(name, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      );
    }

    return InkWell(
      onTap: () => _openAttachment(message),
      onSecondaryTapDown: (details) =>
          _showAttachmentMenu(message, details.globalPosition),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.insert_drive_file),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, overflow: TextOverflow.ellipsis),
                if (progress != null) ...[
                  const SizedBox(height: 4),
                  LinearProgressIndicator(value: progress.value),
                  const SizedBox(height: 4),
                  Text(
                    '正在下载 ${progress.label}',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ] else
                  Text(
                    localPath == null ? '点击下载并打开' : '已缓存，点击打开',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _messageStatusLabel(Map<String, dynamic> message) {
    if (message['status'] == 'recalled') {
      return '已撤回';
    }
    if (message['status'] == '待发送') {
      return '待发送';
    }
    if (message['status'] == '发送中') {
      return '发送中';
    }
    if (message['status'] == '发送失败') {
      return '发送失败';
    }
    if (message['sender_id'] == widget.api.currentUserId &&
        message['read_at'] != null) {
      return '已读';
    }
    if (message['sender_id'] == widget.api.currentUserId &&
        message['delivered_at'] != null) {
      return '已送达';
    }
    return message['sender_id'] == widget.api.currentUserId ? '已发送' : '';
  }

  Widget _messageFooter(Map<String, dynamic> message) {
    final time = formatMessageTime(message['created_at']);
    final status = _messageStatusLabel(message);
    final label = [time, status].where((part) => part.isNotEmpty).join(' · ');
    if (label.isEmpty) {
      return const SizedBox.shrink();
    }
    return Text(label, style: Theme.of(context).textTheme.labelSmall);
  }

  Future<void> _showInputMenu(Offset position) async {
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: const [
        PopupMenuItem(value: 'paste', child: Text('粘贴')),
        PopupMenuItem(value: 'send', child: Text('发送')),
      ],
    );
    if (selected == 'paste') {
      await _pasteAttachmentFromClipboard();
    } else if (selected == 'send') {
      await _send();
    }
  }

  Future<void> _deleteCurrentConversation() async {
    final id = conversationId;
    if (id == null) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除聊天记录'),
        content: Text('将永久删除与 ${widget.title} 的云端聊天记录，删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    try {
      await widget.api.deleteConversation(id);
      await AppCache.deleteConversation(widget.api.currentUserId, id);
      if (!mounted) {
        return;
      }
      setState(() {
        messages.clear();
        error = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('聊天记录已从云端删除')),
      );
      Navigator.of(context).maybePop();
    } catch (exc) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除聊天失败：${_friendlyError(exc)}')),
      );
    }
  }

  Widget _pendingAttachmentBar() {
    final path = pendingAttachmentPath;
    if (path == null) {
      return const SizedBox.shrink();
    }
    final name = fileNameFromPath(path);
    final isImage =
        RegExp(r'\.(png|jpg|jpeg|gif|webp|bmp)$', caseSensitive: false)
            .hasMatch(path);
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(isImage ? Icons.image : Icons.insert_drive_file),
          const SizedBox(width: 8),
          Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
          IconButton(
            tooltip: '移除',
            onPressed: () => setState(() => pendingAttachmentPath = null),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    resendTimer?.cancel();
    subscription?.cancel();
    realtimeErrorSubscription?.cancel();
    realtime?.dispose();
    scrollController.dispose();
    inputFocusNode.dispose();
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: '删除聊天记录',
            onPressed:
                conversationId == null ? null : _deleteCurrentConversation,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: Column(
        children: [
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (realtimeWarning != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(realtimeWarning!,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.primary)),
            ),
          Expanded(
            child: ListView.builder(
              controller: scrollController,
              padding: const EdgeInsets.all(12),
              itemCount: messages.length,
              itemBuilder: (context, index) {
                final message = messages[index];
                final mine = message['sender_id'] == widget.api.currentUserId;
                return Align(
                  alignment:
                      mine ? Alignment.centerRight : Alignment.centerLeft,
                  child: GestureDetector(
                    onSecondaryTapDown: (details) =>
                        _showAttachmentMenu(message, details.globalPosition),
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 320),
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: mine
                            ? Theme.of(context).colorScheme.primaryContainer
                            : Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildMessageContent(message),
                          const SizedBox(height: 4),
                          _messageFooter(message),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          _pendingAttachmentBar(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '发送图片',
                    onPressed: () => _pickAttachment(imagesOnly: true),
                    icon: const Icon(Icons.image),
                  ),
                  IconButton(
                    tooltip: '发送文件',
                    onPressed: () => _pickAttachment(imagesOnly: false),
                    icon: const Icon(Icons.attach_file),
                  ),
                  Expanded(
                    child: CallbackShortcuts(
                      bindings: {
                        const SingleActivator(
                          LogicalKeyboardKey.keyV,
                          control: true,
                        ): () => unawaited(_pasteAttachmentFromClipboard()),
                      },
                      child: Focus(
                        child: GestureDetector(
                          onSecondaryTapDown: (details) =>
                              _showInputMenu(details.globalPosition),
                          child: TextField(
                            controller: input,
                            focusNode: inputFocusNode,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _send(),
                            decoration: const InputDecoration(hintText: '输入消息'),
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                      tooltip: '发送',
                      onPressed: _send,
                      icon: sending
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
