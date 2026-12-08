import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../models/models.dart';

class CashierController extends ChangeNotifier {
  CashierController(this._apiClient);

  final ApiClient _apiClient;
  Timer? _refreshTimer;
  bool _disposed = false;
  int _refreshRevision = 0;
  int _billRevision = 0;
  bool connected = false;

  bool loading = false;
  bool billLoading = false;
  String? errorMessage;
  List<Room> rooms = const [];
  List<RoomType> roomTypes = const [];
  List<RoomArea> roomAreas = const [];
  String selectedTypeId = 'all';
  String selectedAreaId = 'all';
  String selectedRoomId = '';
  String keyword = '';
  BillingSession? selectedBill;

  List<Room> get filteredRooms {
    final query = keyword.trim().toLowerCase();
    return rooms.where((room) {
      final typeMatches =
          selectedTypeId == 'all' || room.typeId == selectedTypeId;
      final areaMatches =
          selectedAreaId == 'all' || room.areaId == selectedAreaId;
      final queryMatches =
          query.isEmpty ||
          room.displayName.toLowerCase().contains(query) ||
          room.id.toLowerCase().contains(query);
      return typeMatches && areaMatches && queryMatches;
    }).toList();
  }

  Room? get selectedRoom {
    for (final room in rooms) {
      if (room.id == selectedRoomId) return room;
    }
    return null;
  }

  String typeName(String typeId) {
    for (final type in roomTypes) {
      if (type.id == typeId) return type.name;
    }
    return '未设置';
  }

  String areaName(String areaId) {
    for (final area in roomAreas) {
      if (area.id == areaId) return area.name;
    }
    return '未设置';
  }

  int countByState(RoomBusinessState state) =>
      rooms.where((room) => room.businessState == state).length;

  Future<void> initialize() async {
    await refresh();
    if (_disposed) return;
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => refresh(silent: true),
    );
  }

  Future<void> refresh({bool silent = false}) async {
    if (_disposed) return;
    final revision = ++_refreshRevision;
    if (!silent) {
      loading = true;
      errorMessage = null;
      notifyListeners();
    }
    try {
      final results = await Future.wait<dynamic>([
        _apiClient.getRooms(),
        _apiClient.getRoomTypes(),
        _apiClient.getRoomAreas(),
      ]);
      if (_disposed || revision != _refreshRevision) return;
      connected = true;
      rooms = results[0] as List<Room>;
      roomTypes = results[1] as List<RoomType>;
      roomAreas = results[2] as List<RoomArea>;
      final visible = filteredRooms;
      if (selectedRoomId.isEmpty ||
          !visible.any((room) => room.id == selectedRoomId)) {
        selectedRoomId = visible.isEmpty ? '' : visible.first.id;
      }
      errorMessage = null;
      await _loadSelectedBill(notify: false);
    } on ApiException catch (error) {
      if (_disposed || revision != _refreshRevision) return;
      connected = false;
      errorMessage = error.message;
    } catch (error) {
      if (_disposed || revision != _refreshRevision) return;
      connected = false;
      errorMessage = '加载包房失败：$error';
    } finally {
      if (!_disposed && revision == _refreshRevision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  void setType(String value) {
    if (selectedTypeId == value) return;
    selectedTypeId = value;
    _selectFirstVisibleRoom();
  }

  void setArea(String value) {
    if (selectedAreaId == value) return;
    selectedAreaId = value;
    _selectFirstVisibleRoom();
  }

  void setKeyword(String value) {
    keyword = value;
    final visible = filteredRooms;
    if (!visible.any((room) => room.id == selectedRoomId)) {
      selectedRoomId = visible.firstOrNull?.id ?? '';
      selectedBill = null;
      unawaited(_loadSelectedBill());
    } else {
      notifyListeners();
    }
  }

  void selectRoom(String roomId) {
    if (selectedRoomId == roomId) return;
    selectedRoomId = roomId;
    selectedBill = null;
    notifyListeners();
    unawaited(_loadSelectedBill());
  }

  void _selectFirstVisibleRoom() {
    final visible = filteredRooms;
    selectedRoomId = visible.isEmpty ? '' : visible.first.id;
    selectedBill = null;
    notifyListeners();
    unawaited(_loadSelectedBill());
  }

  Future<void> _loadSelectedBill({bool notify = true}) async {
    final revision = ++_billRevision;
    final room = selectedRoom;
    if (room == null || room.businessState != RoomBusinessState.using) {
      selectedBill = null;
      billLoading = false;
      if (notify) notifyListeners();
      return;
    }
    billLoading = true;
    if (notify) notifyListeners();
    try {
      final bill = await _apiClient.getRoomBill(room.id);
      if (_disposed || revision != _billRevision || room.id != selectedRoomId) {
        return;
      }
      selectedBill = bill;
    } on ApiException catch (error) {
      if (_disposed || revision != _billRevision) return;
      selectedBill = null;
      if (error.statusCode == 404 || error.apiCode == 404) {
        selectedBill = null;
      } else {
        errorMessage = error.message;
      }
    } catch (error) {
      if (_disposed || revision != _billRevision) return;
      selectedBill = null;
      errorMessage = '$error';
    } finally {
      if (!_disposed && revision == _billRevision) {
        billLoading = false;
        if (notify) notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _refreshTimer?.cancel();
    super.dispose();
  }
}
