import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'api_client.dart';

class RealtimeClient {
  RealtimeClient(this.api);

  final ApiClient api;
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  final _errors = StreamController<Object>.broadcast();
  WebSocketChannel? _channel;
  Timer? _retryTimer;
  bool _closed = false;

  Stream<Map<String, dynamic>> get events => _events.stream;
  Stream<Object> get errors => _errors.stream;

  void connect() {
    _closed = false;
    _retryTimer?.cancel();
    try {
      _channel = WebSocketChannel.connect(api.websocketUri());
      _channel!.stream.listen(
        (event) =>
            _events.add(Map<String, dynamic>.from(jsonDecode(event as String))),
        onError: (Object error) {
          _errors.add(error);
          _scheduleReconnect();
        },
        onDone: _scheduleReconnect,
      );
    } catch (error) {
      _channel = null;
      _errors.add(error);
      _scheduleReconnect();
    }
  }

  void sendMessage(
      {int? conversationId, int? receiverId, required String content}) {
    final channel = _channel;
    if (channel == null) {
      throw StateError('WebSocket is not connected');
    }
    channel.sink.add(jsonEncode({
      'type': 'message',
      'conversation_id': conversationId,
      'receiver_id': receiverId,
      'content': content,
    }));
  }

  void _scheduleReconnect() {
    if (_closed || _retryTimer != null) {
      return;
    }
    _retryTimer = Timer(const Duration(seconds: 2), () {
      _retryTimer = null;
      if (!_closed) {
        connect();
      }
    });
  }

  Future<void> dispose() async {
    _closed = true;
    _retryTimer?.cancel();
    await _channel?.sink.close();
    await _events.close();
    await _errors.close();
  }
}
