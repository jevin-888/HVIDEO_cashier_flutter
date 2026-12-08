import 'dart:io';

import '../api/api_client.dart';

/// An explicit address pins this client to one server. Empty means automatic.
class ServerIniStore {
  ServerIniStore({File? file}) : file = file ?? defaultFile;
  final File file;

  static const defaultPort = 9898;

  static File get defaultFile =>
      File('${File(Platform.resolvedExecutable).parent.path}/config.ini');

  Future<String?> load() async {
    if (!await file.exists()) return null;
    return parse(await file.readAsString());
  }

  static String? parse(String text) {
    var section = '';
    String? address;
    for (var line in text.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'))) {
      line = line.trim();
      if (line.isEmpty || line.startsWith(';') || line.startsWith('#')) {
        continue;
      }
      if (line.startsWith('[') && line.endsWith(']')) {
        section = line.substring(1, line.length - 1).trim().toLowerCase();
        continue;
      }
      final separator = line.indexOf('=');
      if (section != 'server' || separator < 0) continue;
      if (line.substring(0, separator).trim().toLowerCase() != 'address') {
        continue;
      }
      if (address != null) throw const FormatException('duplicate_address');
      address = line.substring(separator + 1).trim();
    }
    if (address == null || address.isEmpty) return null;
    if (!address.contains('://')) address = 'http://$address';
    var uri = Uri.tryParse(address);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !['', '/', '/api/v1', '/api/v1/'].contains(uri.path) ||
        RegExp(r'\s').hasMatch(address)) {
      throw const FormatException('invalid_server_address');
    }
    // The server uses 9898 by default. Accept an IP-only value while still
    // rejecting an explicitly invalid port such as :0.
    if (!_hasExplicitPort(address)) {
      address = uri.replace(port: defaultPort).toString();
      uri = Uri.tryParse(address);
    }
    if (uri == null || uri.port < 1 || uri.port > 65535) {
      throw const FormatException('invalid_server_address');
    }
    return ApiClient.normalizeBaseUrl(address);
  }

  static bool _hasExplicitPort(String address) {
    final schemeEnd = address.indexOf('://');
    if (schemeEnd < 0) return false;
    final authorityStart = schemeEnd + 3;
    final pathStart = address.indexOf('/', authorityStart);
    final authority = address.substring(
      authorityStart,
      pathStart < 0 ? address.length : pathStart,
    );
    if (authority.startsWith('[')) {
      final closingBracket = authority.indexOf(']');
      return closingBracket >= 0 &&
          authority.length > closingBracket + 1 &&
          authority[closingBracket + 1] == ':';
    }
    return authority.lastIndexOf(':') >= 0;
  }
}
