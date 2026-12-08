// Reserved server IDs from migrations/008_service_types.sql. Display labels can
// be bilingual or edited; the standard service's meaning comes from its ID.
String? standardServiceName(String type) => const {
  'svc-call': '呼叫服务',
  'svc-cup': '送杯子',
  'svc-clean': '清洁',
  'svc-bill': '买单',
  'svc-ice': '送冰块',
  // Retain older call IDs already understood by the cashier.
  'call': '呼叫服务',
  'cup': '送杯子',
  'clean': '清洁',
  'bill': '买单',
  'ice': '送冰块',
}[type];

String spokenServiceName(String type, String configuredName) {
  final name = configuredName.trim();
  final standard = standardServiceName(type);
  if (standard == null) return name;
  if (name.isEmpty || name == type) return standard;
  final aliases = switch (standard) {
    '呼叫服务' => ['呼叫', '呼叫服务', '呼叫服务员'],
    '送杯子' => ['杯子', '送杯子'],
    '清洁' => ['清洁'],
    '买单' => ['买单'],
    '送冰块' => ['冰块', '送冰块'],
    _ => [standard],
  };
  // Recognize default labels and their bilingual display variants. A genuinely
  // renamed service retains its configured meaning instead of reverting by ID.
  return aliases.any(
        (alias) =>
            RegExp('^${RegExp.escape(alias)}(?:\\s+.*)?\$').hasMatch(name),
      )
      ? standard
      : name;
}

class ServiceCall {
  const ServiceCall({
    required this.id,
    required this.roomId,
    required this.roomName,
    required this.callType,
    required this.callNote,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String roomId;
  final String roomName;
  final String callType;
  final String callNote;
  final int status;
  final String createdAt;

  factory ServiceCall.fromJson(Map<String, dynamic> json) => ServiceCall(
    id: '${json['id'] ?? ''}',
    roomId: '${json['roomId'] ?? ''}',
    roomName: '${json['roomName'] ?? ''}',
    callType: '${json['callType'] ?? ''}',
    callNote: '${json['callNote'] ?? ''}',
    status: int.tryParse('${json['status'] ?? 0}') ?? 0,
    createdAt: '${json['createdAt'] ?? ''}',
  );
}
