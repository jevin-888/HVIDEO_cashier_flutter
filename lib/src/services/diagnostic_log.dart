import 'dart:convert';
import 'dart:io';

/// Structured diagnostics only: callers must never pass passwords, tokens,
/// response bodies, request bodies or unrestricted exception messages.
class DiagnosticLog {
  DiagnosticLog({
    required this.directory,
    this.fallbackDirectory,
    this.maxBytes = 1024 * 1024,
  });

  static final instance = DiagnosticLog(
    directory: Directory(
      '${File(Platform.resolvedExecutable).parent.path}/logs',
    ),
    fallbackDirectory: Directory(
      '${Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path}/HVideo Cashier/logs',
    ),
  );

  final Directory directory;
  final Directory? fallbackDirectory;
  final int maxBytes;
  Future<void> _pending = Future.value();
  Directory? _selected;

  void write(String event, [Map<String, Object?> fields = const {}]) {
    final line =
        '${jsonEncode({'time': DateTime.now().toIso8601String(), 'event': event, ...fields})}\n';
    _pending = _pending
        .then((_) async {
          for (final target in {_selected ?? directory, ?fallbackDirectory}) {
            try {
              await target.create(recursive: true);
              final file = File('${target.path}/cashier.log');
              if (await file.exists() && await file.length() >= maxBytes) {
                final previous = File('${target.path}/cashier.previous.log');
                if (await previous.exists()) await previous.delete();
                await file.rename(previous.path);
              }
              await file.writeAsString(
                line,
                mode: FileMode.append,
                flush: true,
              );
              _selected = target;
              return;
            } on FileSystemException {
              // A read-only installation must not stop the application.
            }
          }
        })
        .catchError((Object _) {});
  }

  Future<void> flush() => _pending;

  /// Do not log URL credentials, queries, fragments or arbitrary path content.
  static String endpoint(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasAuthority) return '<invalid>';
    return '${uri.scheme}://${uri.host}:${uri.port}';
  }
}
