import 'package:flutter/material.dart';

enum AppLanguage {
  chinese('zh', '中文'),
  indonesian('id', 'Bahasa Indonesia'),
  vietnamese('vi', 'Tiếng Việt'),
  thai('th', 'ไทย'),
  english('en', 'English');

  const AppLanguage(this.code, this.label);

  final String code;
  final String label;

  static AppLanguage fromCode(String? code) => values.firstWhere(
    (language) => language.code == code,
    orElse: () => AppLanguage.chinese,
  );
}

/// Small, dependency-free translations for the native cashier shell.
/// Server modules receive the same language code and translate their UI too.
String translate(String key, AppLanguage language) {
  if (language == AppLanguage.chinese) return key;
  return _translations[key]?[language.code] ?? key;
}

String translateMessage(String message, AppLanguage language) {
  final exact = translate(message, language);
  if (exact != message) return exact;
  for (final key in _translations.keys) {
    if (key.endsWith('：') && message.startsWith(key)) {
      return '${translate(key, language)}${message.substring(key.length)}';
    }
  }
  return message;
}

class AppLanguageScope extends InheritedWidget {
  const AppLanguageScope({
    super.key,
    required this.language,
    required this.onChanged,
    required super.child,
  });

  final AppLanguage language;
  final ValueChanged<AppLanguage> onChanged;

  static AppLanguageScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLanguageScope>();

  @override
  bool updateShouldNotify(AppLanguageScope oldWidget) =>
      language != oldWidget.language;
}

extension AppLanguageText on BuildContext {
  String tr(String key) => translate(
    key,
    AppLanguageScope.maybeOf(this)?.language ?? AppLanguage.chinese,
  );

  String trMessage(String message) => translateMessage(
    message,
    AppLanguageScope.maybeOf(this)?.language ?? AppLanguage.chinese,
  );

  AppLanguage get appLanguage =>
      AppLanguageScope.maybeOf(this)?.language ?? AppLanguage.chinese;

  ValueChanged<AppLanguage> get changeLanguage =>
      AppLanguageScope.maybeOf(this)?.onChanged ?? (_) {};
}

class LanguageMenu extends StatelessWidget {
  const LanguageMenu({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppLanguageScope.maybeOf(context);
    final language = scope?.language ?? AppLanguage.chinese;
    return PopupMenuButton<AppLanguage>(
      tooltip: 'Language / 语言',
      initialValue: language,
      onSelected: scope?.onChanged,
      icon: const Icon(Icons.language_rounded),
      color: const Color(0xFF24344A),
      itemBuilder: (context) => [
        for (final item in AppLanguage.values)
          PopupMenuItem(value: item, child: Text(item.label)),
      ],
    );
  }
}

const _translations = <String, Map<String, String>>{
  '退出软件': {
    'id': 'Keluar dari aplikasi',
    'vi': 'Thoát ứng dụng',
    'th': 'ออกจากโปรแกรม',
    'en': 'Exit application',
  },
  'HVideo 收银系统': {
    'id': 'Sistem Kasir HVideo',
    'vi': 'Hệ thống thu ngân HVideo',
    'th': 'ระบบแคชเชียร์ HVideo',
    'en': 'HVideo Cashier System',
  },
  '员工账号登录': {
    'id': 'Login akun karyawan',
    'vi': 'Đăng nhập tài khoản nhân viên',
    'th': 'เข้าสู่ระบบพนักงาน',
    'en': 'Employee login',
  },
  '登录账号/工号': {
    'id': 'Akun/Nomor karyawan',
    'vi': 'Tài khoản/Mã nhân viên',
    'th': 'บัญชี/รหัสพนักงาน',
    'en': 'Account/Employee No.',
  },
  '请输入登录账号': {
    'id': 'Masukkan akun login',
    'vi': 'Nhập tài khoản đăng nhập',
    'th': 'กรุณาใส่บัญชีเข้าสู่ระบบ',
    'en': 'Enter login account',
  },
  '密码': {
    'id': 'Kata sandi',
    'vi': 'Mật khẩu',
    'th': 'รหัสผ่าน',
    'en': 'Password',
  },
  '请输入密码': {
    'id': 'Masukkan kata sandi',
    'vi': 'Nhập mật khẩu',
    'th': 'กรุณาใส่รหัสผ่าน',
    'en': 'Enter password',
  },
  '班次': {'id': 'Shift', 'vi': 'Ca làm việc', 'th': 'กะทำงาน', 'en': 'Shift'},
  '白班 12:00-00:00': {
    'id': 'Shift siang 12:00-00:00',
    'vi': 'Ca ngày 12:00-00:00',
    'th': 'กะกลางวัน 12:00-00:00',
    'en': 'Day shift 12:00-00:00',
  },
  '夜班 00:00-12:00': {
    'id': 'Shift malam 00:00-12:00',
    'vi': 'Ca đêm 00:00-12:00',
    'th': 'กะกลางคืน 00:00-12:00',
    'en': 'Night shift 00:00-12:00',
  },
  '全天班': {
    'id': 'Sehari penuh',
    'vi': 'Cả ngày',
    'th': 'เต็มวัน',
    'en': 'Full day',
  },
  '登录': {'id': 'Masuk', 'vi': 'Đăng nhập', 'th': 'เข้าสู่ระบบ', 'en': 'Log in'},
  '正在登录...': {
    'id': 'Sedang masuk...',
    'vi': 'Đang đăng nhập...',
    'th': 'กำลังเข้าสู่ระบบ...',
    'en': 'Signing in...',
  },
  '正在连接服务器': {
    'id': 'Menghubungkan ke server',
    'vi': 'Đang kết nối máy chủ',
    'th': 'กำลังเชื่อมต่อเซิร์ฟเวอร์',
    'en': 'Connecting to server',
  },
  '已连接服务器': {
    'id': 'Server terhubung',
    'vi': 'Đã kết nối máy chủ',
    'th': 'เชื่อมต่อเซิร์ฟเวอร์แล้ว',
    'en': 'Server connected',
  },
  '未连接服务器': {
    'id': 'Server tidak terhubung',
    'vi': 'Chưa kết nối máy chủ',
    'th': 'ไม่ได้เชื่อมต่อเซิร์ฟเวอร์',
    'en': 'Server disconnected',
  },
  '重新连接': {
    'id': 'Hubungkan lagi',
    'vi': 'Kết nối lại',
    'th': 'เชื่อมต่อใหม่',
    'en': 'Reconnect',
  },
  '正在查找服务器': {
    'id': 'Mencari server',
    'vi': 'Đang tìm máy chủ',
    'th': 'กำลังค้นหาเซิร์ฟเวอร์',
    'en': 'Finding server',
  },
  '未找到服务器，请确认服务已启动且网络可达': {
    'id': 'Tidak menemukan server. Periksa layanan dan jaringan.',
    'vi': 'Không tìm thấy máy chủ. Hãy kiểm tra dịch vụ và mạng.',
    'th': 'ไม่พบเซิร์ฟเวอร์ โปรดตรวจสอบบริการและเครือข่าย',
    'en': 'Server not found. Check that it is running and reachable.',
  },
  '自动查找失败，请点击重新连接': {
    'id': 'Pencarian gagal, klik Hubungkan lagi',
    'vi': 'Tự động tìm thất bại, hãy bấm Kết nối lại',
    'th': 'ค้นหาอัตโนมัติล้มเหลว กดเชื่อมต่อใหม่',
    'en': 'Automatic discovery failed. Click Reconnect.',
  },
  '服务器响应超时，请检查服务、端口、防火墙和路由': {
    'id':
        'Respons server habis waktu. Periksa layanan, port, firewall, dan perutean.',
    'vi':
        'Máy chủ phản hồi quá thời gian. Kiểm tra dịch vụ, cổng, tường lửa và định tuyến.',
    'th':
        'เซิร์ฟเวอร์ตอบกลับหมดเวลา โปรดตรวจสอบบริการ พอร์ต ไฟร์วอลล์ และเส้นทางเครือข่าย',
    'en':
        'Server response timed out. Check the service, port, firewall, and routing.',
  },
  '无法连接服务器，请检查网络、端口和监听地址': {
    'id':
        'Tidak dapat terhubung ke server. Periksa jaringan, port, dan alamat dengar.',
    'vi':
        'Không thể kết nối máy chủ. Kiểm tra mạng, cổng và địa chỉ lắng nghe.',
    'th':
        'เชื่อมต่อเซิร์ฟเวอร์ไม่ได้ โปรดตรวจสอบเครือข่าย พอร์ต และที่อยู่รับฟัง',
    'en':
        'Cannot connect to the server. Check the network, port, and listen address.',
  },
  '服务器已连接，但返回错误状态，请检查服务器版本': {
    'id':
        'Server terhubung tetapi mengembalikan status error. Periksa versi server.',
    'vi':
        'Đã kết nối máy chủ nhưng máy chủ trả về trạng thái lỗi. Hãy kiểm tra phiên bản máy chủ.',
    'th':
        'เชื่อมต่อเซิร์ฟเวอร์แล้ว แต่ได้รับสถานะผิดพลาด โปรดตรวจสอบเวอร์ชันเซิร์ฟเวอร์',
    'en':
        'The server is reachable but returned an error status. Check the server version.',
  },
  '服务器已连接，但接口协议不匹配，请更新服务器': {
    'id': 'Server terhubung tetapi protokol API tidak cocok. Perbarui server.',
    'vi':
        'Đã kết nối máy chủ nhưng giao thức API không tương thích. Hãy cập nhật máy chủ.',
    'th':
        'เชื่อมต่อเซิร์ฟเวอร์แล้ว แต่โปรโตคอล API ไม่ตรงกัน โปรดอัปเดตเซิร์ฟเวอร์',
    'en':
        'The server is reachable but the API protocol does not match. Update the server.',
  },
  '服务器配置文件格式错误，请修正后点击重新连接': {
    'id':
        'Format file konfigurasi server salah. Perbaiki lalu klik Hubungkan lagi.',
    'vi':
        'Định dạng tệp cấu hình máy chủ không đúng. Hãy sửa rồi bấm Kết nối lại.',
    'th':
        'รูปแบบไฟล์กำหนดค่าเซิร์ฟเวอร์ไม่ถูกต้อง โปรดแก้ไขแล้วกดเชื่อมต่อใหม่',
    'en': 'The server config file is invalid. Fix it, then click Reconnect.',
  },
  '无法读取本机网络配置，请点击重新连接': {
    'id':
        'Tidak dapat membaca konfigurasi jaringan lokal. Klik Hubungkan lagi.',
    'vi': 'Không thể đọc cấu hình mạng cục bộ. Hãy bấm Kết nối lại.',
    'th': 'อ่านการกำหนดค่าเครือข่ายในเครื่องไม่ได้ โปรดกดเชื่อมต่อใหม่',
    'en': 'The local network configuration could not be read. Click Reconnect.',
  },
  '退出登录': {
    'id': 'Keluar',
    'vi': 'Đăng xuất',
    'th': 'ออกจากระบบ',
    'en': 'Log out',
  },
  '收银系统': {
    'id': 'Sistem kasir',
    'vi': 'Hệ thống thu ngân',
    'th': 'ระบบแคชเชียร์',
    'en': 'Cashier',
  },
  '前台收银': {
    'id': 'Kasir depan',
    'vi': 'Thu ngân',
    'th': 'แคชเชียร์หน้าร้าน',
    'en': 'Front desk',
  },
  '预定管理': {
    'id': 'Reservasi',
    'vi': 'Quản lý đặt chỗ',
    'th': 'จัดการการจอง',
    'en': 'Reservations',
  },
  '会员管理': {
    'id': 'Anggota',
    'vi': 'Quản lý hội viên',
    'th': 'จัดการสมาชิก',
    'en': 'Members',
  },
  '库存管理': {
    'id': 'Persediaan',
    'vi': 'Quản lý kho',
    'th': 'จัดการคลังสินค้า',
    'en': 'Inventory',
  },
  '财务报表': {
    'id': 'Laporan keuangan',
    'vi': 'Báo cáo tài chính',
    'th': 'รายงานการเงิน',
    'en': 'Finance',
  },
  '基础设置': {
    'id': 'Pengaturan dasar',
    'vi': 'Cài đặt cơ bản',
    'th': 'การตั้งค่าพื้นฐาน',
    'en': 'Basic settings',
  },
  '系统管理': {
    'id': 'Manajemen sistem',
    'vi': 'Quản lý hệ thống',
    'th': 'จัดการระบบ',
    'en': 'System',
  },
  '全部类型': {
    'id': 'Semua tipe',
    'vi': 'Tất cả loại',
    'th': 'ทุกประเภท',
    'en': 'All types',
  },
  '全部\n区域': {
    'id': 'Semua\narea',
    'vi': 'Tất cả\nkhu vực',
    'th': 'ทุก\nพื้นที่',
    'en': 'All\nareas',
  },
  '搜索房间': {
    'id': 'Cari ruangan',
    'vi': 'Tìm phòng',
    'th': 'ค้นหาห้อง',
    'en': 'Search rooms',
  },
  '刷新': {'id': 'Segarkan', 'vi': 'Làm mới', 'th': 'รีเฟรช', 'en': 'Refresh'},
  '结账台': {
    'id': 'Kasir pembayaran',
    'vi': 'Quầy thanh toán',
    'th': 'เคาน์เตอร์ชำระเงิน',
    'en': 'Checkout desk',
  },
  '总房间': {
    'id': 'Total kamar',
    'vi': 'Tổng số phòng',
    'th': 'ห้องทั้งหมด',
    'en': 'Total rooms',
  },
  '空闲': {'id': 'Kosong', 'vi': 'Trống', 'th': 'ว่าง', 'en': 'Available'},
  '预订': {'id': 'Dipesan', 'vi': 'Đã đặt', 'th': 'จองแล้ว', 'en': 'Reserved'},
  '使用': {
    'id': 'Digunakan',
    'vi': 'Đang sử dụng',
    'th': 'กำลังใช้',
    'en': 'In use',
  },
  '维护': {
    'id': 'Pemeliharaan',
    'vi': 'Bảo trì',
    'th': 'บำรุงรักษา',
    'en': 'Maintenance',
  },
  '在线': {'id': 'Online', 'vi': 'Trực tuyến', 'th': 'ออนไลน์', 'en': 'Online'},
  '离线': {
    'id': 'Offline',
    'vi': 'Ngoại tuyến',
    'th': 'ออฟไลน์',
    'en': 'Offline',
  },
  '可开房 / 可预订': {
    'id': 'Bisa buka / reservasi',
    'vi': 'Có thể mở / đặt phòng',
    'th': 'เปิด/จองได้',
    'en': 'Available to open / reserve',
  },
  '房间使用中': {
    'id': 'Kamar sedang digunakan',
    'vi': 'Phòng đang sử dụng',
    'th': 'กำลังใช้ห้อง',
    'en': 'Room in use',
  },
  '维护中': {
    'id': 'Dalam pemeliharaan',
    'vi': 'Đang bảo trì',
    'th': 'กำลังบำรุงรักษา',
    'en': 'Under maintenance',
  },
  '终端在线': {
    'id': 'Terminal online',
    'vi': 'Thiết bị trực tuyến',
    'th': 'เทอร์มินัลออนไลน์',
    'en': 'Terminal online',
  },
  '终端离线': {
    'id': 'Terminal offline',
    'vi': 'Thiết bị ngoại tuyến',
    'th': 'เทอร์มินัลออฟไลน์',
    'en': 'Terminal offline',
  },
  '请选择包房': {
    'id': 'Pilih kamar',
    'vi': 'Hãy chọn phòng',
    'th': 'โปรดเลือกห้อง',
    'en': 'Select a room',
  },
  '包厢详情': {
    'id': 'Detail kamar',
    'vi': 'Chi tiết phòng',
    'th': 'รายละเอียดห้อง',
    'en': 'Room details',
  },
  '点单结账': {
    'id': 'Pesan & bayar',
    'vi': 'Gọi món & thanh toán',
    'th': 'สั่งและชำระเงิน',
    'en': 'Order & checkout',
  },
  '开房': {
    'id': 'Buka kamar',
    'vi': 'Mở phòng',
    'th': 'เปิดห้อง',
    'en': 'Open room',
  },
  '打印': {'id': 'Cetak', 'vi': 'In', 'th': 'พิมพ์', 'en': 'Print'},
  '打印账单': {
    'id': 'Cetak tagihan',
    'vi': 'In hóa đơn',
    'th': 'พิมพ์บิล',
    'en': 'Print bill',
  },
  '点单': {'id': 'Pesan', 'vi': 'Gọi món', 'th': 'สั่งอาหาร', 'en': 'Order'},
  '结账': {'id': 'Bayar', 'vi': 'Thanh toán', 'th': 'ชำระเงิน', 'en': 'Checkout'},
  '区域': {'id': 'Area', 'vi': 'Khu vực', 'th': 'พื้นที่', 'en': 'Area'},
  '类型': {'id': 'Tipe', 'vi': 'Loại', 'th': 'ประเภท', 'en': 'Type'},
  '终端': {
    'id': 'Terminal',
    'vi': 'Thiết bị',
    'th': 'เทอร์มินัล',
    'en': 'Terminal',
  },
  '房间 IP': {
    'id': 'IP kamar',
    'vi': 'IP phòng',
    'th': 'IP ห้อง',
    'en': 'Room IP',
  },
  '房间计费': {
    'id': 'Biaya kamar',
    'vi': 'Tính phí phòng',
    'th': 'ค่าห้อง',
    'en': 'Room billing',
  },
  '刷新计费': {
    'id': 'Segarkan tagihan',
    'vi': 'Làm mới tính phí',
    'th': 'รีเฟรชค่าบริการ',
    'en': 'Refresh billing',
  },
  '点单信息': {
    'id': 'Informasi pesanan',
    'vi': 'Thông tin món',
    'th': 'ข้อมูลรายการ',
    'en': 'Order information',
  },
  '暂无点单信息': {
    'id': 'Belum ada pesanan',
    'vi': 'Chưa có món',
    'th': 'ยังไม่มีรายการ',
    'en': 'No order information',
  },
  '暂无计费': {
    'id': 'Belum ada biaya',
    'vi': 'Chưa tính phí',
    'th': 'ยังไม่มีค่าบริการ',
    'en': 'No billing',
  },
  '开始时间：': {
    'id': 'Mulai: ',
    'vi': 'Bắt đầu: ',
    'th': 'เริ่ม: ',
    'en': 'Start: ',
  },
  '结束时间：': {
    'id': 'Selesai: ',
    'vi': 'Kết thúc: ',
    'th': 'สิ้นสุด: ',
    'en': 'End: ',
  },
  '消费时长：': {
    'id': 'Durasi: ',
    'vi': 'Thời lượng: ',
    'th': 'ระยะเวลา: ',
    'en': 'Duration: ',
  },
  '计费类型：': {
    'id': 'Jenis biaya: ',
    'vi': 'Loại tính phí: ',
    'th': 'ประเภทค่าบริการ: ',
    'en': 'Billing type: ',
  },
  '标记完成失败，请重试': {
    'id': 'Gagal menyelesaikan, coba lagi',
    'vi': 'Đánh dấu hoàn tất thất bại, hãy thử lại',
    'th': 'ทำเครื่องหมายเสร็จไม่สำเร็จ ลองอีกครั้ง',
    'en': 'Could not mark complete. Try again.',
  },
  '正在提交': {
    'id': 'Mengirim',
    'vi': 'Đang gửi',
    'th': 'กำลังส่ง',
    'en': 'Submitting',
  },
  '标记完成': {
    'id': 'Tandai selesai',
    'vi': 'Đánh dấu hoàn tất',
    'th': 'ทำเครื่องหมายเสร็จ',
    'en': 'Mark complete',
  },
  '完成': {
    'id': 'Selesai',
    'vi': 'Hoàn tất',
    'th': 'เสร็จสิ้น',
    'en': 'Complete',
  },
  '呼叫服务': {
    'id': 'Panggil layanan',
    'vi': 'Gọi dịch vụ',
    'th': 'เรียกบริการ',
    'en': 'Call service',
  },
  '送杯子': {
    'id': 'Antar gelas',
    'vi': 'Mang ly',
    'th': 'นำแก้ว',
    'en': 'Bring cups',
  },
  '清洁': {
    'id': 'Bersihkan',
    'vi': 'Vệ sinh',
    'th': 'ทำความสะอาด',
    'en': 'Cleaning',
  },
  '买单': {
    'id': 'Minta tagihan',
    'vi': 'Gọi thanh toán',
    'th': 'เรียกเก็บเงิน',
    'en': 'Request bill',
  },
  '送冰块': {
    'id': 'Antar es',
    'vi': 'Mang đá',
    'th': 'นำน้ำแข็ง',
    'en': 'Bring ice',
  },
  '共': {'id': 'total ', 'vi': 'tổng ', 'th': 'รวม ', 'en': 'total '},
  '条，点击查看': {
    'id': ' panggilan, klik untuk melihat',
    'vi': ' yêu cầu, bấm để xem',
    'th': ' รายการ คลิกเพื่อดู',
    'en': ' calls, click to view',
  },
  '登录失败：': {
    'id': 'Login gagal: ',
    'vi': 'Đăng nhập thất bại: ',
    'th': 'เข้าสู่ระบบล้มเหลว: ',
    'en': 'Login failed: ',
  },
  '加载包房失败：': {
    'id': 'Gagal memuat kamar: ',
    'vi': 'Tải phòng thất bại: ',
    'th': 'โหลดห้องไม่สำเร็จ: ',
    'en': 'Failed to load rooms: ',
  },
  '呼叫列表同步失败，正在重试': {
    'id': 'Sinkronisasi panggilan gagal, mencoba lagi',
    'vi': 'Đồng bộ yêu cầu thất bại, đang thử lại',
    'th': 'ซิงค์รายการเรียกไม่สำเร็จ กำลังลองใหม่',
    'en': 'Call list sync failed, retrying',
  },
  '无法连接服务器：': {
    'id': 'Tidak dapat terhubung ke server: ',
    'vi': 'Không thể kết nối máy chủ: ',
    'th': 'เชื่อมต่อเซิร์ฟเวอร์ไม่ได้: ',
    'en': 'Unable to connect to server: ',
  },
  '服务器返回了无法解析的数据': {
    'id': 'Server mengembalikan data yang tidak dapat dibaca',
    'vi': 'Máy chủ trả về dữ liệu không thể phân tích',
    'th': 'เซิร์ฟเวอร์ส่งข้อมูลที่อ่านไม่ได้',
    'en': 'The server returned unreadable data',
  },
  '服务器：': {
    'id': 'Server: ',
    'vi': 'Máy chủ: ',
    'th': 'เซิร์ฟเวอร์: ',
    'en': 'Server: ',
  },
  '等待数据': {
    'id': 'Menunggu data',
    'vi': 'Đang chờ dữ liệu',
    'th': 'กำลังรอข้อมูล',
    'en': 'Waiting for data',
  },
  '没有符合条件的包房': {
    'id': 'Tidak ada ruangan yang cocok',
    'vi': 'Không có phòng phù hợp',
    'th': 'ไม่มีห้องที่ตรงเงื่อนไข',
    'en': 'No matching rooms',
  },
  '重新加载': {
    'id': 'Muat ulang',
    'vi': 'Tải lại',
    'th': 'โหลดใหม่',
    'en': 'Reload',
  },
  '当前账号未授权任何模块，请联系管理员': {
    'id': 'Akun ini tidak memiliki izin modul. Hubungi administrator.',
    'vi': 'Tài khoản chưa được cấp quyền. Hãy liên hệ quản trị viên.',
    'th': 'บัญชีนี้ไม่มีสิทธิ์โมดูล โปรดติดต่อผู้ดูแล',
    'en': 'This account has no module permissions. Contact an administrator.',
  },
  '返回房间': {
    'id': 'Kembali ke kamar',
    'vi': 'Quay lại phòng',
    'th': 'กลับไปที่ห้อง',
    'en': 'Back to rooms',
  },
  '更多房间操作': {
    'id': 'Operasi kamar lainnya',
    'vi': 'Thao tác phòng khác',
    'th': 'การทำงานเพิ่มเติมของห้อง',
    'en': 'More room actions',
  },
  '修改密码': {
    'id': 'Ubah kata sandi',
    'vi': 'Đổi mật khẩu',
    'th': 'เปลี่ยนรหัสผ่าน',
    'en': 'Change password',
  },
  '工号': {
    'id': 'Nomor karyawan',
    'vi': 'Mã nhân viên',
    'th': 'รหัสพนักงาน',
    'en': 'Employee number',
  },
  '请输入工号': {
    'id': 'Masukkan nomor karyawan',
    'vi': 'Nhập mã nhân viên',
    'th': 'กรอกรหัสพนักงาน',
    'en': 'Enter employee number',
  },
  '旧密码': {
    'id': 'Kata sandi lama',
    'vi': 'Mật khẩu cũ',
    'th': 'รหัสผ่านเดิม',
    'en': 'Current password',
  },
  '请输入旧密码': {
    'id': 'Masukkan kata sandi lama',
    'vi': 'Nhập mật khẩu cũ',
    'th': 'กรอกรหัสผ่านเดิม',
    'en': 'Enter current password',
  },
  '新密码（4–8位数字或字母）': {
    'id': 'Kata sandi baru (4–8 huruf atau angka)',
    'vi': 'Mật khẩu mới (4–8 chữ cái hoặc chữ số)',
    'th': 'รหัสผ่านใหม่ (ตัวอักษรหรือตัวเลข 4–8 ตัว)',
    'en': 'New password (4–8 letters or digits)',
  },
  '密码必须为4–8位数字或字母': {
    'id': 'Kata sandi harus terdiri dari 4–8 huruf atau angka',
    'vi': 'Mật khẩu phải gồm 4–8 chữ cái hoặc chữ số',
    'th': 'รหัสผ่านต้องมีตัวอักษรหรือตัวเลข 4–8 ตัว',
    'en': 'Password must contain 4–8 letters or digits',
  },
  '密码已修改，请使用新密码登录': {
    'id': 'Kata sandi diubah. Masuk dengan kata sandi baru.',
    'vi': 'Đã đổi mật khẩu. Đăng nhập bằng mật khẩu mới.',
    'th': 'เปลี่ยนรหัสผ่านแล้ว โปรดเข้าสู่ระบบด้วยรหัสผ่านใหม่',
    'en': 'Password changed. Log in with the new password.',
  },
  '保存': {'id': 'Simpan', 'vi': 'Lưu', 'th': 'บันทึก', 'en': 'Save'},
  '业务页面加载失败，请重新加载': {
    'id': 'Halaman gagal dimuat. Muat ulang.',
    'vi': 'Không tải được trang. Vui lòng tải lại.',
    'th': 'โหลดหน้าไม่สำเร็จ โปรดโหลดใหม่',
    'en': 'The page failed to load. Please reload.',
  },
  '业务页面不可用，请确认服务器已更新后重试': {
    'id': 'Halaman tidak tersedia. Perbarui server lalu coba lagi.',
    'vi': 'Trang không khả dụng. Cập nhật máy chủ rồi thử lại.',
    'th': 'หน้าไม่พร้อมใช้งาน โปรดอัปเดตเซิร์ฟเวอร์แล้วลองใหม่',
    'en': 'Page unavailable. Update the server and retry.',
  },
  '待处理服务呼叫': {
    'id': 'Panggilan layanan tertunda',
    'vi': 'Yêu cầu dịch vụ đang chờ',
    'th': 'การเรียกบริการที่รอดำเนินการ',
    'en': 'Pending service calls',
  },
  '暂无待处理呼叫': {
    'id': 'Tidak ada panggilan tertunda',
    'vi': 'Không có yêu cầu đang chờ',
    'th': 'ไม่มีการเรียกที่รอดำเนินการ',
    'en': 'No pending calls',
  },
  '关闭': {'id': 'Tutup', 'vi': 'Đóng', 'th': 'ปิด', 'en': 'Close'},
  '正在加载模块…': {
    'id': 'Memuat modul…',
    'vi': 'Đang tải mô-đun…',
    'th': 'กำลังโหลดโมดูล…',
    'en': 'Loading module…',
  },
  '模块页面加载失败，请确认服务器在线后重试': {
    'id': 'Gagal memuat modul. Periksa server lalu coba lagi.',
    'vi': 'Tải mô-đun thất bại. Hãy kiểm tra máy chủ rồi thử lại.',
    'th': 'โหลดโมดูลไม่สำเร็จ ตรวจสอบเซิร์ฟเวอร์แล้วลองใหม่',
    'en': 'Module failed to load. Check the server and try again.',
  },
  '无法启动内嵌页面，请确认已安装 Microsoft Edge WebView2 Runtime 后重试': {
    'id':
        'Tidak dapat memulai halaman. Instal Microsoft Edge WebView2 Runtime lalu coba lagi.',
    'vi':
        'Không thể khởi động trang. Hãy cài Microsoft Edge WebView2 Runtime rồi thử lại.',
    'th':
        'เริ่มหน้าในตัวไม่ได้ โปรดติดตั้ง Microsoft Edge WebView2 Runtime แล้วลองใหม่',
    'en':
        'Could not start the embedded page. Install Microsoft Edge WebView2 Runtime and try again.',
  },
  '模块页面未完成加载，请确认服务器连接后重试': {
    'id': 'Modul belum selesai dimuat. Periksa koneksi server lalu coba lagi.',
    'vi': 'Mô-đun chưa tải xong. Hãy kiểm tra kết nối máy chủ rồi thử lại.',
    'th': 'โมดูลโหลดไม่เสร็จ ตรวจสอบการเชื่อมต่อแล้วลองใหม่',
    'en':
        'The module did not finish loading. Check the server connection and try again.',
  },
  '页面已离开收银模块，请重新加载': {
    'id': 'Halaman meninggalkan modul kasir. Muat ulang.',
    'vi': 'Trang đã rời mô-đun thu ngân. Hãy tải lại.',
    'th': 'หน้าออกจากโมดูลแคชเชียร์ โปรดโหลดใหม่',
    'en': 'The page left the cashier module. Reload it.',
  },
  '模块切换失败，请重新加载': {
    'id': 'Gagal beralih modul. Muat ulang.',
    'vi': 'Chuyển mô-đun thất bại. Hãy tải lại.',
    'th': 'สลับโมดูลไม่สำเร็จ โปรดโหลดใหม่',
    'en': 'Module switch failed. Reload it.',
  },
  '提交中': {
    'id': 'Mengirim',
    'vi': 'Đang gửi',
    'th': 'กำลังส่ง',
    'en': 'Submitting',
  },
};
