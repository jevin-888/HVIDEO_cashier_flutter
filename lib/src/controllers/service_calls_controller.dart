import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../models/service_call.dart';

class ServiceCallsController extends ChangeNotifier {
  ServiceCallsController(this.api, {this.onNewCall});

  final ApiClient api;
  final void Function(ServiceCall)? onNewCall;
  final _pending = <String, ServiceCall>{};
  final _seen = <String>{};
  final completing = <String>{};
  Map<String, String> _types = {};
  Timer? _poll;
  Timer? _retry;
  WebSocket? _socket;
  bool _disposed = false;
  bool _started = false;
  bool _refreshing = false;
  bool _hasSnapshot = false;
  int _revision = 0;
  bool connected = false;
  String? errorMessage;

  List<ServiceCall> get calls =>
      _pending.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  String typeName(String type) =>
      _types[type] ?? standardServiceName(type) ?? type;

  Uri get socketUri {
    final base = Uri.parse(api.baseUrl);
    final prefix = base.path.substring(0, base.path.length - '/api/v1'.length);
    return base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: '$prefix/ws/admin-cashier-native-$pid-${identityHashCode(this)}',
      queryParameters: {'client_type': 'admin'},
    );
  }

  void start() {
    if (_started || _disposed) return;
    _started = true;
    unawaited(refresh());
    unawaited(_loadTypes());
    unawaited(_connect());
    _poll = Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(refresh());
      if (_types.isEmpty) unawaited(_loadTypes());
    });
  }

  Future<void> _loadTypes() async {
    try {
      final types = await api.getServiceTypes();
      if (_disposed) return;
      _types = types;
      notifyListeners();
    } catch (_) {
      /* 呼叫列表不依赖类型字典请求成功。 */
    }
  }

  Future<void> _connect() async {
    if (_disposed) return;
    final pending = WebSocket.connect(
      socketUri.toString(),
      headers: {
        if (api.sessionToken != null)
          'Authorization': 'Bearer ${api.sessionToken}',
      },
    );
    try {
      final socket = await pending.timeout(const Duration(seconds: 10));
      if (_disposed) {
        await socket.close();
        return;
      }
      _socket = socket;
      connected = true;
      socket.pingInterval = const Duration(seconds: 20);
      socket.listen(
        _receive,
        onDone: () => _disconnected(socket),
        onError: (_) => _disconnected(socket),
      );
      notifyListeners();
      unawaited(refresh());
    } catch (_) {
      // A timed-out handshake can still finish later; do not leak its socket.
      unawaited(pending.then((socket) => socket.close(), onError: (_) {}));
      _scheduleReconnect();
    }
  }

  void _disconnected(WebSocket socket) {
    if (_disposed || !identical(socket, _socket)) return;
    _socket = null;
    connected = false;
    unawaited(socket.close());
    notifyListeners();
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 3), _connect);
  }

  void _receive(dynamic raw) {
    if (_disposed) return;
    try {
      final message = jsonDecode(
        raw is String ? raw : utf8.decode(raw as List<int>),
      );
      if (message is! Map || message['data'] is! Map) return;
      final data = Map<String, dynamic>.from(message['data'] as Map);
      if (message['type'] == 'service_call_new') {
        final call = ServiceCall.fromJson(data);
        if (call.id.isEmpty || call.roomId.isEmpty || call.status != 0) return;
        _revision++;
        _pending[call.id] = call;
        if (_seen.add(call.id)) onNewCall?.call(call);
        notifyListeners();
      } else if (message['type'] == 'service_call_completed') {
        _revision++;
        _pending.remove('${data['id']}');
        notifyListeners();
      }
    } catch (_) {
      /* 忽略非呼叫消息或无法解析的帧，保持连接。 */
    }
  }

  Future<void> refresh() async {
    if (_disposed || _refreshing) return;
    _refreshing = true;
    final revision = _revision;
    var changedDuringRequest = false;
    try {
      final snapshot = await api.getServiceCalls();
      if (_disposed) return;
      changedDuringRequest = revision != _revision;
      if (changedDuringRequest) return;
      _pending.clear();
      for (final call in snapshot.where(
        (call) => call.status == 0 && call.id.isNotEmpty,
      )) {
        _pending[call.id] = call;
        if (_seen.add(call.id) && _hasSnapshot) onNewCall?.call(call);
      }
      _hasSnapshot = true;
      errorMessage = null;
      notifyListeners();
    } catch (_) {
      if (!_disposed) {
        errorMessage = '呼叫列表同步失败，正在重试';
        notifyListeners();
      }
    } finally {
      _refreshing = false;
      // A response started before a push must not erase or resurrect a call.
      if (changedDuringRequest && !_disposed) unawaited(refresh());
    }
  }

  Future<void> complete(String id) async {
    if (_disposed || !completing.add(id)) return;
    notifyListeners();
    try {
      await api.completeServiceCall(id);
      if (_disposed) return;
      _revision++;
      _pending.remove(id);
    } finally {
      completing.remove(id);
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    _retry?.cancel();
    unawaited(_socket?.close());
    super.dispose();
  }
}
