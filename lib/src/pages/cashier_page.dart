import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/cashier_controller.dart';
import '../controllers/session_controller.dart';
import '../controllers/service_calls_controller.dart';
import '../i18n/app_localization.dart';
import '../models/service_call.dart';
import '../models/models.dart';
import '../models/cashier_action.dart';
import '../theme/app_theme.dart';
import '../services/service_call_announcer.dart';
import '../widgets/room_card.dart';
import '../widgets/room_service_call_badge.dart';
import '../widgets/room_detail_panel.dart';
import 'server_modules_page.dart';

class CashierPage extends StatefulWidget {
  const CashierPage({super.key, required this.session});

  final SessionController session;

  @override
  State<CashierPage> createState() => _CashierPageState();
}

class _CashierPageState extends State<CashierPage> {
  late final CashierController _controller;
  late final ServiceCallsController _serviceCalls;
  final _announcer = ServiceCallAnnouncer();
  final _searchController = TextEditingController();
  int _navigationIndex = 0;
  int? _moduleIndex;
  CashierActionRequest? _cashierAction;
  int _actionSequence = 0;
  late final List<int> _allowedNavigation;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleCashierShortcut);
    _controller = CashierController(widget.session.apiClient);
    _allowedNavigation = [
      for (var i = 0; i < _navigationItems.length; i++)
        if (widget.session.canAccessModule(_navigationItems[i].module)) i,
    ];
    _navigationIndex = _allowedNavigation.firstOrNull ?? -1;
    _moduleIndex = _navigationIndex > 0 ? _navigationIndex : null;
    if (widget.session.canAccessModule('cashier')) _controller.initialize();
    _serviceCalls = ServiceCallsController(
      widget.session.apiClient,
      onNewCall: (call) {
        final room = _controller.rooms
            .where((room) => room.id == call.roomId)
            .firstOrNull;
        unawaited(
          _announcer.announce(
            call,
            roomName: room?.displayName ?? call.roomName,
            serviceName: _serviceCalls.typeName(call.callType),
            language: widget.session.language,
          ),
        );
      },
    );
    if (widget.session.canAccessModule('cashier')) _serviceCalls.start();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleCashierShortcut);
    _searchController.dispose();
    _controller.dispose();
    _serviceCalls.dispose();
    _announcer.dispose();
    super.dispose();
  }

  void _openCashierAction(CashierAction action) {
    if (!widget.session.canAccessModule('cashier')) return;
    final room = _controller.selectedRoom;
    if (action != CashierAction.desk && room == null) return;
    setState(() {
      _cashierAction = CashierActionRequest(
        id: ++_actionSequence,
        action: action,
        roomId: room?.id,
      );
    });
  }

  bool _handleCashierShortcut(KeyEvent event) {
    if (_navigationIndex != 0 ||
        _cashierAction != null ||
        ModalRoute.of(context)?.isCurrent != true ||
        !widget.session.canAccessModule('cashier')) {
      return false;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        keyboard.isShiftPressed) {
      return false;
    }
    final action = {
      LogicalKeyboardKey.f1: CashierAction.open,
      LogicalKeyboardKey.f2: CashierAction.print,
      LogicalKeyboardKey.f3: CashierAction.order,
      LogicalKeyboardKey.f4: CashierAction.checkout,
    }[event.logicalKey];
    if (action == null) return false;
    if (event is KeyDownEvent) _openCashierAction(action);
    return true;
  }

  void _returnToRooms() {
    if (!mounted) return;
    setState(() => _cashierAction = null);
    _controller.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compactNavigation = constraints.maxWidth < 1220;
        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                _NavigationPanel(
                  compact: compactNavigation,
                  allowedIndices: _allowedNavigation,
                  selectedIndex: _navigationIndex,
                  employeeName: widget.session.employee?.name ?? '',
                  onSelected: (index) => setState(() {
                    _cashierAction = null;
                    _navigationIndex = index;
                    if (index > 0) _moduleIndex = index;
                  }),
                  onLogout: widget.session.logout,
                ),
                Expanded(
                  child: Column(
                    children: [
                      if (_cashierAction != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _returnToRooms,
                            icon: const Icon(Icons.arrow_back),
                            label: Text(context.tr('返回房间')),
                          ),
                        ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(15),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xFF0D1628),
                                border: Border.all(color: AppColors.border),
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: _allowedNavigation.isEmpty
                                  ? Center(
                                      child: Text(
                                        context.tr('当前账号未授权任何模块，请联系管理员'),
                                      ),
                                    )
                                  : IndexedStack(
                                      index:
                                          _navigationIndex == 0 &&
                                              _cashierAction == null
                                          ? 0
                                          : 1,
                                      sizing: StackFit.expand,
                                      children: [
                                        if (widget.session.canAccessModule(
                                          'cashier',
                                        ))
                                          AnimatedBuilder(
                                            animation: _controller,
                                            builder: (context, _) =>
                                                _CashierWorkspace(
                                                  controller: _controller,
                                                  serviceCalls: _serviceCalls,
                                                  searchController:
                                                      _searchController,
                                                  onAction: _openCashierAction,
                                                ),
                                          )
                                        else
                                          const SizedBox.shrink(),
                                        if (_allowedNavigation.isNotEmpty)
                                          ServerModulesPage(
                                            session: widget.session,
                                            cashierAction: _cashierAction,
                                            onCashierReturn: _returnToRooms,
                                            language: context.appLanguage,
                                            module:
                                                _cashierAction != null ||
                                                    _moduleIndex == null
                                                ? null
                                                : _moduleNames[_moduleIndex! -
                                                      1],
                                          )
                                        else
                                          const SizedBox.shrink(),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CashierWorkspace extends StatelessWidget {
  const _CashierWorkspace({
    required this.controller,
    required this.serviceCalls,
    required this.searchController,
    required this.onAction,
  });

  final CashierController controller;
  final ServiceCallsController serviceCalls;
  final TextEditingController searchController;
  final ValueChanged<CashierAction> onAction;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final detailWidth = constraints.maxWidth < 1180
            ? 270.0
            : constraints.maxWidth < 1550
            ? 300.0
            : 330.0;
        return Column(
          children: [
            _TopToolbar(
              controller: controller,
              searchController: searchController,
              onCheckoutDesk: () => onAction(CashierAction.desk),
            ),
            Expanded(
              child: Row(
                children: [
                  _AreaTabs(controller: controller),
                  Expanded(
                    child: AnimatedBuilder(
                      animation: serviceCalls,
                      builder: (context, _) => _RoomGrid(
                        controller: controller,
                        serviceCalls: serviceCalls,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: detailWidth,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: AppColors.surface,
                        border: Border(
                          left: BorderSide(color: AppColors.border),
                        ),
                      ),
                      child: RoomDetailPanel(
                        controller: controller,
                        onAction: onAction,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _StatusBar(controller: controller),
          ],
        );
      },
    );
  }
}

class _TopToolbar extends StatelessWidget {
  const _TopToolbar({
    required this.controller,
    required this.searchController,
    required this.onCheckoutDesk,
  });

  final CashierController controller;
  final TextEditingController searchController;
  final VoidCallback onCheckoutDesk;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 74),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: const BoxDecoration(
        color: Color(0xFF101A2C),
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _FilterButton(
                    label: context.tr('全部类型'),
                    selected: controller.selectedTypeId == 'all',
                    onPressed: () => controller.setType('all'),
                  ),
                  for (final type in controller.roomTypes) ...[
                    const SizedBox(width: 8),
                    _FilterButton(
                      label: type.name,
                      selected: controller.selectedTypeId == type.id,
                      onPressed: () => controller.setType(type.id),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            onPressed: onCheckoutDesk,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF05966A),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
            icon: const Icon(Icons.point_of_sale_rounded, size: 18),
            label: Text(
              context.tr('结账台'),
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 9),
          SizedBox(
            width: 210,
            child: TextField(
              controller: searchController,
              onChanged: controller.setKeyword,
              decoration: InputDecoration(
                hintText: context.tr('搜索房间'),
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: searchController.text.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          searchController.clear();
                          controller.setKeyword('');
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 9),
          IconButton.filledTonal(
            onPressed: controller.loading ? null : controller.refresh,
            tooltip: context.tr('刷新'),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: selected ? AppColors.primary : AppColors.surfaceHigh,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        side: BorderSide(
          color: selected ? const Color(0xFF67CEF5) : AppColors.border,
        ),
      ),
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
    );
  }
}

class _AreaTabs extends StatelessWidget {
  const _AreaTabs({required this.controller});

  final CashierController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 86,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 12),
      decoration: const BoxDecoration(
        color: Color(0xFF101A2C),
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: ListView(
        children: [
          _AreaButton(
            label: context.tr('全部\n区域'),
            selected: controller.selectedAreaId == 'all',
            onPressed: () => controller.setArea('all'),
          ),
          for (final area in controller.roomAreas) ...[
            const SizedBox(height: 9),
            _AreaButton(
              label: area.name,
              selected: controller.selectedAreaId == area.id,
              onPressed: () => controller.setArea(area.id),
            ),
          ],
        ],
      ),
    );
  }
}

class _AreaButton extends StatelessWidget {
  const _AreaButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 70,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          backgroundColor: selected ? AppColors.primary : AppColors.surfaceHigh,
          foregroundColor: selected ? const Color(0xFF072638) : Colors.white,
          side: BorderSide(
            color: selected ? const Color(0xFF6ED0F4) : AppColors.border,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}

class _RoomGrid extends StatelessWidget {
  const _RoomGrid({required this.controller, required this.serviceCalls});

  final CashierController controller;
  final ServiceCallsController serviceCalls;

  @override
  Widget build(BuildContext context) {
    if (controller.loading && controller.rooms.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (controller.errorMessage != null && controller.rooms.isEmpty) {
      return _ErrorView(
        message: controller.errorMessage!,
        onRetry: controller.refresh,
      );
    }
    final rooms = controller.filteredRooms;
    final callsByRoom = <String, List<ServiceCall>>{};
    for (final call in serviceCalls.calls) {
      callsByRoom.putIfAbsent(call.roomId, () => []).add(call);
    }
    if (rooms.isEmpty) {
      return Center(
        child: Text(
          context.tr('没有符合条件的包房'),
          style: const TextStyle(color: Colors.white38),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth < 850 || constraints.maxHeight < 720;
        return GridView.builder(
          padding: EdgeInsets.all(compact ? 12 : 16),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: compact ? 150 : 170,
            mainAxisExtent: compact ? 105 : 120,
            crossAxisSpacing: compact ? 10 : 12,
            mainAxisSpacing: compact ? 10 : 12,
          ),
          itemCount: rooms.length,
          itemBuilder: (context, index) {
            final room = rooms[index];
            final calls = callsByRoom[room.id] ?? const <ServiceCall>[];
            return RoomCard(
              key: ValueKey(room.id),
              room: room,
              typeName: controller.typeName(room.typeId),
              areaName: controller.areaName(room.areaId),
              selected: room.id == controller.selectedRoomId,
              compact: compact,
              onTap: () => controller.selectRoom(room.id),
              serviceCallBadge: calls.isEmpty
                  ? null
                  : RoomServiceCallBadge(
                      controller: serviceCalls,
                      calls: calls,
                      roomName: room.displayName,
                    ),
            );
          },
        );
      },
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 48,
            color: AppColors.danger,
          ),
          const SizedBox(height: 12),
          Text(context.trMessage(message), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(context.tr('重新加载')),
          ),
        ],
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.controller});

  final CashierController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: Color(0xFF101A2C),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          _StatChip(
            label: context.tr('总房间'),
            value: controller.rooms.length,
            color: Colors.white70,
          ),
          const SizedBox(width: 9),
          _StatChip(
            label: context.tr('空闲'),
            value: controller.countByState(RoomBusinessState.idle),
            color: AppColors.primary,
          ),
          const SizedBox(width: 9),
          _StatChip(
            label: context.tr('使用'),
            value: controller.countByState(RoomBusinessState.using),
            color: AppColors.danger,
          ),
          const SizedBox(width: 9),
          _StatChip(
            label: context.tr('维护'),
            value: controller.countByState(RoomBusinessState.maintenance),
            color: AppColors.warning,
          ),
          const SizedBox(width: 9),
          _StatChip(
            label: context.tr('预订'),
            value: controller.countByState(RoomBusinessState.reserved),
            color: const Color(0xFFA78BFA),
          ),
          const Spacer(),
          Text(
            '${context.tr('服务器：')}${context.tr(controller.connected ? '已连接服务器' : '未连接服务器')}',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        '$label $value',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _NavigationPanel extends StatelessWidget {
  const _NavigationPanel({
    required this.compact,
    required this.selectedIndex,
    required this.allowedIndices,
    required this.employeeName,
    required this.onSelected,
    required this.onLogout,
  });

  final bool compact;
  final int selectedIndex;
  final List<int> allowedIndices;
  final String employeeName;
  final ValueChanged<int> onSelected;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: compact ? 78 : 250,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 82,
            child: Center(
              child: compact
                  ? const Icon(
                      Icons.point_of_sale_rounded,
                      color: Colors.white,
                      size: 30,
                    )
                  : Text(
                      context.tr('收银系统'),
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
            ),
          ),
          const Divider(height: 1),
          const SizedBox(height: 14),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 13),
              itemCount: allowedIndices.length,
              itemBuilder: (context, position) {
                final index = allowedIndices[position];
                final item = _navigationItems[index];
                final selected = index == selectedIndex;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tooltip(
                    message: compact ? context.tr(item.label) : '',
                    child: Material(
                      color: selected ? AppColors.danger : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      child: InkWell(
                        onTap: () => onSelected(index),
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          height: 56,
                          child: Row(
                            mainAxisAlignment: compact
                                ? MainAxisAlignment.center
                                : MainAxisAlignment.start,
                            children: [
                              if (!compact) const SizedBox(width: 15),
                              Icon(
                                item.icon,
                                size: 23,
                                color: selected ? Colors.white : Colors.white70,
                              ),
                              if (!compact) ...[
                                const SizedBox(width: 14),
                                Text(
                                  context.tr(item.label),
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: selected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: EdgeInsets.all(compact ? 9 : 14),
            child: Column(
              children: [
                const LanguageMenu(),
                if (!compact)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      employeeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white60),
                    ),
                  ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: onLogout,
                    icon: const Icon(Icons.logout_rounded, size: 19),
                    label: compact
                        ? const SizedBox.shrink()
                        : Text(context.tr('退出登录')),
                    style: FilledButton.styleFrom(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 0 : 12,
                        vertical: 13,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _moduleNames = [
  'reservation',
  'member',
  'warehouse',
  'finance',
  'base-settings',
  'system',
];

class _NavigationItem {
  const _NavigationItem(this.module, this.label, this.icon);

  final String module;

  final String label;
  final IconData icon;
}

const _navigationItems = <_NavigationItem>[
  _NavigationItem('cashier', '前台收银', Icons.payments_rounded),
  _NavigationItem('reservation', '预定管理', Icons.calendar_month_rounded),
  _NavigationItem('member', '会员管理', Icons.credit_card_rounded),
  _NavigationItem('warehouse', '库存管理', Icons.inventory_2_rounded),
  _NavigationItem('finance', '财务报表', Icons.bar_chart_rounded),
  _NavigationItem('base-settings', '基础设置', Icons.settings_rounded),
  _NavigationItem('system', '系统管理', Icons.build_circle_rounded),
];
