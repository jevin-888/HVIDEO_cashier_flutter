import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/service_call.dart';
import '../i18n/app_localization.dart';
import 'diagnostic_log.dart';
import 'offline_speech_synthesizer.dart';
import 'online_speech_synthesizer.dart';
import 'speech_failure.dart';

/// Windows queues speech asynchronously; the call controller deduplicates IDs.
class ServiceCallAnnouncer {
  ServiceCallAnnouncer({
    void Function(String, Map<String, Object?>)? log,
    OfflineSpeechSynthesizer? synthesizer,
    OnlineSpeechSynthesizer? online,
  }) : _log = log ?? DiagnosticLog.instance.write,
       _online = online ?? OnlineSpeechSynthesizer(),
       _synthesizer = synthesizer ?? OfflineSpeechSynthesizer();

  final void Function(String, Map<String, Object?>) _log;
  static const _channel = MethodChannel('hvideo_cashier/window');
  bool _disposed = false;
  final OfflineSpeechSynthesizer _synthesizer;
  final OnlineSpeechSynthesizer _online;
  Future<void> _queue = Future<void>.value();

  Future<void> announce(
    ServiceCall call, {
    required String roomName,
    required String serviceName,
    required AppLanguage language,
  }) {
    final next = _queue.then(
      (_) => _announce(
        call,
        roomName: roomName,
        serviceName: serviceName,
        language: language,
      ),
    );
    _queue = next.catchError((Object _) {});
    return next;
  }

  Future<void> _announce(
    ServiceCall call, {
    required String roomName,
    required String serviceName,
    required AppLanguage language,
  }) async {
    if (_disposed) return;
    final room = roomName.trim().isNotEmpty
        ? roomName.trim()
        : call.roomName.trim().isNotEmpty
        ? call.roomName.trim()
        : call.roomId;
    final serviceKey = spokenServiceName(call.callType, serviceName);
    final service = translate(serviceKey, language);
    final note = call.callNote.trim();
    final text =
        [
              room,
              service,
              if (note.isNotEmpty &&
                  note != service &&
                  note != serviceName.trim() &&
                  note != serviceKey)
                note,
            ]
            .where((part) => part.isNotEmpty)
            .join(language == AppLanguage.chinese ? '，' : ', ');
    try {
      final spokenText = text.length > 500 ? text.substring(0, 500) : text;
      try {
        final audio = await _online.synthesize(spokenText, language.code);
        if (_disposed) return;
        if (audio != null) {
          await _channel.invokeMethod<void>('playServiceCallAudio', audio);
          _log('speech.online', {
            'language': language.code,
            'callType': call.callType,
          });
          return;
        }
      } catch (error) {
        if (_disposed) return;
        _log('speech.online_failed', {
          'language': language.code,
          'callType': call.callType,
          ..._failureFields(error),
        });
      }
      if (!needsScriptVoices(spokenText, language.code)) {
        try {
          await _channel.invokeMethod<void>('speakServiceCall', {
            'text': spokenText,
            'language': language.code,
          });
          _log('speech.queued', {
            'language': language.code,
            'callType': call.callType,
            'engine': 'system',
          });
          return;
        } on PlatformException catch (error) {
          if (_disposed) return;
          if (error.code != 'speech_unavailable') rethrow;
        }
      }
      final audio = await _synthesizer.synthesize(spokenText, language.code);
      if (_disposed) return;
      await _channel.invokeMethod<void>('playServiceCallAudio', audio);
      _log('speech.offline', {
        'language': language.code,
        'callType': call.callType,
      });
    } catch (error) {
      if (_disposed) return;
      _log('speech.failed', {
        ..._failureFields(error),
        'language': language.code,
        'callType': call.callType,
      });
      // Missing voices/audio support must not interrupt call handling.
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
    }
  }

  void dispose() {
    _disposed = true;
    _online.dispose();
    _synthesizer.dispose();
    unawaited(
      _channel.invokeMethod<void>('stopServiceCallSpeech').catchError((_) {}),
    );
  }

  Map<String, Object?> _failureFields(Object error) => {
    'errorType': error.runtimeType.toString(),
    if (error is SpeechFailure) ...{
      'code': error.code,
      if (error.nativeCode != null) 'nativeCode': error.nativeCode,
      if (error.statusCode != null) 'httpStatus': error.statusCode,
    },
    if (error is PlatformException) 'code': error.code,
    if (error is PlatformException && error.details is num)
      'nativeCode': error.details,
    if (error is ProcessException) ...{
      'code': 'offline_launch_failed',
      'osCode': error.errorCode,
    },
    if (error is FileSystemException) ...{
      'code': 'speech_file_unavailable',
      'osCode': error.osError?.errorCode,
    },
    if (error is SocketException) ...{
      'code': 'online_connection_failed',
      'osCode': error.osError?.errorCode,
    },
    if (error is TimeoutException) 'code': 'offline_timeout',
  };
}
