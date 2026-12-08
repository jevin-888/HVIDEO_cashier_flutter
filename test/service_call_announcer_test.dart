import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hvideo_cashier/src/i18n/app_localization.dart';
import 'package:hvideo_cashier/src/models/service_call.dart';
import 'package:hvideo_cashier/src/services/service_call_announcer.dart';
import 'package:hvideo_cashier/src/services/offline_speech_synthesizer.dart';
import 'package:hvideo_cashier/src/services/online_speech_synthesizer.dart';
import 'package:hvideo_cashier/src/services/speech_failure.dart';

class FakeOnline extends OnlineSpeechSynthesizer {
  Object? failure;
  Uint8List? audio;
  Completer<Uint8List?>? pending;
  bool stopped = false;
  @override
  Future<Uint8List?> synthesize(String text, String language) async {
    if (failure != null) throw failure!;
    return pending?.future ?? audio;
  }

  @override
  void dispose() => stopped = true;
}

class FakeSynthesizer extends OfflineSpeechSynthesizer {
  final calls = <String>[];
  final started = Completer<void>();
  Completer<Uint8List>? pending;
  bool fail = false;
  bool stopped = false;

  @override
  Future<Uint8List> synthesize(String text, String language) async {
    calls.add('$language:$text');
    if (!started.isCompleted) started.complete();
    if (fail) throw StateError('unavailable');
    return pending?.future ?? Uint8List.fromList([1, 2]);
  }

  @override
  void dispose() => stopped = true;
}

const call = ServiceCall(
  id: 'call-1',
  roomId: 'room-1',
  roomName: 'VIP 101',
  callType: 'ice',
  callNote: '',
  status: 0,
  createdAt: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('hvideo_cashier/window');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final messages = <MethodCall>[];
  setUp(() {
    messages.clear();
    messenger.setMockMethodCallHandler(channel, (message) async {
      messages.add(message);
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('在线成功只播放在线音频，不重复调用系统和离线', () async {
    final local = FakeSynthesizer();
    final online = FakeOnline()..audio = Uint8List.fromList([8, 9]);
    final announcer = ServiceCallAnnouncer(
      synthesizer: local,
      online: online,
      log: (_, _) {},
    );
    await announcer.announce(
      call,
      roomName: '101',
      serviceName: '送冰块',
      language: AppLanguage.indonesian,
    );
    expect(messages.map((m) => m.method), ['playServiceCallAudio']);
    expect(messages.single.arguments, [8, 9]);
    expect(local.calls, isEmpty);
    announcer.dispose();
  });

  test('在线失败先用系统语音，缺语音后离线，不误报系统提示音', () async {
    final local = FakeSynthesizer();
    final online = FakeOnline()
      ..failure = const SpeechFailure('online_http_failed', statusCode: 401);
    final logs = <Map<String, Object?>>[];
    messenger.setMockMethodCallHandler(channel, (message) async {
      messages.add(message);
      if (message.method == 'speakServiceCall') {
        throw PlatformException(code: 'speech_unavailable');
      }
      return null;
    });
    final announcer = ServiceCallAnnouncer(
      synthesizer: local,
      online: online,
      log: (event, data) => logs.add({'event': event, ...data}),
    );
    await announcer.announce(
      call,
      roomName: '101',
      serviceName: '送冰块',
      language: AppLanguage.indonesian,
    );
    expect(messages.map((m) => m.method), [
      'speakServiceCall',
      'playServiceCallAudio',
    ]);
    expect(local.calls, ['id:101, Antar es']);
    expect(logs.first['httpStatus'], 401);
    expect(logs.last['event'], 'speech.offline');
    expect(logs.toString(), isNot(contains('Antar es')));
    announcer.dispose();
  });

  test('在线音频播放拒绝后仍回退到本机语音', () async {
    final online = FakeOnline()..audio = Uint8List.fromList([8, 9]);
    messenger.setMockMethodCallHandler(channel, (message) async {
      messages.add(message);
      if (message.method == 'playServiceCallAudio') {
        throw PlatformException(code: 'speech_audio_failed');
      }
      return null;
    });
    final announcer = ServiceCallAnnouncer(
      online: online,
      synthesizer: FakeSynthesizer(),
      log: (_, _) {},
    );
    await announcer.announce(
      call,
      roomName: '101',
      serviceName: '送冰块',
      language: AppLanguage.english,
    );
    expect(messages.map((m) => m.method), [
      'playServiceCallAudio',
      'speakServiceCall',
    ]);
    announcer.dispose();
  });

  test('退出关闭在线请求并丢弃迟到响应，不再回退或播放', () async {
    final online = FakeOnline()..pending = Completer<Uint8List?>();
    final local = FakeSynthesizer();
    final announcer = ServiceCallAnnouncer(
      online: online,
      synthesizer: local,
      log: (_, _) {},
    );
    final pending = announcer.announce(
      call,
      roomName: '101',
      serviceName: '送冰块',
      language: AppLanguage.indonesian,
    );
    await Future<void>.delayed(Duration.zero);
    announcer.dispose();
    online.pending!.complete(Uint8List.fromList([8, 9]));
    await pending;
    expect(online.stopped, true);
    expect(local.calls, isEmpty);
    expect(messages.map((m) => m.method), ['stopServiceCallSpeech']);
  });

  test('五语五服务实际离线合成，文本正确且每种语言下音频互不相同', () async {
    final synth = OfflineSpeechSynthesizer(
      directory: Directory('third_party/espeak-ng').absolute.path,
    );
    final spoken = <String>[];
    final audio = <String>[];
    messenger.setMockMethodCallHandler(channel, (message) async {
      if (message.method == 'speakServiceCall') {
        spoken.add(message.arguments['text'] as String);
        throw PlatformException(code: 'speech_unavailable');
      }
      if (message.method == 'playServiceCallAudio') {
        audio.add(base64Encode(message.arguments as Uint8List));
      }
      return null;
    });
    final announcer = ServiceCallAnnouncer(synthesizer: synth, log: (_, _) {});
    addTearDown(announcer.dispose);
    const services = {
      'svc-call': '呼叫 panggil',
      'svc-cup': '杯子 Gersih',
      'svc-clean': '清洁 Bersih',
      'svc-bill': '买单 Tagihan',
      'svc-ice': '冰块 Es',
    };
    final expected = {
      AppLanguage.chinese: ['呼叫服务', '送杯子', '清洁', '买单', '送冰块'],
      AppLanguage.indonesian: [
        'Panggil layanan',
        'Antar gelas',
        'Bersihkan',
        'Minta tagihan',
        'Antar es',
      ],
      AppLanguage.vietnamese: [
        'Gọi dịch vụ',
        'Mang ly',
        'Vệ sinh',
        'Gọi thanh toán',
        'Mang đá',
      ],
      AppLanguage.thai: [
        'เรียกบริการ',
        'นำแก้ว',
        'ทำความสะอาด',
        'เรียกเก็บเงิน',
        'นำน้ำแข็ง',
      ],
      AppLanguage.english: [
        'Call service',
        'Bring cups',
        'Cleaning',
        'Request bill',
        'Bring ice',
      ],
    };
    for (final language in AppLanguage.values) {
      spoken.clear();
      audio.clear();
      for (final entry in services.entries) {
        await announcer.announce(
          ServiceCall.fromJson({
            'id': entry.key,
            'roomId': 'room-1',
            'callType': entry.key,
          }),
          roomName: '101',
          serviceName: entry.value,
          language: language,
        );
      }
      final separator = language == AppLanguage.chinese ? '，' : ', ';
      expect(
        spoken,
        expected[language]!.map((name) => '101$separator$name').toList(),
      );
      expect(audio.toSet().length, 5, reason: language.code);
    }
  }, skip: !Platform.isWindows);

  test('自定义服务保留后台名称与备注，不被替换为某种标准服务', () async {
    final announcer = ServiceCallAnnouncer(log: (_, _) {});
    await announcer.announce(
      ServiceCall.fromJson({
        'id': 'custom-call',
        'roomId': 'room-1',
        'callType': 'custom-towel',
        'callNote': 'Dua handuk',
      }),
      roomName: 'VIP 102',
      serviceName: 'Antar handuk',
      language: AppLanguage.indonesian,
    );
    expect(
      messages.single.arguments['text'],
      'VIP 102, Antar handuk, Dua handuk',
    );
    announcer.dispose();
  });

  test('标准编号被后台改为其他服务时仍读实际内容', () {
    expect(spokenServiceName('svc-call', '呼叫经理'), '呼叫经理');
    expect(spokenServiceName('svc-cup', '送毛巾'), '送毛巾');
    expect(spokenServiceName('svc-cup', 'Antar handuk'), 'Antar handuk');
    expect(spokenServiceName('svc-cup', '杯子 Gersih'), '送杯子');
    expect(spokenServiceName('svc-ice', 'svc-ice'), '送冰块');
  });

  test('按服务器真实 svc 编号区分五种服务，混合后台名称不影响印尼语内容', () async {
    final synth = FakeSynthesizer();
    messenger.setMockMethodCallHandler(channel, (message) async {
      if (message.method == 'speakServiceCall') {
        throw PlatformException(code: 'speech_unavailable');
      }
      return null;
    });
    final announcer = ServiceCallAnnouncer(synthesizer: synth, log: (_, _) {});
    for (final (id, name, spoken) in [
      ('svc-call', '呼叫 panggil', 'Panggil layanan'),
      ('svc-cup', '杯子 Gersih', 'Antar gelas'),
      ('svc-clean', '清洁 Bersih', 'Bersihkan'),
      ('svc-bill', '买单 Tagihan', 'Minta tagihan'),
      ('svc-ice', '冰块 Es', 'Antar es'),
    ]) {
      await announcer.announce(
        ServiceCall.fromJson({'id': id, 'roomId': 'room-1', 'callType': id}),
        roomName: '101',
        serviceName: name,
        language: AppLanguage.indonesian,
      );
      expect(synth.calls.last, 'id:101, $spoken');
    }
    expect(synth.calls.toSet(), hasLength(5));
    announcer.dispose();
  });

  test('播报房间原名和对应页面语言的服务内容，切换语言后即时生效', () async {
    final synth = FakeSynthesizer();
    final announcer = ServiceCallAnnouncer(log: (_, _) {}, synthesizer: synth);
    for (final (language, service) in [
      (AppLanguage.chinese, '送冰块'),
      (AppLanguage.indonesian, 'Antar es'),
      (AppLanguage.vietnamese, 'Mang đá'),
      (AppLanguage.thai, 'นำน้ำแข็ง'),
      (AppLanguage.english, 'Bring ice'),
    ]) {
      await announcer.announce(
        call,
        roomName: '实际名称 A101',
        serviceName: '送冰块',
        language: language,
      );
      if (language == AppLanguage.chinese) {
        expect(messages.last.method, 'speakServiceCall');
        expect(messages.last.arguments, {
          'text': '实际名称 A101，$service',
          'language': 'zh',
        });
      } else {
        expect(messages.last.method, 'playServiceCallAudio');
        expect(synth.calls.last, '${language.code}:实际名称 A101, $service');
      }
    }
    announcer.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(messages.last.method, 'stopServiceCallSpeech');
    final count = messages.length;
    await announcer.announce(
      call,
      roomName: '',
      serviceName: '送冰块',
      language: AppLanguage.chinese,
    );
    expect(messages.length, count);
  });

  test('缺少房间缓存用服务端名称，备注保留原文', () async {
    final announcer = ServiceCallAnnouncer(log: (_, _) {});
    final noted = ServiceCall.fromJson({
      'id': 'call-2',
      'roomId': 'room-1',
      'roomName': 'VIP 101',
      'callType': 'ice',
      'callNote': 'Dua ember',
    });
    await announcer.announce(
      noted,
      roomName: '',
      serviceName: '送冰块',
      language: AppLanguage.indonesian,
    );
    expect(messages.single.arguments['text'], 'VIP 101, Antar es, Dua ember');
  });

  test('系统和离线语音都失败才退回提示音，日志不写入房间和服务正文', () async {
    final logs = <Map<String, Object?>>[];
    final sounds = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'speech_unavailable');
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (
      message,
    ) async {
      sounds.add(message);
      return null;
    });
    final announcer = ServiceCallAnnouncer(
      synthesizer: FakeSynthesizer()..fail = true,
      log: (event, data) => logs.add({'event': event, ...data}),
    );
    await announcer.announce(
      call,
      roomName: '',
      serviceName: '送冰块',
      language: AppLanguage.indonesian,
    );
    expect(sounds.single.method, 'SystemSound.play');
    expect(logs.single['language'], 'id');
    expect(logs.toString(), isNot(contains('VIP 101')));
  });

  test('系统缺语音时五种语言均使用离线音频，连续呼叫按顺序播放', () async {
    final synth = FakeSynthesizer();
    final played = <String>[];
    messenger.setMockMethodCallHandler(channel, (message) async {
      if (message.method == 'speakServiceCall') {
        played.add(message.arguments['language'] as String);
        throw PlatformException(code: 'speech_unavailable');
      }
      if (message.method == 'playServiceCallAudio') {
        expect(message.arguments, Uint8List.fromList([1, 2]));
        played.add('audio');
      }
      return null;
    });
    final announcer = ServiceCallAnnouncer(synthesizer: synth, log: (_, _) {});
    await Future.wait([
      for (final language in AppLanguage.values)
        announcer.announce(
          call,
          roomName: '101',
          serviceName: '送冰块',
          language: language,
        ),
    ]);
    expect(played, [
      for (final language in AppLanguage.values) ...[language.code, 'audio'],
    ]);
    expect(synth.calls, hasLength(5));
    announcer.dispose();
  });

  test('退出时终止合成，迟到音频和排队呼叫不能再播放', () async {
    final synth = FakeSynthesizer()..pending = Completer<Uint8List>();
    messenger.setMockMethodCallHandler(channel, (message) async {
      messages.add(message);
      if (message.method == 'speakServiceCall') {
        throw PlatformException(code: 'speech_unavailable');
      }
      return null;
    });
    final announcer = ServiceCallAnnouncer(synthesizer: synth, log: (_, _) {});
    final first = announcer.announce(
      call,
      roomName: '101',
      serviceName: '送冰块',
      language: AppLanguage.thai,
    );
    final second = announcer.announce(
      call,
      roomName: '102',
      serviceName: '送冰块',
      language: AppLanguage.english,
    );
    await Future<void>.delayed(Duration.zero);
    await synth.started.future;
    expect(synth.calls, hasLength(1));
    announcer.dispose();
    synth.pending!.complete(Uint8List.fromList([1, 2]));
    await Future.wait([first, second]);
    expect(synth.stopped, true);
    expect(messages.map((m) => m.method), [
      'speakServiceCall',
      'stopServiceCallSpeech',
    ]);
  });
}
