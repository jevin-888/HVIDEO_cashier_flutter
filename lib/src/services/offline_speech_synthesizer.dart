import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'speech_failure.dart';

final _scriptRuns = RegExp(r'[\u3400-\u9fff\uf900-\ufaff]+|[\u0e00-\u0e7f]+');

String _scriptLanguage(String text) =>
    text.codeUnitAt(0) >= 0x0e00 && text.codeUnitAt(0) <= 0x0e7f ? 'th' : 'zh';

bool needsScriptVoices(String text, String language) => _scriptRuns
    .allMatches(text)
    .any((match) => _scriptLanguage(match.group(0)!) != language);

/// Only our voice tags are markup. Room names and notes are always literal.
String offlineSpeechMarkup(String text, String language) {
  const escape = HtmlEscape(HtmlEscapeMode.element);
  return text.splitMapJoin(
    _scriptRuns,
    onMatch: (match) {
      final run = match.group(0)!;
      final script = _scriptLanguage(run);
      final safe = escape.convert(run);
      if (script == language) return safe;
      return '<voice name="${script == 'zh' ? 'cmn' : 'th'}">$safe</voice>';
    },
    onNonMatch: escape.convert,
  );
}

/// A separate bundled CLI produces PCM in memory; no network or temporary audio.
class OfflineSpeechSynthesizer {
  OfflineSpeechSynthesizer({String? directory})
    : directory =
          directory ??
          '${File(Platform.resolvedExecutable).parent.path}/speech';

  final String directory;
  Process? _process;
  bool _disposed = false;

  Future<Uint8List> synthesize(String text, String language) async {
    const voices = {
      'zh': 'cmn',
      'id': 'id',
      'vi': 'vi',
      'th': 'th',
      'en': 'en-us',
    };
    final voice = voices[language];
    if (_disposed || voice == null) throw StateError('speech_unavailable');
    if (!await File('$directory/espeak-ng.exe').exists()) {
      throw const SpeechFailure('offline_engine_missing');
    }
    for (final file in [
      'phondata',
      'phonindex',
      'phontab',
      'intonations',
      '${voice == 'en-us' ? 'en' : voice}_dict',
    ]) {
      if (!await File('$directory/espeak-ng-data/$file').exists()) {
        throw const SpeechFailure('offline_data_missing');
      }
    }
    final process = await Process.start('$directory/espeak-ng.exe', [
      // Windows creates the working directory using Unicode. The legacy CLI's
      // narrow argv cannot represent every installation path on customer PCs.
      '--path=.',
      '--stdin',
      '--stdout',
      '-m',
      '-b',
      '1',
      '-v',
      voice,
      '-s',
      '165',
    ], workingDirectory: directory);
    if (_disposed) {
      process.kill();
      throw StateError('speech_cancelled');
    }
    _process = process;
    try {
      final output = process.stdout.fold(BytesBuilder(copy: false), (
        buffer,
        bytes,
      ) {
        buffer.add(bytes);
        return buffer;
      });
      final errors = process.stderr.drain<void>();
      // eSpeak 1.52's bulk stdin reader replaces the last input byte with NUL
      // (it expects a final newline). Without it we lose a letter or UTF-8 byte.
      process.stdin.add(
        utf8.encode('${offlineSpeechMarkup(text, language)}\n'),
      );
      await process.stdin.close();
      final results = await Future.wait<Object?>([
        process.exitCode,
        output,
        errors,
      ]).timeout(const Duration(seconds: 15));
      if (_disposed) throw StateError('speech_cancelled');
      if (results[0] != 0) {
        throw SpeechFailure(
          'offline_synthesis_failed',
          nativeCode: results[0] as int,
        );
      }
      final bytes = (results[1] as BytesBuilder).takeBytes();
      if (bytes.length < 44) throw const SpeechFailure('offline_audio_empty');
      return bytes;
    } finally {
      process.kill();
      if (identical(_process, process)) _process = null;
    }
  }

  void dispose() {
    _disposed = true;
    _process?.kill();
  }
}
