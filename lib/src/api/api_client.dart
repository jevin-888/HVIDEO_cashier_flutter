import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import '../models/service_call.dart';
import '../services/diagnostic_log.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode, this.apiCode});

  final String message;
  final int? statusCode;
  final int? apiCode;

  bool get isUnauthorized => statusCode == 401 || statusCode == 403;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({
    http.Client? httpClient,
    void Function(String, Map<String, Object?>)? log,
  }) : _httpClient = httpClient ?? http.Client(),
       _log = log ?? DiagnosticLog.instance.write;

  final http.Client _httpClient;
  final void Function(String, Map<String, Object?>) _log;
  String _baseUrl = '';
  String? _token;

  String get baseUrl => _baseUrl;
  String? get sessionToken => _token;

  void configure({required String baseUrl, String? token}) {
    _baseUrl = normalizeBaseUrl(baseUrl);
    _token = token;
  }

  void setToken(String? token) => _token = token;

  static String normalizeBaseUrl(String value) {
    var url = value.trim();
    if (url.isEmpty) return '';
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    url = url.replaceAll(RegExp(r'/+$'), '');
    if (!url.endsWith('/api/v1')) url = '$url/api/v1';
    return url;
  }

  Future<LoginResult> login({
    required String employeeNo,
    required String password,
  }) async {
    final data = await _request(
      'POST',
      '/auth/employee/login',
      authenticated: false,
      body: {'employeeNo': employeeNo, 'password': password},
    );
    return LoginResult.fromJson(_asMap(data));
  }

  Future<List<Room>> getRooms() async {
    final results = await Future.wait([
      _request('GET', '/rooms'),
      _request('GET', '/admin/reservations'),
    ]);
    // Match the original cashier's active reservation window and status priority.
    final cutoff = DateTime.now().subtract(const Duration(hours: 6));
    final reservedIds = _asList(results[1])
        .map(_asMap)
        .where((item) {
          if (item['status'] == 'opened' || item['status'] == 'cancelled') {
            return false;
          }
          final time = '${item['reservation_time'] ?? ''}';
          return time.isEmpty ||
              (DateTime.tryParse(
                    time.replaceFirst(' ', 'T'),
                  )?.isBefore(cutoff) ==
                  false);
        })
        .map((item) => '${item['room_id']}')
        .toSet();
    return _asList(results[0]).map((item) {
      final json = _asMap(item);
      return Room.fromJson(
        json,
        hasReservation: reservedIds.contains('${json['id']}'),
      );
    }).toList();
  }

  Future<void> changeEmployeePassword({
    required String employeeNo,
    required String oldPassword,
    required String newPassword,
  }) async {
    await _request(
      'POST',
      '/auth/employee/change-password',
      authenticated: false,
      body: {
        'employeeNo': employeeNo,
        'old_password': oldPassword,
        'new_password': newPassword,
      },
    );
  }

  Future<List<ServiceCall>> getServiceCalls() async {
    final data = await _request('GET', '/admin/service-calls');
    return _asList(
      data,
    ).map((item) => ServiceCall.fromJson(_asMap(item))).toList();
  }

  Future<Map<String, String>> getServiceTypes() async {
    final data = await _request('GET', '/admin/service-types');
    return {
      for (final item in _asList(data).map(_asMap))
        '${item['id']}': '${item['name'] ?? item['id']}',
    };
  }

  Future<void> completeServiceCall(String id) async {
    await _request(
      'PUT',
      '/admin/service-calls/${Uri.encodeComponent(id)}/complete',
    );
  }

  Future<List<RoomType>> getRoomTypes() async {
    final data = await _request('GET', '/rooms/configs/types');
    return _asList(
      data,
    ).map((item) => RoomType.fromJson(_asMap(item))).toList();
  }

  Future<List<RoomArea>> getRoomAreas() async {
    final data = await _request('GET', '/rooms/configs/areas');
    return _asList(
      data,
    ).map((item) => RoomArea.fromJson(_asMap(item))).toList();
  }

  Future<BillingSession> getRoomBill(String roomId) async {
    final encodedRoomId = Uri.encodeQueryComponent(roomId);
    final data = await _request(
      'GET',
      '/billing/room-bill?roomId=$encodedRoomId',
    );
    return BillingSession.fromJson(_asMap(data));
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final diagnostic = <String, Object?>{
      'endpoint': DiagnosticLog.endpoint(_baseUrl),
      'operation': path.split('?').first,
      'method': method,
    };
    final headers = <String, String>{'Accept': 'application/json'};
    if (body != null) {
      headers['Content-Type'] = 'application/json; charset=utf-8';
    }
    if (authenticated && _token != null && _token!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_token';
    }

    late http.Response response;
    try {
      switch (method) {
        case 'POST':
          response = await _httpClient
              .post(
                uri,
                headers: headers,
                body: body == null ? null : jsonEncode(body),
              )
              .timeout(const Duration(seconds: 15));
        case 'PUT':
          response = await _httpClient
              .put(
                uri,
                headers: headers,
                body: body == null ? null : jsonEncode(body),
              )
              .timeout(const Duration(seconds: 15));
        case 'DELETE':
          response = await _httpClient
              .delete(uri, headers: headers)
              .timeout(const Duration(seconds: 15));
        default:
          response = await _httpClient
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 15));
      }
    } on ApiException {
      rethrow;
    } catch (error) {
      _log('api.transport_error', {
        ...diagnostic,
        'errorType': error.runtimeType.toString(),
      });
      throw ApiException('无法连接服务器：$error');
    }

    dynamic decoded;
    try {
      final text = utf8.decode(response.bodyBytes);
      decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    } catch (_) {
      _log('api.invalid_json', {...diagnostic, 'status': response.statusCode});
      throw ApiException('服务器返回了无法解析的数据', statusCode: response.statusCode);
    }

    final envelope = _asMap(decoded);
    final code = _asInt(envelope['code']);
    final message = '${envelope['message'] ?? ''}'.trim();
    if (response.statusCode < 200 || response.statusCode >= 300 || code != 0) {
      _log('api.rejected', {
        ...diagnostic,
        'status': response.statusCode,
        'apiCode': code,
      });
      throw ApiException(
        message.isEmpty ? '请求失败（HTTP ${response.statusCode}）' : message,
        statusCode: response.statusCode,
        apiCode: code,
      );
    }
    return envelope['data'];
  }

  void close() => _httpClient.close();
}

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((key, item) => MapEntry('$key', item));
  return <String, dynamic>{};
}

List<dynamic> _asList(dynamic value) => value is List ? value : const [];

int _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? -1;
}
