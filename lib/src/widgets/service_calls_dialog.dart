import 'package:flutter/material.dart';

import '../controllers/service_calls_controller.dart';
import '../i18n/app_localization.dart';
import '../models/service_call.dart';
import '../theme/app_theme.dart';

Future<void> showServiceCallsDialog(
  BuildContext context, {
  required ServiceCallsController controller,
  required String Function(ServiceCall) roomName,
  String? roomId,
}) => showDialog<void>(
  context: context,
  builder: (dialogContext) => AlertDialog(
    title: Text(context.tr('待处理服务呼叫')),
    content: SizedBox(
      width: 640,
      height: 380,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final calls = controller.calls
              .where((call) => roomId == null || call.roomId == roomId)
              .toList();
          return Column(
            children: [
              if (controller.errorMessage != null)
                Text(
                  context.trMessage(controller.errorMessage!),
                  style: const TextStyle(color: AppColors.warning),
                ),
              Expanded(
                child: calls.isEmpty
                    ? Center(child: Text(context.tr('暂无待处理呼叫')))
                    : ListView.separated(
                        itemCount: calls.length,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (context, index) {
                          final call = calls[index];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${roomName(call)} · ${context.tr(controller.typeName(call.callType))}',
                            ),
                            subtitle: Text(
                              [
                                call.callNote,
                                call.createdAt,
                              ].where((s) => s.isNotEmpty).join('\n'),
                            ),
                            trailing: FilledButton.tonal(
                              onPressed: controller.completing.contains(call.id)
                                  ? null
                                  : () async {
                                      try {
                                        await controller.complete(call.id);
                                      } catch (_) {
                                        if (dialogContext.mounted) {
                                          ScaffoldMessenger.of(
                                            dialogContext,
                                          ).showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                context.tr('标记完成失败，请重试'),
                                              ),
                                            ),
                                          );
                                        }
                                      }
                                    },
                              child: Text(
                                controller.completing.contains(call.id)
                                    ? context.tr('正在提交')
                                    : context.tr('标记完成'),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    ),
    actions: [
      TextButton(onPressed: controller.refresh, child: Text(context.tr('刷新'))),
      TextButton(
        onPressed: () => Navigator.pop(dialogContext),
        child: Text(context.tr('关闭')),
      ),
    ],
  ),
);
