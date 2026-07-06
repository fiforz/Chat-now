import 'dart:convert';
import 'dart:io';

class AppCache {
  static Future<void> _writeQueue = Future<void>.value();

  static Future<Directory> _directory() async {
    final appData = Platform.environment['APPDATA'];
    final baseDir = appData == null || appData.isEmpty
        ? Directory(
            '${Directory.current.path}${Platform.pathSeparator}.chat_now')
        : Directory('$appData${Platform.pathSeparator}Chat-now');
    if (!await baseDir.exists()) {
      await baseDir.create(recursive: true);
    }
    return baseDir;
  }

  static Future<File?> _file(int? userId) async {
    if (userId == null) {
      return null;
    }
    final dir = await _directory();
    return File('${dir.path}${Platform.pathSeparator}cache_user_$userId.json');
  }

  static Future<Map<String, dynamic>> _read(int? userId) async {
    final file = await _file(userId);
    if (file == null || !await file.exists()) {
      return <String, dynamic>{};
    }
    try {
      final data = jsonDecode(await file.readAsString());
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static Future<void> _write(int? userId, Map<String, dynamic> data) async {
    final file = await _file(userId);
    if (file == null) {
      return;
    }
    await file.writeAsString(jsonEncode(data));
  }

  static Future<void> _update(
    int? userId,
    void Function(Map<String, dynamic> data) update,
  ) async {
    if (userId == null) {
      return;
    }
    final operation = _writeQueue.then((_) async {
      final data = await _read(userId);
      update(data);
      await _write(userId, data);
    });
    _writeQueue = operation.catchError((_) {});
    await operation;
  }

  static Future<List<Map<String, dynamic>>> loadFriends(int? userId) async {
    final data = await _read(userId);
    final items = data['friends'];
    if (items is! List) {
      return <Map<String, dynamic>>[];
    }
    return items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  static Future<void> saveFriends(
    int? userId,
    List<Map<String, dynamic>> friends,
  ) async {
    await _update(userId, (data) => data['friends'] = friends);
  }

  static Future<List<Map<String, dynamic>>> loadFriendRequests(
    int? userId,
  ) async {
    final data = await _read(userId);
    final items = data['friendRequests'];
    if (items is! List) {
      return <Map<String, dynamic>>[];
    }
    return items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  static Future<void> saveFriendRequests(
    int? userId,
    List<Map<String, dynamic>> requests,
  ) async {
    await _update(userId, (data) => data['friendRequests'] = requests);
  }

  static Future<List<Map<String, dynamic>>> loadConversations(
    int? userId,
  ) async {
    final data = await _read(userId);
    final items = data['conversations'];
    if (items is! List) {
      return <Map<String, dynamic>>[];
    }
    return items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  static Future<void> saveConversations(
    int? userId,
    List<Map<String, dynamic>> conversations,
  ) async {
    await _update(userId, (data) => data['conversations'] = conversations);
  }

  static Future<List<Map<String, dynamic>>> loadMessages(
    int? userId,
    int? conversationId,
  ) async {
    if (conversationId == null) {
      return <Map<String, dynamic>>[];
    }
    final data = await _read(userId);
    final messageMap = data['messages'];
    if (messageMap is! Map) {
      return <Map<String, dynamic>>[];
    }
    final items = messageMap['$conversationId'];
    if (items is! List) {
      return <Map<String, dynamic>>[];
    }
    return items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  static Future<void> saveMessages(
    int? userId,
    int? conversationId,
    List<Map<String, dynamic>> messages,
  ) async {
    if (conversationId == null) {
      return;
    }
    await _update(userId, (data) {
      final existing = data['messages'];
      final messageMap =
          existing is Map<String, dynamic> ? existing : <String, dynamic>{};
      messageMap['$conversationId'] = messages;
      data['messages'] = messageMap;
    });
  }

  static Future<void> deleteConversation(
    int? userId,
    int? conversationId,
  ) async {
    if (conversationId == null) {
      return;
    }
    await _update(userId, (data) {
      final existingMessages = data['messages'];
      if (existingMessages is Map<String, dynamic>) {
        existingMessages.remove('$conversationId');
        data['messages'] = existingMessages;
      }
      final existingConversations = data['conversations'];
      if (existingConversations is List) {
        data['conversations'] = existingConversations
            .where(
                (item) => item is! Map || '${item['id']}' != '$conversationId')
            .toList();
      }
      final existingMarkers = data['readMarkers'];
      if (existingMarkers is Map<String, dynamic>) {
        existingMarkers.remove('$conversationId');
        data['readMarkers'] = existingMarkers;
      }
    });
  }

  static Future<Map<int, int>> loadReadMarkers(int? userId) async {
    final data = await _read(userId);
    final rawMarkers = data['readMarkers'];
    if (rawMarkers is! Map) {
      return <int, int>{};
    }

    final markers = <int, int>{};
    for (final entry in rawMarkers.entries) {
      final conversationId = int.tryParse('${entry.key}');
      final messageId = entry.value is int
          ? entry.value as int
          : int.tryParse('${entry.value}');
      if (conversationId != null && messageId != null) {
        markers[conversationId] = messageId;
      }
    }
    return markers;
  }

  static Future<void> markConversationRead(
    int? userId,
    int? conversationId,
    int? messageId,
  ) async {
    if (conversationId == null || messageId == null) {
      return;
    }
    await _update(userId, (data) {
      final existing = data['readMarkers'];
      final markers =
          existing is Map<String, dynamic> ? existing : <String, dynamic>{};
      final current = markers['$conversationId'];
      final currentId =
          current is int ? current : int.tryParse('${current ?? 0}') ?? 0;
      if (messageId > currentId) {
        markers['$conversationId'] = messageId;
        data['readMarkers'] = markers;
      }
    });
  }
}
