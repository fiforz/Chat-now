import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'app_environment.dart';

typedef DownloadProgress = void Function(int receivedBytes, int? totalBytes);

class ApiClient {
  ApiClient({String baseUrl = AppEnvironment.prodApiBaseUrl})
      : _baseUrl = _trim(baseUrl);

  String _baseUrl;
  String? token;
  int? currentUserId;

  String get baseUrl => _baseUrl;

  set baseUrl(String value) {
    _baseUrl = _trim(value);
  }

  static String _trim(String value) =>
      value.trim().replaceAll(RegExp(r'/+$'), '');

  Uri uri(String path, [Map<String, String>? query]) {
    return Uri.parse('$_baseUrl$path').replace(queryParameters: query);
  }

  Uri absoluteUri(String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return Uri.parse(url);
    }
    if (url.startsWith('/')) {
      return Uri.parse('$_baseUrl$url');
    }
    return Uri.parse('$_baseUrl/$url');
  }

  Uri websocketUri() {
    return Uri.parse(AppEnvironment.wsBaseUrl)
        .replace(queryParameters: {'token': token ?? ''});
  }

  Map<String, String> get headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Map<String, String> get authHeaders => {
        if (token != null) 'Authorization': 'Bearer $token',
      };

  bool _isTransientNetworkError(Object error) {
    final text = error.toString();
    return error is TimeoutException ||
        text.contains('HandshakeException') ||
        text.contains('SocketException') ||
        text.contains('Connection closed') ||
        text.contains('Connection reset') ||
        text.contains('Failed host lookup');
  }

  Future<http.Response> _requestWithRetry(
    Future<http.Response> Function() request, {
    int attempts = 6,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt < attempts; attempt++) {
      try {
        final response = await request().timeout(const Duration(seconds: 15));
        if ({502, 503, 504}.contains(response.statusCode) &&
            attempt < attempts - 1) {
          await Future<void>.delayed(Duration(seconds: attempt + 1));
          continue;
        }
        return response;
      } catch (error) {
        lastError = error;
        if (!_isTransientNetworkError(error) || attempt == attempts - 1) {
          break;
        }
        await Future<void>.delayed(Duration(seconds: attempt + 1));
      }
    }
    throw lastError ?? Exception('Request failed');
  }

  Future<http.Response> _get(Uri uri) {
    return _requestWithRetry(() => http.get(uri, headers: headers));
  }

  Future<http.Response> _post(Uri uri, Object? body) {
    return _requestWithRetry(
        () => http.post(uri, headers: headers, body: body));
  }

  Future<http.Response> _put(Uri uri, Object? body) {
    return _requestWithRetry(() => http.put(uri, headers: headers, body: body));
  }

  Future<http.StreamedResponse> _multipartWithRetry(
    http.MultipartRequest Function() requestFactory, {
    int attempts = 3,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt < attempts; attempt++) {
      try {
        final response =
            await requestFactory().send().timeout(const Duration(seconds: 60));
        if ({502, 503, 504}.contains(response.statusCode) &&
            attempt < attempts - 1) {
          await Future<void>.delayed(Duration(seconds: attempt + 1));
          continue;
        }
        return response;
      } catch (error) {
        lastError = error;
        if (!_isTransientNetworkError(error) || attempt == attempts - 1) {
          break;
        }
        await Future<void>.delayed(Duration(seconds: attempt + 1));
      }
    }
    throw lastError ?? Exception('Upload failed');
  }

  Future<dynamic> _decodeStreamed(http.StreamedResponse response) async {
    final body = await response.stream.bytesToString();
    final converted = http.Response(body, response.statusCode,
        headers: response.headers, request: response.request);
    return _decode(converted);
  }

  MediaType _contentTypeForPath(String filePath) {
    final lower = filePath.toLowerCase();
    if (lower.endsWith('.png')) {
      return MediaType('image', 'png');
    }
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return MediaType('image', 'jpeg');
    }
    if (lower.endsWith('.gif')) {
      return MediaType('image', 'gif');
    }
    if (lower.endsWith('.webp')) {
      return MediaType('image', 'webp');
    }
    if (lower.endsWith('.bmp')) {
      return MediaType('image', 'bmp');
    }
    if (lower.endsWith('.pdf')) {
      return MediaType('application', 'pdf');
    }
    if (lower.endsWith('.txt')) {
      return MediaType('text', 'plain');
    }
    return MediaType('application', 'octet-stream');
  }

  dynamic _decode(http.Response response) {
    final body = response.body.isEmpty ? null : jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body;
    }
    final detail = body is Map ? body['detail'] : response.body;
    throw Exception(detail ?? 'Request failed: ${response.statusCode}');
  }

  Future<Map<String, dynamic>> register(
    String username,
    String password,
    String nickname,
    String qqNumber,
    String phoneNumber,
  ) async {
    final response = await _post(
      uri('/api/auth/register'),
      jsonEncode(
        {
          'username': username,
          'password': password,
          'nickname': nickname,
          'qq_number': qqNumber,
          'phone_number': phoneNumber,
        },
      ),
    );
    return Map<String, dynamic>.from(_decode(response));
  }

  Future<Map<String, dynamic>> login(String username, String password) async {
    final response = await _post(
      uri('/api/auth/login'),
      jsonEncode({'username': username, 'password': password}),
    );
    return Map<String, dynamic>.from(_decode(response));
  }

  Future<Map<String, dynamic>> me() async {
    final response = await _get(uri('/api/auth/me'));
    return Map<String, dynamic>.from(_decode(response));
  }

  Future<void> resetPassword({
    required String username,
    required String nickname,
    required String qqNumber,
    required String phoneNumber,
    required String newPassword,
  }) async {
    final response = await _post(
      uri('/api/auth/reset-password'),
      jsonEncode({
        'username': username,
        'nickname': nickname,
        'qq_number': qqNumber,
        'phone_number': phoneNumber,
        'new_password': newPassword,
      }),
    );
    _decode(response);
  }

  Future<void> changePassword({
    required String username,
    required String nickname,
    required String qqNumber,
    required String phoneNumber,
    required String newPassword,
  }) async {
    final response = await _post(
      uri('/api/auth/change-password'),
      jsonEncode({
        'username': username,
        'nickname': nickname,
        'qq_number': qqNumber,
        'phone_number': phoneNumber,
        'new_password': newPassword,
      }),
    );
    _decode(response);
  }

  Future<List<dynamic>> searchUsers(String keyword) async {
    final response = await _get(uri('/api/users/search', {'keyword': keyword}));
    return List<dynamic>.from(_decode(response));
  }

  Future<Map<String, dynamic>> updateMe(
      {String? nickname, String? avatarUrl}) async {
    final response = await _put(
      uri('/api/users/me'),
      jsonEncode({'nickname': nickname, 'avatar_url': avatarUrl}),
    );
    return Map<String, dynamic>.from(_decode(response));
  }

  Future<Map<String, dynamic>> uploadAvatar(String filePath) async {
    final response = await _multipartWithRetry(() {
      final request = http.MultipartRequest('POST', uri('/api/uploads/avatar'));
      request.headers.addAll(authHeaders);
      request.files.add(http.MultipartFile.fromBytes(
        'file',
        File(filePath).readAsBytesSync(),
        filename: filePath.split(RegExp(r'[\\/]')).last,
        contentType: _contentTypeForPath(filePath),
      ));
      return request;
    });
    return Map<String, dynamic>.from(await _decodeStreamed(response));
  }

  Future<Map<String, dynamic>> uploadMessageFile(String filePath) async {
    final response = await _multipartWithRetry(() {
      final request =
          http.MultipartRequest('POST', uri('/api/uploads/messages'));
      request.headers.addAll(authHeaders);
      request.files.add(http.MultipartFile.fromBytes(
        'file',
        File(filePath).readAsBytesSync(),
        filename: filePath.split(RegExp(r'[\\/]')).last,
        contentType: _contentTypeForPath(filePath),
      ));
      return request;
    });
    return Map<String, dynamic>.from(await _decodeStreamed(response));
  }

  Future<Map<String, dynamic>?> reuseMessageFile(String fileName) async {
    final response = await _post(
      uri('/api/uploads/messages/reuse'),
      jsonEncode({'filename': fileName}),
    );
    if (response.statusCode == 404) {
      return null;
    }
    return Map<String, dynamic>.from(_decode(response));
  }

  Future<List<int>> downloadFile(
    String downloadUrl, {
    DownloadProgress? onProgress,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt < 4; attempt++) {
      final client = http.Client();
      try {
        final request = http.Request('GET', absoluteUri(downloadUrl));
        request.headers.addAll(authHeaders);
        final response =
            await client.send(request).timeout(const Duration(seconds: 30));
        if ({502, 503, 504}.contains(response.statusCode) && attempt < 3) {
          await response.stream.drain<void>();
          await Future<void>.delayed(Duration(seconds: attempt + 1));
          continue;
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          final body = await response.stream.bytesToString();
          _decode(http.Response(body, response.statusCode,
              headers: response.headers, request: response.request));
        }

        final contentLength = response.contentLength;
        final total =
            contentLength == null || contentLength < 0 ? null : contentLength;
        final chunks = <List<int>>[];
        var received = 0;
        await for (final chunk
            in response.stream.timeout(const Duration(seconds: 45))) {
          chunks.add(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
        }
        onProgress?.call(received, total);
        return chunks.expand((chunk) => chunk).toList(growable: false);
      } catch (error) {
        lastError = error;
        if (!_isTransientNetworkError(error) || attempt == 3) {
          break;
        }
        await Future<void>.delayed(Duration(seconds: attempt + 1));
      } finally {
        client.close();
      }
    }
    throw lastError ?? Exception('Download failed');
  }

  Future<List<dynamic>> friends() async {
    final response = await _get(uri('/api/friends'));
    return List<dynamic>.from(_decode(response));
  }

  Future<Map<String, dynamic>> updateFriendRemark(
      int friendId, String? remark) async {
    final response = await _put(
      uri('/api/friends/$friendId/remark'),
      jsonEncode({'remark': remark}),
    );
    return Map<String, dynamic>.from(_decode(response));
  }

  Future<void> deleteFriend(int friendId) async {
    final response = await _requestWithRetry(
      () => http.delete(uri('/api/friends/$friendId'), headers: headers),
    );
    _decode(response);
  }

  Future<List<dynamic>> friendRequests() async {
    final response = await _get(uri('/api/friends/requests'));
    return List<dynamic>.from(_decode(response));
  }

  Future<Map<String, dynamic>> sendFriendRequest(int userId) async {
    final response = await _post(
      uri('/api/friends/requests'),
      jsonEncode({'to_user_id': userId}),
    );
    return Map<String, dynamic>.from(_decode(response));
  }

  Future<void> acceptRequest(int requestId) async {
    final response = await _post(
      uri('/api/friends/requests/$requestId/accept'),
      null,
    );
    try {
      _decode(response);
    } catch (exc) {
      if (exc.toString().contains('Request is not pending')) {
        return;
      }
      rethrow;
    }
  }

  Future<void> rejectRequest(int requestId) async {
    final response = await _post(
      uri('/api/friends/requests/$requestId/reject'),
      null,
    );
    try {
      _decode(response);
    } catch (exc) {
      if (exc.toString().contains('Request is not pending')) {
        return;
      }
      rethrow;
    }
  }

  Future<List<dynamic>> conversations() async {
    final response = await _get(uri('/api/conversations'));
    return List<dynamic>.from(_decode(response));
  }

  Future<List<dynamic>> messages(int conversationId) async {
    final response =
        await _get(uri('/api/conversations/$conversationId/messages'));
    return List<dynamic>.from(_decode(response));
  }

  Future<void> deleteConversation(int conversationId) async {
    final response = await _requestWithRetry(
      () => http.delete(uri('/api/conversations/$conversationId'),
          headers: headers),
    );
    _decode(response);
  }

  Future<Map<String, dynamic>> sendMessage(
      {int? conversationId,
      int? receiverId,
      required String content,
      String messageType = 'text',
      int? attachmentId,
      String? clientMessageId}) async {
    final response = await _post(
      uri('/api/messages'),
      jsonEncode({
        'conversation_id': conversationId,
        'receiver_id': receiverId,
        'content': content,
        'message_type': messageType,
        'attachment_id': attachmentId,
        'client_message_id': clientMessageId,
      }),
    );
    return Map<String, dynamic>.from(_decode(response));
  }

  Future<Map<String, dynamic>> recallMessage(int messageId) async {
    final response = await _post(uri('/api/messages/$messageId/recall'), null);
    return Map<String, dynamic>.from(_decode(response));
  }

  Future<List<dynamic>> markConversationRead(int conversationId) async {
    final response =
        await _post(uri('/api/conversations/$conversationId/read'), null);
    final decoded = Map<String, dynamic>.from(_decode(response));
    return List<dynamic>.from(decoded['messages'] as List? ?? const []);
  }
}
