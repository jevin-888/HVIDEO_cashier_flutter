import 'package:flutter/material.dart';

import '../controllers/service_calls_controller.dart';
import '../i18n/app_localization.dart';
import '../models/service_call.dart';
import 'service_calls_dialog.dart';

/// The parent listens to the controller and removes this badge after the last call.
class RoomServiceCallBadge extends StatelessWidget {
  const RoomServiceCallBadge({
    super.key,
    required this.controller,
    required this.calls,
    required this.roomName,
  });

  final ServiceCallsController controller;
  final List<ServiceCall> calls;
  final String roomName;

  @override
  Widget build(BuildContext context) {
    final call = calls.first;
    final label =
        '${context.tr(controller.typeName(call.callType))}'
        '${call.callNote.isEmpty ? '' : ' · ${call.callNote}'}';
    final submitting = controller.completing.contains(call.id);
    return Material(
      color: const Color(0xFF123E35),
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        height: 30,
        child: Row(
          children: [
            Expanded(
              child: Tooltip(
                message:
                    '$label（${context.tr('共')}${calls.length}${context.tr('条，点击查看')}）',
                child: InkWell(
                  onTap: () => showServiceCallsDialog(
                    context,
                    controller: controller,
                    roomName: (_) => roomName,
                    roomId: call.roomId,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.notifications_active,
                          size: 12,
                          color: Color(0xFFB9FF55),
                        ),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            calls.length > 1
                                ? '(${calls.length}) $label'
                                : label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: submitting
                  ? null
                  : () async {
                      try {
                        await controller.complete(call.id);
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(context.tr('标记完成失败，请重试'))),
                          );
                        }
                      }
                    },
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFB9FF55),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(30, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 10),
              ),
              child: Text(submitting ? context.tr('正在提交') : context.tr('完成')),
            ),
          ],
        ),
      ),
    );
  }
}
