enum CashierAction { open, print, order, checkout, desk, room }

class CashierActionRequest {
  const CashierActionRequest({
    required this.id,
    required this.action,
    this.roomId,
  });

  final int id;
  final CashierAction action;
  final String? roomId;

  Map<String, dynamic> toJson() => {
    'id': id,
    'action': action.name,
    'roomId': roomId,
  };
}
