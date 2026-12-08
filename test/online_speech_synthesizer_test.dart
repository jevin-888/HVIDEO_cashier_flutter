import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hvideo_cashier/src/services/online_speech_synthesizer.dart';
import 'package:hvideo_cashier/src/services/speech_failure.dart';
import 'package:hvideo_cashier/src/storage/server_ini_store.dart';

Uint8List wave() {
  final bytes = Uint8List(1004);
  bytes.setRange(0, 4, ascii.encode('RIFF'));
  bytes.setRange(8, 16, ascii.encode('WAVEfmt '));
  bytes.setRange(36, 40, ascii.encode('data'));
  final data = ByteData.sublistView(bytes);
  data.setUint32(4, bytes.length - 8, Endian.little);
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, 24000, Endian.little);
  data.setUint32(28, 48000, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  data.setUint32(40, bytes.length - 44, Endian.little);
  return bytes;
}

void main() {
  test('未配置直接本地，配置与服务器地址独立，非法配置拒绝', () {
    expect(OnlineSpeechConfig.parse('[server]\naddress=192.168.1.5'), null);
    const text =
        '[server]\naddress=192.168.1.5\n[speech]\nonline_url=https://southeastasia.tts.speech.microsoft.com/cognitiveservices/v1\napi_key=test-key';
    expect(OnlineSpeechConfig.parse(text)!.key, 'test-key');
    expect(ServerIniStore.parse(text), 'http://192.168.1.5:9898/api/v1');
    for (final value in [
      '[speech]\nonline_url=https://example.com',
      '[speech]\nonline_url=http://remote.test/tts\napi_key=test',
      '[speech]\nonline_url=https://user:pass@example.com/tts\napi_key=test',
      '[speech]\napi_key=a\napi_key=b',
    ]) {
      expect(
        () => OnlineSpeechConfig.parse(value),
        throwsA(isA<SpeechFailure>()),
      );
    }
  });

  test('SSML按五语选择音色，混合文字和用户标签按原文读取', () {
    for (final entry in OnlineSpeechSynthesizer.voices.entries) {
      final ssml = OnlineSpeechSynthesizer.ssml('101 service', entry.key);
      expect(ssml, contains('name="${entry.value}"'));
    }
    final mixed = OnlineSpeechSynthesizer.ssml(
      '包间 101, <audio src="x"/> & ไทย',
      'id',
    );
    expect(mixed, contains('zh-CN-XiaoxiaoNeural'));
    expect(mixed, contains('th-TH-PremwadeeNeural'));
    expect(mixed, contains('&lt;audio'));
    expect(mixed, isNot(contains('<audio')));
  });

  late HttpServer server;
  late OnlineSpeechSynthesizer synth;
  var requests = 0;
  var now = DateTime(2026);
  Future<void> Function(HttpRequest)? handler;
  setUp(() async {
    requests = 0;
    now = DateTime(2026);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    handler = null;
    server.listen((request) async {
      requests++;
      await handler?.call(request);
    });
    synth = OnlineSpeechSynthesizer(
      loadConfig: () async => OnlineSpeechConfig(
        Uri.parse('http://127.0.0.1:${server.port}/cognitiveservices/v1'),
        'test-key',
        timeout: const Duration(milliseconds: 300),
      ),
      now: () => now,
    );
  });
  tearDown(() async {
    synth.dispose();
    await server.close(force: true);
  });

  test('实际HTTP五语请求符合Azure路径、认证、SSML和PCM格式', () async {
    final bodies = <String>[];
    handler = (request) async {
      expect(request.method, 'POST');
      expect(request.uri.path, '/cognitiveservices/v1');
      expect(request.headers.value('Ocp-Apim-Subscription-Key'), 'test-key');
      expect(
        request.headers.value('X-Microsoft-OutputFormat'),
        'riff-24khz-16bit-mono-pcm',
      );
      bodies.add(
        await request.cast<List<int>>().transform(utf8.decoder).join(),
      );
      request.response.headers.contentType = ContentType('audio', 'wav');
      request.response.add(wave());
      await request.response.close();
    };
    for (final language in OnlineSpeechSynthesizer.voices.keys) {
      expect(await synth.synthesize('101 service', language), wave());
      expect(bodies.last, contains(OnlineSpeechSynthesizer.voices[language]!));
    }
    expect(requests, 5);
  });

  test('认证错误记录HTTP状态，冷却期直接回退，到期重新尝试', () async {
    handler = (request) async {
      await request.drain<void>();
      request.response.statusCode = 401;
      await request.response.close();
    };
    await expectLater(
      synth.synthesize('private text', 'id'),
      throwsA(isA<SpeechFailure>().having((e) => e.statusCode, 'status', 401)),
    );
    expect(await synth.synthesize('second', 'id'), null);
    expect(requests, 1);
    now = now.add(const Duration(seconds: 61));
    await expectLater(
      synth.synthesize('retry', 'id'),
      throwsA(isA<SpeechFailure>()),
    );
    expect(requests, 2);
  });

  test('整体超时包含响应等待，断网后不反复等待', () async {
    handler = (request) async {
      await request.drain<void>();
    };
    final timer = Stopwatch()..start();
    await expectLater(
      synth.synthesize('101', 'th'),
      throwsA(
        isA<SpeechFailure>().having((e) => e.code, 'code', 'online_timeout'),
      ),
    );
    expect(timer.elapsed, lessThan(const Duration(seconds: 2)));
    expect(await synth.synthesize('102', 'th'), null);
    expect(requests, 1);
  });

  test('HTML假成功和重定向都不作为音频，也不转发密钥', () async {
    handler = (request) async {
      await request.drain<void>();
      request.response.write('<html>wrong service</html>');
      await request.response.close();
    };
    await expectLater(
      synth.synthesize('101', 'vi'),
      throwsA(
        isA<SpeechFailure>().having(
          (e) => e.code,
          'code',
          'online_audio_invalid',
        ),
      ),
    );
    now = now.add(const Duration(seconds: 61));
    handler = (request) async {
      await request.drain<void>();
      request.response.statusCode = 302;
      request.response.headers.set('Location', '/unexpected');
      await request.response.close();
    };
    await expectLater(
      synth.synthesize('101', 'vi'),
      throwsA(isA<SpeechFailure>()),
    );
    expect(requests, 2);
  });

  test('未配置无HTTP请求，退出中断在途连接', () async {
    final empty = OnlineSpeechSynthesizer(loadConfig: () async => null);
    expect(await empty.synthesize('101', 'en'), null);
    empty.dispose();
    expect(requests, 0);
    final started = Completer<void>();
    handler = (request) async {
      await request.drain<void>();
      started.complete();
    };
    final pending = synth.synthesize('101', 'id');
    final failed = expectLater(pending, throwsA(isA<Exception>()));
    await started.future;
    synth.dispose();
    await failed;
  });
}
