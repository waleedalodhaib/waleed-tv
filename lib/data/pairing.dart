import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';

import 'sync_service.dart';

/// Links your devices by themselves, with nothing to type.
///
/// Devices on the same home Wi-Fi find each other (the TV answers on a small
/// local port, the others look for it) and agree on one sync code. Nothing
/// secret is built into the app, so the public download can't open your data.
class Pairing {
  Pairing._();
  static final Pairing instance = Pairing._();

  static const _port = 47611;
  // So a device with two network links never mistakes itself for another one.
  final String _me = '${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(1 << 30)}';
  HttpServer? _server;
  bool _scanning = false;
  DateTime _lastScan = DateTime.fromMillisecondsSinceEpoch(0);
  AppLifecycleListener? _life;

  /// What the settings page shows.
  final state = ValueNotifier<String>('');

  Future<void> start() async {
    if (!SyncService.instance.available) return;
    await _serve();
    scan();
    _life ??= AppLifecycleListener(onResume: scan);
    // Until linked, keep looking quietly while the app is open.
    _retry ??= Timer.periodic(const Duration(seconds: 30), (_) async {
      if (await SyncService.instance.paired()) {
        _retry?.cancel();
      } else {
        scan();
      }
    });
  }

  Timer? _retry;

  // The TV always answers (it stays at home). A phone only answers until it
  // is linked, so it never answers on someone else's Wi-Fi afterwards.
  Future<void> _serve() async {
    if (_server != null) return;
    if (!Platform.isAndroid && await SyncService.instance.paired()) return;
    try {
      final s = await HttpServer.bind(InternetAddress.anyIPv4, _port, shared: true);
      _server = s;
      s.listen((req) async {
        try {
          if (req.uri.path != '/wtv' || !_private(req.connectionInfo?.remoteAddress.address ?? '')) {
            req.response.statusCode = 404;
            await req.response.close();
            return;
          }
          final mine = await SyncService.instance.code();
          final wasPaired = await SyncService.instance.paired();
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({'app': 'waleedtv', 'id': _me, 'code': mine, 'paired': wasPaired}));
          await req.response.close();
          final theirs = req.uri.queryParameters['code'];
          final theirPaired = req.uri.queryParameters['paired'] == '1';
          if (req.uri.queryParameters['id'] == _me) return;
          if (theirs != null && mine != null) await _agree(mine, wasPaired, theirs, theirPaired);
        } catch (_) {}
      });
    } catch (_) {}
  }

  static bool _private(String ip) {
    if (ip.startsWith('10.') || ip.startsWith('192.168.')) return true;
    final m = RegExp(r'^172\.(\d+)\.').firstMatch(ip);
    final n = m == null ? 0 : int.parse(m[1]!);
    return n >= 16 && n <= 31;
  }

  static bool _code(String c) => RegExp(r'^[A-Z0-9]{6,40}$').hasMatch(c);

  /// One code for both: an already-linked device keeps its code; otherwise
  /// the smaller code wins, so both sides reach the same answer.
  Future<void> _agree(String mine, bool minePaired, String theirs, bool theirPaired) async {
    if (!_code(theirs)) return;
    if (theirs == mine) {
      if (!minePaired) await SyncService.instance.setPaired(true);
      state.value = 'مربوط مع أجهزتك';
      return;
    }
    final iKeep = minePaired != theirPaired ? minePaired : mine.compareTo(theirs) < 0;
    if (iKeep) {
      if (!minePaired) await SyncService.instance.setPaired(true);
    } else {
      state.value = 'لقيت جهازك، أنقل البيانات…';
      await SyncService.instance.adopt(theirs);
    }
    state.value = 'مربوط مع أجهزتك';
  }

  Future<List<String>> _subnets() async {
    final out = <String>{};
    try {
      for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        final n = ni.name.toLowerCase();
        // Wi-Fi / Ethernet only (never the mobile-data network).
        if (!(n.startsWith('en') || n.startsWith('wl') || n.startsWith('eth'))) continue;
        for (final a in ni.addresses) {
          if (_private(a.address)) out.add(a.address);
        }
      }
    } catch (_) {}
    return out.toList();
  }

  /// Look for your other devices on this Wi-Fi.
  /// [force]: you asked for it in settings (also re-links a reinstalled device).
  Future<void> scan({bool force = false}) async {
    if (_scanning || !SyncService.instance.available) return;
    final paired = await SyncService.instance.paired();
    // Once linked, a device stops looking by itself.
    if (paired && !force) {
      state.value = 'مربوط مع أجهزتك';
      return;
    }
    if (!force && DateTime.now().difference(_lastScan) < const Duration(seconds: 8)) return;
    _scanning = true;
    _lastScan = DateTime.now();
    state.value = 'يبحث عن أجهزتك على نفس الواي فاي…';
    final client = HttpClient()..connectionTimeout = const Duration(milliseconds: 450);
    var found = false;
    try {
      final mine = await SyncService.instance.code();
      for (final self in await _subnets()) {
        final base = self.substring(0, self.lastIndexOf('.') + 1);
        final ips = [for (var i = 1; i < 255; i++) '$base$i'].where((ip) => ip != self).toList();
        for (var i = 0; i < ips.length && !found; i += 64) {
          await Future.wait(ips.skip(i).take(64).map((ip) async {
            try {
              final req = await client
                  .getUrl(Uri.parse('http://$ip:$_port/wtv?id=$_me&code=$mine&paired=${paired ? 1 : 0}'));
              final res = await req.close().timeout(const Duration(seconds: 3));
              final j = jsonDecode(await utf8.decoder.bind(res).join());
              if (j is Map && j['app'] == 'waleedtv' && j['id'] != _me && j['code'] is String && mine != null) {
                found = true;
                await _agree(mine, paired, j['code'] as String, j['paired'] == true);
              }
            } catch (_) {}
          }));
        }
      }
    } finally {
      client.close(force: true);
      _scanning = false;
    }
    if (!found) {
      state.value = await SyncService.instance.paired()
          ? 'مربوط مع أجهزتك'
          : 'ما لقيت جهاز ثاني للحين. افتح التطبيق على الجهازين وهم على نفس الواي فاي.';
    }
  }
}
