import 'dart:convert';

class Employee {
  const Employee({
    required this.id,
    required this.employeeNo,
    required this.name,
    required this.roleId,
    this.modulePermissions = const [],
  });

  final String id;
  final String employeeNo;
  final String name;
  final String roleId;
  final List<String> modulePermissions;

  factory Employee.fromJson(Map<String, dynamic> json) => Employee(
    id: '${json['id'] ?? ''}',
    employeeNo: '${json['employeeNo'] ?? ''}',
    name: '${json['name'] ?? ''}',
    roleId: '${json['roleId'] ?? ''}',
    modulePermissions: _modulePermissions(json['extraPermissions']),
  );
}

List<String> _modulePermissions(dynamic value) {
  if (value is String) {
    try {
      value = jsonDecode(value);
    } catch (_) {
      return const [];
    }
  }
  return value is List ? value.whereType<String>().toList() : const [];
}

class LoginResult {
  const LoginResult({
    required this.token,
    required this.employee,
    required this.permissions,
  });

  final String token;
  final Employee employee;
  final List<String> permissions;

  factory LoginResult.fromJson(Map<String, dynamic> json) => LoginResult(
    token: '${json['token'] ?? ''}',
    employee: Employee.fromJson(_map(json['employee'])),
    permissions: _list(json['permissions']).map((item) => '$item').toList(),
  );
}

class Room {
  const Room({
    required this.id,
    required this.name,
    required this.typeId,
    required this.areaId,
    required this.status,
    required this.terminalOnline,
    required this.terminalName,
    required this.roomIp,
    this.hasReservation = false,
  });

  final String id;
  final String name;
  final String typeId;
  final String areaId;
  final int status;
  final bool terminalOnline;
  final String terminalName;
  final String roomIp;
  final bool hasReservation;

  String get displayName {
    final deviceName = terminalName.trim();
    // Only omit the server's automatic prefix; preserve custom room names.
    if (deviceName.isNotEmpty && name == '房间-$deviceName') {
      return deviceName;
    }
    return name;
  }

  RoomBusinessState get businessState {
    if (status == 1) return RoomBusinessState.using;
    if (status == 2) return RoomBusinessState.maintenance;
    if (hasReservation) return RoomBusinessState.reserved;
    return RoomBusinessState.idle;
  }

  factory Room.fromJson(
    Map<String, dynamic> json, {
    bool hasReservation = false,
  }) => Room(
    id: '${json['id'] ?? ''}',
    name: '${json['name'] ?? json['id'] ?? ''}',
    typeId: '${json['typeId'] ?? ''}',
    areaId: '${json['areaId'] ?? ''}',
    status: _int(json['status']),
    terminalOnline: _int(json['terminalOnline']) == 1,
    terminalName: '${json['terminalName'] ?? ''}',
    roomIp: '${json['roomIp'] ?? json['terminalId'] ?? ''}',
    hasReservation: hasReservation,
  );
}

enum RoomBusinessState { idle, using, reserved, maintenance }

extension RoomBusinessStateLabel on RoomBusinessState {
  String get label => switch (this) {
    RoomBusinessState.idle => '空闲',
    RoomBusinessState.using => '使用',
    RoomBusinessState.reserved => '预订',
    RoomBusinessState.maintenance => '维护',
  };
}

class RoomType {
  const RoomType({required this.id, required this.name});

  final String id;
  final String name;

  factory RoomType.fromJson(Map<String, dynamic> json) =>
      RoomType(id: '${json['id'] ?? ''}', name: '${json['name'] ?? ''}');
}

class RoomArea {
  const RoomArea({required this.id, required this.name});

  final String id;
  final String name;

  factory RoomArea.fromJson(Map<String, dynamic> json) =>
      RoomArea(id: '${json['id'] ?? ''}', name: '${json['name'] ?? ''}');
}

class BillingSession {
  const BillingSession({
    required this.id,
    required this.roomId,
    required this.startTime,
    required this.endTime,
    required this.billingMode,
    required this.roomAmount,
    required this.totalAmount,
    required this.raw,
  });

  final String id;
  final String roomId;
  final DateTime? startTime;
  final DateTime? endTime;
  final String billingMode;
  final double roomAmount;
  final double totalAmount;
  final Map<String, dynamic> raw;

  factory BillingSession.fromJson(Map<String, dynamic> json) => BillingSession(
    id: '${json['id'] ?? ''}',
    roomId: '${json['roomId'] ?? ''}',
    startTime: _dateTime(json['startTime']),
    endTime: _dateTime(json['endTime']),
    billingMode: '${json['billingMode'] ?? ''}',
    roomAmount: _double(json['roomAmount']),
    totalAmount: _double(json['payableAmount']),
    raw: json,
  );
}

Map<String, dynamic> _map(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((key, item) => MapEntry('$key', item));
  return <String, dynamic>{};
}

List<dynamic> _list(dynamic value) => value is List ? value : const [];

int _int(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? 0;
}

double _double(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? 0;
}

DateTime? _dateTime(dynamic value) {
  final text = '${value ?? ''}'.trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text.replaceFirst(' ', 'T'));
}
