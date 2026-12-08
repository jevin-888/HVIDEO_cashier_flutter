import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../api/api_client.dart';
import '../storage/server_ini_store.dart';
import 'diagnostic_log.dart';

class DiscoveredServer {
  const DiscoveredServer({required this.baseUrl, required this.machineCode});
  final String baseUrl;
  final String machineCode;
}

class DiscoveryInterface {
  const DiscoveryInterface({required this.address, required this.broadcast});
  final InternetAddress address;
  final InternetAddress broadcast;
}

/// Cashier UDP request/reply followed by the server's public HTTP contract.
/// No subnet/port scanning and no player registration.
class ServerDiscovery {
  ServerDiscovery({
    Future<List<DiscoveryInterface>> Function()? localInterfaces,
    http.Client Function()? clientFactory,
    Future<String?> Function()? manualAddress,
    void Function(String, Map<String, Object?>)? log,
    this.udpPort = 18081,
    this.requestTimeout = const Duration(seconds: 5),
    this.searchTimeout = const Duration(seconds: 5),
    this.retryInterval = const Duration(milliseconds: 500),
  }) : _localInterfaces = localInterfaces ?? _loadLocalInterfaces,
       _manualAddress = manualAddress ?? ServerIniStore().load,
       _manualConfigFile = manualAddress == null
           ? ServerIniStore.defaultFile
           : null,
       _log = log ?? DiagnosticLog.instance.write,
       _clientFactory = clientFactory ?? _createClient;

  final Future<List<DiscoveryInterface>> Function() _localInterfaces;
  final http.Client Function() _clientFactory;
  final Future<String?> Function() _manualAddress;
  final File? _manualConfigFile;
  final void Function(String, Map<String, Object?>) _log;
  final int udpPort;
  final Duration requestTimeout;
  final Duration searchTimeout;
  final Duration retryInterval;
  final _clients = <http.Client>{};
  void Function()? _stop;
  int _generation = 0;
  String? _lastFailureReason;

  /// Safe category for the last failed connection attempt.
  /// Detailed OS information remains in the diagnostic log only.
  String? get lastFailureReason => _lastFailureReason;

  static http.Client _createClient() =>
      IOClient(HttpClient()..findProxy = (_) => 'DIRECT');

  static Future<List<DiscoveryInterface>> _loadLocalInterfaces() async {
    if (Platform.isWindows) {
      try {
        final values = await const MethodChannel(
          'hvideo_cashier/window',
        ).invokeListMethod<dynamic>('discoveryInterfaces');
        if (values != null) {
          return [
            for (final item in values)
              DiscoveryInterface(
                address: InternetAddress(item['address'] as String),
                broadcast: InternetAddress(item['broadcast'] as String),
              ),
          ];
        }
      } on MissingPluginException {
        // Dart CLI and non-runner tests can still use limited broadcasts.
      }
    }
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    return [
      for (final item in interfaces)
        for (final address in item.addresses)
          if (!address.isLoopback && !_linkLocal(address))
            DiscoveryInterface(
              address: address,
              broadcast: InternetAddress('255.255.255.255'),
            ),
    ];
  }

  static bool _linkLocal(InternetAddress address) =>
      address.rawAddress[0] == 169 && address.rawAddress[1] == 254;

  void cancel() {
    _generation++;
    _stop?.call();
    _stop = null;
    for (final client in _clients.toList()) {
      client.close();
    }
    _clients.clear();
  }

  Future<List<DiscoveredServer>> discover({
    required String preferredBaseUrl,
    bool preferSaved = true,
  }) async {
    cancel();
    _lastFailureReason = null;
    final generation = _generation;
    final watch = Stopwatch()..start();
    var replies = 0;
    var acceptedReplies = 0;
    _log('discovery.start', {'attempt': generation, 'udpPort': udpPort});
    final found = <String, DiscoveredServer>{};
    final visited = <String>{};
    final sockets = <RawDatagramSocket>[];
    final timers = <Timer>[];
    final done = Completer<List<DiscoveredServer>>();
    var pendingProbes = 0;
    var udpExpired = false;
    bool active() => generation == _generation && !done.isCompleted;
    void finish({bool cancelled = false}) {
      if (done.isCompleted) return;
      for (final timer in timers) {
        timer.cancel();
      }
      for (final socket in sockets) {
        socket.close();
      }
      if (!cancelled) {
        _lastFailureReason = found.isEmpty
            ? _lastFailureReason ?? 'unreachable'
            : null;
      }
      _log('discovery.finish', {
        'attempt': generation,
        'elapsedMs': watch.elapsedMilliseconds,
        'result': cancelled
            ? 'cancelled'
            : found.isEmpty
            ? 'not_connected'
            : 'connected',
        'udpReplies': replies,
        'acceptedReplies': acceptedReplies,
        'httpProbes': visited.length,
        'failureReason': cancelled ? null : _lastFailureReason,
      });
      done.complete(
        cancelled
            ? []
            : (found.values.toList()
                ..sort((a, b) => a.baseUrl.compareTo(b.baseUrl))),
      );
    }

    _stop = () => finish(cancelled: true);

    Future<void> check(String url) async {
      // Bound untrusted UDP hints as well as HTTP timeouts.
      if (!active() || visited.length >= 32 || !visited.add(url)) return;
      pendingProbes++;
      try {
        final server = await _probe(url, active);
        if (!active() || server == null) return;
        found.putIfAbsent(server.machineCode, () => server);
        if (preferSaved) finish();
      } finally {
        pendingProbes--;
        if (active() && udpExpired && pendingProbes == 0) finish();
      }
    }

    final random = Random.secure();
    final requestId = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final query = utf8.encode(
      jsonEncode({
        'type': 'hvideo_cashier',
        'protocol': 'discover',
        'protocol_version': '1.0',
        'requestId': requestId,
      }),
    );

    void receive(Datagram packet) {
      if (!active() ||
          udpExpired ||
          packet.data.length > 4096 ||
          packet.address.type != InternetAddressType.IPv4) {
        return;
      }
      replies++;
      try {
        final value = jsonDecode(utf8.decode(packet.data));
        if (value is! Map ||
            value['type'] != 'hvideo_server' ||
            value['protocol'] != 'cashier_discover' ||
            value['protocol_version'] != '1.0' ||
            value['device_role'] != 'server' ||
            value['app_id'] != 'com.hvideo.server' ||
            value['requestId'] != requestId) {
          if (replies <= 10) {
            _log('udp.rejected', {'reason': 'identity_or_request_id'});
          }
          return;
        }
        final port = value['serverPort'];
        if (port is! int || port < 1 || port > 65535) {
          if (replies <= 10) _log('udp.rejected', {'reason': 'invalid_port'});
          return;
        }
        acceptedReplies++;
        if (acceptedReplies <= 10) {
          _log('udp.reply', {'ip': packet.address.address, 'httpPort': port});
        }
        // Never trust an address/URL embedded in the response payload.
        unawaited(check('http://${packet.address.address}:$port/api/v1'));
      } catch (error) {
        if (replies <= 10) {
          _log('udp.rejected', {
            'reason': 'malformed',
            'errorType': error.runtimeType.toString(),
          });
        }
      }
    }

    Future<void> listen(DiscoveryInterface interface) async {
      RawDatagramSocket? socket;
      try {
        socket = await RawDatagramSocket.bind(interface.address, 0);
        if (!active() || udpExpired) {
          socket.close();
          return;
        }
        sockets.add(socket);
        _log('udp.bound', {
          'ip': interface.address.address,
          'localPort': socket.port,
          'broadcast': interface.broadcast.address,
        });
        socket.broadcastEnabled = true;
        final pendingTargets = <InternetAddress>[];
        void flush() {
          if (!active()) return;
          while (pendingTargets.isNotEmpty) {
            try {
              if (socket!.send(query, pendingTargets.first, udpPort) == 0) {
                socket.writeEventsEnabled = true;
                return;
              }
              _log('udp.sent', {
                'ip': interface.address.address,
                'target': pendingTargets.first.address,
                'port': udpPort,
              });
            } on SocketException catch (error) {
              _log('udp.send_failed', {
                'ip': interface.address.address,
                'osCode': error.osError?.errorCode,
              });
            }
            pendingTargets.removeAt(0);
          }
          socket!.writeEventsEnabled = false;
        }

        socket.listen(
          (event) {
            if (event == RawSocketEvent.write) {
              flush();
              return;
            }
            if (event != RawSocketEvent.read) return;
            Datagram? packet;
            while (active() && (packet = socket!.receive()) != null) {
              receive(packet!);
            }
          },
          onError: (Object error) {
            _log('udp.socket_error', {
              'ip': interface.address.address,
              'errorType': error.runtimeType.toString(),
            });
            socket?.close();
          },
        );
        var sent = 0;
        void send() {
          if (!active()) return;
          // The unicast to this interface's own IP also supports server and
          // cashier on one PC when Windows does not loop broadcasts back.
          for (final target in {
            interface.broadcast.address,
            interface.address.address,
          }) {
            pendingTargets.add(InternetAddress(target));
          }
          flush();
          sent++;
        }

        send();
        timers.add(
          Timer.periodic(retryInterval, (timer) {
            if (!active() || sent >= 3) {
              timer.cancel();
              return;
            }
            send();
            if (sent >= 3) timer.cancel();
          }),
        );
      } on SocketException catch (error) {
        _log('udp.bind_failed', {
          'ip': interface.address.address,
          'osCode': error.osError?.errorCode,
        });
        socket?.close();
      }
    }

    Future<void> start() async {
      String? manual;
      if (_manualConfigFile != null) {
        try {
          final exists = await _manualConfigFile.exists();
          _log(exists ? 'config.ini_read' : 'config.ini_missing', {
            'path': _manualConfigFile.path,
            'exists': exists,
            if (exists) 'bytes': await _manualConfigFile.length(),
          });
        } catch (error) {
          _log('config.ini_read_failed', {
            'path': _manualConfigFile.path,
            'errorType': error.runtimeType.toString(),
          });
        }
      }
      try {
        manual = await _manualAddress().timeout(requestTimeout);
      } catch (error) {
        if (!active()) return;
        _log('config.ini_error', {
          'errorType': error.runtimeType.toString(),
          'action': 'fix_config_then_reconnect',
        });
        _lastFailureReason = 'config';
        finish();
        return;
      }
      if (!active()) return;
      if (manual != null && manual.isNotEmpty) {
        _log('config.manual', {'endpoint': DiagnosticLog.endpoint(manual)});
        await check(manual);
        finish();
        return;
      }
      _log('config.automatic', {'reason': 'no_manual_address_parsed'});
      if (preferredBaseUrl.trim().isNotEmpty) {
        _log('discovery.saved_address', {
          'endpoint': DiagnosticLog.endpoint(preferredBaseUrl),
        });
        await check(ApiClient.normalizeBaseUrl(preferredBaseUrl));
      }
      if (!active()) return;
      List<DiscoveryInterface> interfaces;
      try {
        interfaces = await _localInterfaces().timeout(requestTimeout);
      } catch (error) {
        if (!active()) return;
        _log('network.enumeration_failed', {
          'errorType': error.runtimeType.toString(),
        });
        _lastFailureReason = 'network';
        interfaces = [];
      }
      if (!active()) return;
      _log('network.interfaces', {'count': interfaces.length});
      // Only UDP collection uses searchTimeout. Direct HTTP gets its full
      // request timeout; a stale saved address must not consume the UDP window.
      timers.add(
        Timer(searchTimeout, () {
          udpExpired = true;
          for (final timer in timers) {
            timer.cancel();
          }
          for (final socket in sockets) {
            socket.close();
          }
          // Replies received before the deadline may still be verifying HTTP.
          if (pendingProbes == 0) finish();
        }),
      );
      final addresses = <String>{};
      for (final interface in interfaces) {
        if (interface.address.type != InternetAddressType.IPv4 ||
            _linkLocal(interface.address) ||
            !addresses.add(interface.address.address)) {
          continue;
        }
        unawaited(listen(interface));
      }
      if (addresses.isEmpty) finish();
    }

    unawaited(start());
    try {
      return await done.future;
    } finally {
      if (generation == _generation) {
        _stop = null;
        for (final client in _clients.toList()) {
          client.close();
        }
        _clients.clear();
      }
    }
  }

  Future<DiscoveredServer?> _probe(
    String baseUrl,
    bool Function() active,
  ) async {
    final details = <String, Object?>{
      'endpoint': DiagnosticLog.endpoint(baseUrl),
      'timeoutMs': requestTimeout.inMilliseconds,
    };
    final uri = Uri.tryParse('$baseUrl/license/status');
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.userInfo.isNotEmpty) {
      _log('http.invalid_address', details);
      _lastFailureReason = 'invalid_address';
      return null;
    }
    final client = _clientFactory();
    _clients.add(client);
    _log('http.probe', details);
    try {
      final response = await (() async {
        final request = http.Request('GET', uri)
          ..followRedirects = false
          ..headers['Accept'] = 'application/json';
        return http.Response.fromStream(await client.send(request));
      })().timeout(requestTimeout);
      if (!active()) return null;
      if (response.statusCode != 200) {
        _log('http.status_error', {...details, 'status': response.statusCode});
        _lastFailureReason = 'http_status';
        return null;
      }
      final envelope = jsonDecode(utf8.decode(response.bodyBytes));
      if (envelope is! Map || envelope['code'] != 0) {
        _log('http.invalid_envelope', details);
        _lastFailureReason = 'protocol';
        return null;
      }
      final data = envelope['data'];
      // These exact camelCase fields come from the server's LicenseStatus.
      // An expired/missing license still identifies the server for login.
      if (data is! Map ||
          data['machineCode'] is! String ||
          (data['machineCode'] as String).trim().isEmpty ||
          data['licensePath'] is! String ||
          data['valid'] is! bool ||
          data['status'] is! String ||
          data['message'] is! String) {
        _log('http.contract_mismatch', details);
        _lastFailureReason = 'protocol';
        return null;
      }
      _log('http.verified', details);
      _lastFailureReason = null;
      return DiscoveredServer(
        baseUrl: baseUrl,
        machineCode: data['machineCode'] as String,
      );
    } on TimeoutException {
      if (!active()) return null;
      _log('http.probe_timeout', details);
      _lastFailureReason = 'timeout';
      return null;
    } catch (error) {
      if (!active()) return null;
      _log('http.probe_failed', {
        ...details,
        'errorType': error.runtimeType.toString(),
        if (error is SocketException) 'osCode': error.osError?.errorCode,
        if (error is SocketException) 'osMessage': error.osError?.message,
      });
      _lastFailureReason = error is SocketException ? 'socket' : 'transport';
      return null;
    } finally {
      _clients.remove(client);
      client.close();
    }
  }
}
