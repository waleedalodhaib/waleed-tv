import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// An HTTP client that looks addresses up with encrypted DNS (DNS-over-HTTPS)
/// instead of the network's DNS, for hosts the local DNS won't resolve.
/// TLS still verifies the real hostname.
class DohClient {
  DohClient._();
  static final DohClient instance = DohClient._();

  final _cache = <String, String>{};
  late final http.Client client = IOClient(_build());

  HttpClient _build() {
    final c = HttpClient();
    c.connectionTimeout = const Duration(seconds: 15);
    c.connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) async {
      final ip = await resolve(uri.host);
      final port = uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);
      final task = await Socket.startConnect(ip ?? uri.host, port);
      if (uri.scheme != 'https') return task;
      return ConnectionTask.fromSocket(
        task.socket.then((s) => SecureSocket.secure(s, host: uri.host)),
        task.cancel,
      );
    };
    return c;
  }

  /// IPv4 address for [host] from Cloudflare, then Google (both by IP).
  Future<String?> resolve(String host) async {
    final hit = _cache[host];
    if (hit != null) return hit;
    const resolvers = [
      'https://1.1.1.1/dns-query?type=A&name=',
      'https://8.8.8.8/resolve?type=A&name=',
    ];
    for (final r in resolvers) {
      try {
        final res = await http.get(Uri.parse('$r${Uri.encodeComponent(host)}'),
            headers: {'accept': 'application/dns-json'}).timeout(const Duration(seconds: 8));
        final j = jsonDecode(res.body);
        final answers = (j is Map ? j['Answer'] : null) as List? ?? const [];
        for (final a in answers.whereType<Map>()) {
          if (a['type'] == 1 && a['data'] is String) {
            _cache[host] = a['data'] as String;
            return _cache[host];
          }
        }
      } catch (_) {}
    }
    return null;
  }
}
