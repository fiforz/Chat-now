import 'dart:convert';
import 'dart:io';

class SessionData {
  SessionData({this.token});

  final String? token;
}

class SessionStore {
  static const _fileName = 'session.json';

  static File get _sessionFile {
    final appData = Platform.environment['APPDATA'];
    final baseDir = appData == null || appData.isEmpty
        ? Directory(
            '${Directory.current.path}${Platform.pathSeparator}.chat_now')
        : Directory('$appData${Platform.pathSeparator}Chat-now');
    if (!baseDir.existsSync()) {
      baseDir.createSync(recursive: true);
    }
    return File('${baseDir.path}${Platform.pathSeparator}$_fileName');
  }

  static Future<SessionData> load() async {
    final file = _sessionFile;
    if (!await file.exists()) {
      return SessionData();
    }
    try {
      final data =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return SessionData(token: data['token'] as String?);
    } catch (_) {
      await file.delete();
      return SessionData();
    }
  }

  static Future<void> save({required String token}) async {
    await _sessionFile.writeAsString(jsonEncode({'token': token}));
  }

  static Future<void> clearToken() async {
    final file = _sessionFile;
    if (await file.exists()) {
      await file.delete();
    }
  }
}
