import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hvideo_cashier/src/services/offline_speech_synthesizer.dart';
import 'package:hvideo_cashier/src/services/speech_failure.dart';

void main() {
  test('交付漏掉引擎与字典时提供可定位的错误代码', () async {
    final temp = await Directory.systemTemp.createTemp(
      'cashier-missing-speech-',
    );
    addTearDown(() => temp.delete(recursive: true));
    final synth = OfflineSpeechSynthesizer(directory: temp.path);
    addTearDown(synth.dispose);
    await expectLater(
      synth.synthesize('101', 'id'),
      throwsA(
        isA<SpeechFailure>().having(
          (e) => e.code,
          'code',
          'offline_engine_missing',
        ),
      ),
    );
    await File(
      'third_party/espeak-ng/espeak-ng.exe',
    ).copy('${temp.path}/espeak-ng.exe');
    await expectLater(
      synth.synthesize('101', 'id'),
      throwsA(
        isA<SpeechFailure>().having(
          (e) => e.code,
          'code',
          'offline_data_missing',
        ),
      ),
    );
  }, skip: !Platform.isWindows);

  test('拷贝到中文空格及非系统代码页路径后仍可离线播报', () async {
    final temp = await Directory.systemTemp.createTemp('HVideo 语音 🎤 ');
    addTearDown(() => temp.delete(recursive: true));
    await File(
      'third_party/espeak-ng/espeak-ng.exe',
    ).copy('${temp.path}/espeak-ng.exe');
    final data = Directory('third_party/espeak-ng/espeak-ng-data');
    await for (final file in data.list(recursive: true)) {
      if (file is! File) continue;
      final relative = file.path.substring(data.path.length);
      final target = File('${temp.path}/espeak-ng-data$relative');
      await target.parent.create(recursive: true);
      await file.copy(target.path);
    }
    final synth = OfflineSpeechSynthesizer(directory: temp.path);
    addTearDown(synth.dispose);
    for (final language in ['id', 'vi', 'th']) {
      expect(
        (await synth.synthesize('101, service', language)).length,
        greaterThan(8000),
      );
    }
  }, skip: !Platform.isWindows);

  test('混合文字用对应语音读原文，用户输入不能注入语音指令', () {
    expect(needsScriptVoices('包间 101, Antar es', 'id'), true);
    expect(needsScriptVoices('101, Antar es', 'id'), false);
    expect(
      offlineSpeechMarkup('包间 101, Antar es', 'id'),
      '<voice name="cmn">包间</voice> 101, Antar es',
    );
    expect(
      offlineSpeechMarkup('ไทย & <audio src="file.wav">', 'id'),
      '<voice name="th">ไทย</voice> &amp; &lt;audio src="file.wav"&gt;',
    );
  });

  test('实际发音回归：印尼语混合中文不再重复读 Chinese code 字母提示', () async {
    final directory = Directory('third_party/espeak-ng').absolute.path;
    Future<String> phonemes(String text) async {
      final process = await Process.start('$directory/espeak-ng.exe', [
        '--path=$directory',
        '--stdin',
        '-b',
        '1',
        '-v',
        'id',
        '-m',
        '-q',
        '-x',
      ]);
      final output = process.stdout.transform(utf8.decoder).join();
      final errors = process.stderr.drain<void>();
      process.stdin.add(utf8.encode('$text\n'));
      await process.stdin.close();
      expect(await process.exitCode, 0);
      await errors;
      return output;
    }

    final old = await phonemes('包间 101, 冰块 Es');
    expect(old.contains('tS\'aIni:z'), true);
    final fixed = await phonemes(offlineSpeechMarkup('包间 101, Antar es', 'id'));
    expect(fixed.contains('tS\'aIni:z'), false);
    expect(fixed.contains("'antaR 'es"), true);
    expect(fixed.contains("p'Au55"), true);
  }, skip: !Platform.isWindows);

  test('保留输入末尾字符，不把不同词尾截成同一段语音', () async {
    final synth = OfflineSpeechSynthesizer(
      directory: Directory('third_party/espeak-ng').absolute.path,
    );
    addTearDown(synth.dispose);
    final ice = await synth.synthesize('101, Antar es', 'id');
    final different = await synth.synthesize('101, Antar et', 'id');
    expect(base64Encode(ice) == base64Encode(different), false);
  }, skip: !Platform.isWindows);

  test('同一房间的五种实际服务名称生成不同音频', () async {
    final synth = OfflineSpeechSynthesizer(
      directory: Directory('third_party/espeak-ng').absolute.path,
    );
    addTearDown(synth.dispose);
    final audio = <String>{};
    for (final service in [
      '呼叫 panggil',
      '杯子 Gersih',
      '清洁 Bersih',
      '买单 Tagihan',
      '冰块 Es',
    ]) {
      final wave = await synth.synthesize('101，$service', 'id');
      expect(audio.add(base64Encode(wave)), true, reason: service);
    }
  }, skip: !Platform.isWindows);

  test('打包的离线引擎真实生成五语非静音 PCM，无系统语音和网络依赖', () async {
    final synth = OfflineSpeechSynthesizer(
      directory: Directory('third_party/espeak-ng').absolute.path,
    );
    addTearDown(synth.dispose);
    for (final entry in {
      'zh': '101，送冰块',
      'id': '101, Antar es',
      'vi': '101, Mang đá',
      'th': '101, นำน้ำแข็ง',
      'en': '101, Bring ice',
    }.entries) {
      final wave = await synth.synthesize(entry.value, entry.key);
      expect(ascii.decode(wave.sublist(0, 4)), 'RIFF');
      expect(ascii.decode(wave.sublist(8, 12)), 'WAVE');
      expect(wave.length, greaterThan(8000), reason: entry.key);
      expect(
        wave.skip(44).where((byte) => byte != 0).length,
        greaterThan(1000),
        reason: entry.key,
      );
    }
  }, skip: !Platform.isWindows);
}
