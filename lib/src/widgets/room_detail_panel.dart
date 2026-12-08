import 'package:flutter/material.dart';

import '../controllers/cashier_controller.dart';
import '../i18n/app_localization.dart';
import '../models/models.dart';
import '../models/cashier_action.dart';
import '../theme/app_theme.dart';

class RoomDetailPanel extends StatelessWidget {
  const RoomDetailPanel({
    super.key,
    required this.controller,
    required this.onAction,
  });

  final CashierController controller;
  final ValueChanged<CashierAction> onAction;

  @override
  Widget build(BuildContext context) {
    final room = controller.selectedRoom;
    final orderItems =
        (controller.selectedBill?.raw['order_items'] as List? ?? const [])
            .whereType<Map>()
            .toList();
    if (room == null) {
      return Center(
        child: Text(
          context.tr('请选择包房'),
          style: const TextStyle(color: Colors.white38),
        ),
      );
    }
    return Column(
      children: [
        Container(
          height: 54,
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Center(
                  child: Text(
                    context.tr('包厢详情'),
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: () => onAction(CashierAction.room),
                  child: Center(
                    child: Text(
                      context.tr('点单结账'),
                      style: TextStyle(
                        color: Colors.white38,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _RoomTitle(room: room),
                TextButton.icon(
                  onPressed: () => onAction(CashierAction.room),
                  icon: const Icon(Icons.more_horiz),
                  label: Text(context.tr('更多房间操作')),
                ),
                const SizedBox(height: 14),
                _InfoLine(
                  label: context.tr('区域'),
                  value: controller.areaName(room.areaId),
                ),
                _InfoLine(
                  label: context.tr('类型'),
                  value: controller.typeName(room.typeId),
                ),
                _InfoLine(
                  label: context.tr('终端'),
                  value: context.tr(room.terminalOnline ? '在线' : '离线'),
                  valueColor: room.terminalOnline
                      ? AppColors.success
                      : AppColors.danger,
                ),
                _InfoLine(
                  label: context.tr('房间 IP'),
                  value: room.roomIp.isEmpty ? '-' : room.roomIp,
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('房间计费'),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: controller.refresh,
                      tooltip: context.tr('刷新计费'),
                      icon: const Icon(
                        Icons.refresh_rounded,
                        size: 20,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                _BillingView(controller: controller),
                const SizedBox(height: 18),
                const Divider(),
                const SizedBox(height: 10),
                Text(
                  context.tr('点单信息'),
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  decoration: BoxDecoration(
                    color: AppColors.background.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: orderItems.isNotEmpty
                      ? Column(
                          children: [
                            for (final item in orderItems)
                              ListTile(
                                dense: true,
                                title: Text('${item['productName'] ?? '-'}'),
                                subtitle: Text('×${item['quantity'] ?? 0}'),
                                trailing: Text(
                                  '¥${(num.tryParse('${item['amount']}') ?? 0).toStringAsFixed(2)}',
                                ),
                              ),
                          ],
                        )
                      : Text(
                          context.tr('暂无点单信息'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white38),
                        ),
                ),
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          decoration: const BoxDecoration(
            color: AppColors.surfaceHigh,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              _ActionButton(
                label: context.tr('开房'),
                shortcut: 'F1',
                color: const Color(0xFF149447),
                onPressed: () => onAction(CashierAction.open),
              ),
              const SizedBox(width: 7),
              _ActionButton(
                label: context.tr('打印'),
                shortcut: 'F2',
                color: const Color(0xFF295FD0),
                onPressed: () => onAction(CashierAction.print),
              ),
              const SizedBox(width: 7),
              _ActionButton(
                label: context.tr('点单'),
                shortcut: 'F3',
                color: const Color(0xFF7B2BD0),
                onPressed: () => onAction(CashierAction.order),
              ),
              const SizedBox(width: 7),
              _ActionButton(
                label: context.tr('结账'),
                shortcut: 'F4',
                color: const Color(0xFFD52228),
                onPressed: () => onAction(CashierAction.checkout),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RoomTitle extends StatelessWidget {
  const _RoomTitle({required this.room});

  final Room room;

  @override
  Widget build(BuildContext context) {
    final stateColor = switch (room.businessState) {
      RoomBusinessState.idle => AppColors.primary,
      RoomBusinessState.using => AppColors.danger,
      RoomBusinessState.reserved => const Color(0xFF8B5CF6),
      RoomBusinessState.maintenance => AppColors.warning,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: AppColors.background.withValues(alpha: 0.48),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: room.displayName,
              child: Text(
                room.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: stateColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: stateColor.withValues(alpha: 0.65)),
            ),
            child: Text(
              context.tr(room.businessState.label),
              style: TextStyle(color: stateColor, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: Colors.white60)),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w800, color: valueColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _BillingView extends StatelessWidget {
  const _BillingView({required this.controller});

  final CashierController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.billLoading) {
      return const SizedBox(
        height: 74,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final bill = controller.selectedBill;
    if (bill == null) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('暂无计费'),
              style: TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w900,
                color: Colors.white30,
              ),
            ),
            SizedBox(height: 8),
            Text('${context.tr('开始时间：')}-'),
            Text('${context.tr('消费时长：')}-'),
            Text('${context.tr('计费类型：')}-'),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _money(bill.totalAmount),
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w900,
            color: AppColors.success,
          ),
        ),
        const SizedBox(height: 8),
        Text('${context.tr('开始时间：')}${_formatDateTime(bill.startTime)}'),
        Text('${context.tr('结束时间：')}${_formatDateTime(bill.endTime)}'),
        Text(
          '${context.tr('计费类型：')}${bill.billingMode.isEmpty ? '-' : bill.billingMode}',
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.shortcut,
    required this.color,
    required this.onPressed,
  });

  final String label;
  final String shortcut;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              maxLines: 1,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
            Text(shortcut, style: const TextStyle(fontSize: 10)),
          ],
        ),
      ),
    );
  }
}

String _money(double value) => '¥${value.toStringAsFixed(2)}';

String _formatDateTime(DateTime? value) {
  if (value == null) return '-';
  String two(int number) => number.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} ${two(value.hour)}:${two(value.minute)}';
}
