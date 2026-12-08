import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../storage/server_ini_store.dart';
import 'speech_failure.dart';

class OnlineSpeechConfig {
  const OnlineSpeechConfig(
    this.endpoint,
    this.key, {
    this.timeout = const Duration(seconds: 3),
  });
  final Uri endpoint;
  final String key;
  final Duration timeout;

  static OnlineSpeechConfig? parse(String text) {
    var section = '';
    final values = <String, String>{};
    for (var line in text.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'))) {
      line = line.trim();
      if (line.isEmpty || line.startsWith(';') || line.startsWith('#')) {
        continue;
      }
      if (line.startsWith('[') && line.endsWith(']')) {
        section = line.substring(1, line.length - 1).trim().toLowerCase();
        continue;
      }
      final split = line.indexOf('=');
      if (section == 'speech' && split > 0) {
        final key = line.substring(0, split).trim().toLowerCase();
        if (values.containsKey(key)) {
          throw const SpeechFailure('online_config_invalid');
        }
        values[key] = line.substring(split + 1).trim();
      }
    }
    final url = values['online_url'] ?? '';
    final key = values['api_key'] ?? '';
    if (url.isEmpty && key.isEmpty) return null;
    final endpoint = Uri.tryParse(url);
    if (endpoint == null ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty ||
        endpoint.hasQuery ||
        endpoint.hasFragment ||
        (endpoint.scheme != 'https' &&
            !(endpoint.scheme == 'http' &&
                ['127.0.0.1', 'localhost', '::1'].contains(endpoint.host))) ||
        key.isEmpty ||
        RegExp(r'[\r\n]').hasMatch(key)) {
      throw const SpeechFailure('online_config_invalid');
    }
    return OnlineSpeechConfig(endpoint, key);
  }
}

/// Azure Speech REST contract, also usable with a compatible private gateway.
/// No account/endpoint means immediate local fallback; no public demo service.
class OnlineSpeechSynthesizer {
  OnlineSpeechSynthesizer({
    Future<OnlineSpeechConfig?> Function()? loadConfig,
    DateTime Function()? now,
  }) : _loadConfig = loadConfig ?? _readConfig,
       _now = now ?? DateTime.now;

  final Future<OnlineSpeechConfig?> Function() _loadConfig;
  final DateTime Function() _now;
  HttpClient? _active;
  bool _disposed = false;
  DateTime? _retryAfter;

  static Future<OnlineSpeechConfig?> _readConfig() async {
    final file = ServerIniStore.defaultFile;
    return await file.exists()
        ? OnlineSpeechConfig.parse(await file.readAsString())
        : null;
  }

  static const voices = {
    'zh': 'zh-CN-XiaoxiaoNeural',
    'id': 'id-ID-GadisNeural',
    'vi': 'vi-VN-HoaiMyNeural',
    'th': 'th-TH-PremwadeeNeural',
    'en': 'en-US-JennyNeural',
  };

  static String ssml(String text, String language) {
    const escape = HtmlEscape(HtmlEscapeMode.element);
    final voice = voices[language];
    if (voice == null) throw const SpeechFailure('online_language_invalid');
    final runs = RegExp(r'[\u3400-\u9fff\uf900-\ufaff]+|[\u0e00-\u0e7f]+');
    String tag(String text, String name) =>
        '<voice name="$name">${escape.convert(text)}</voice>';
    final body = text.splitMapJoin(
      runs,
      onMatch: (match) {
        final run = match.group(0)!;
        final script =
            run.codeUnitAt(0) >= 0x0e00 && run.codeUnitAt(0) <= 0x0e7f
            ? 'th'
            : 'zh';
        return tag(run, voices[script]!);
      },
      onNonMatch: (run) => run.isEmpty ? '' : tag(run, voice),
    );
    return '<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="en-US">$body</speak>';
  }

  Future<Uint8List?> synthesize(String text, String language) async {
    if (_disposed || (_retryAfter != null && _now().isBefore(_retryAfter!))) {
      return null;
    }
    final config = await _loadConfig();
    if (_disposed || config == null) return null;
    final client = HttpClient()..connectionTimeout = config.timeout;
    _active = client;
    try {
      return await _request(
        client,
        config,
        text,
        language,
      ).timeout(config.timeout);
    } on TimeoutException {
      _retryAfter = _now().add(const Duration(seconds: 60));
      throw const SpeechFailure('online_timeout');
    } catch (_) {
      _retryAfter = _now().add(const Duration(seconds: 60));
      rethrow;
    } finally {
      client.close(force: true);
      if (identical(_active, client)) _active = null;
    }
  }

  Future<Uint8List> _request(
    HttpClient client,
    OnlineSpeechConfig config,
    String text,
    String language,
  ) async {
    final request = await client.postUrl(config.endpoint);
    request.followRedirects = false;
    request.headers.set('Ocp-Apim-Subscription-Key', config.key);
    request.headers.set('Content-Type', 'application/ssml+xml; charset=utf-8');
    request.headers.set(
      'X-Microsoft-OutputFormat',
      'riff-24khz-16bit-mono-pcm',
    );
    request.headers.set('User-Agent', 'HVideo-Cashier');
    request.add(utf8.encode(ssml(text, language)));
    final response = await request.close();
    if (response.statusCode != 200) {
      throw SpeechFailure(
        'online_http_failed',
        statusCode: response.statusCode,
      );
    }
    final builder = BytesBuilder(copy: false);
    await for (final bytes in response) {
      builder.add(bytes);
      if (builder.length > 4 * 1024 * 1024) {
        throw const SpeechFailure('online_audio_too_large');
      }
    }
    final bytes = builder.takeBytes();
    if (bytes.length < 44 ||
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) != 'RIFF' ||
        ascii.decode(bytes.sublist(8, 12), allowInvalid: true) != 'WAVE') {
      throw const SpeechFailure('online_audio_invalid');
    }
    return bytes;
  }

  void dispose() {
    _disposed = true;
    _active?.close(force: true);
  }
}
