import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/torbox.dart';
import '../data/settings_store.dart';
import '../data/updater.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _ctrl = TextEditingController();
  bool? _keyOk;
  bool _busy = false;
  String? _updateText;
  int? _progress;

  @override
  void initState() {
    super.initState();
    SettingsStore.instance.torboxKey().then((k) {
      if (!mounted) return;
      setState(() {
        _ctrl.text = k ?? '';
        _keyOk = k == null ? null : true;
      });
    });
  }

  Future<void> _saveKey([String? value]) async {
    final key = (value ?? _ctrl.text).trim();
    if (key.isEmpty) {
      await SettingsStore.instance.setTorboxKey(null);
      setState(() => _keyOk = null);
      return;
    }
    setState(() => _busy = true);
    final ok = await TorBox.instance.validate(key);
    if (ok) await SettingsStore.instance.setTorboxKey(key);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _keyOk = ok;
      _ctrl.text = key;
    });
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text?.trim();
    if (t != null && t.isNotEmpty) await _saveKey(t);
  }

  Future<void> _checkUpdate() async {
    setState(() => _updateText = 'أشيّك…');
    final n = await Updater.newerBuild();
    if (!mounted) return;
    if (n == null) {
      setState(() => _updateText = 'عندك آخر نسخة');
      return;
    }
    if (!Updater.canSelfInstall) {
      setState(() => _updateText = 'فيه نسخة جديدة ($n). ثبّتها بـ Sideloadly أو AltStore.');
      return;
    }
    setState(() => _updateText = 'فيه نسخة جديدة ($n)، أنزّلها…');
    try {
      await for (final p in Updater.installAndroid()) {
        if (mounted) setState(() => _progress = p);
      }
    } catch (_) {
      if (mounted) setState(() => _updateText = 'ما قدرت أنزّل التحديث، جرّب بعدين');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.all(28),
        children: [
          const Text('مفتاح TorBox',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text(
            'تلقاه في موقع TorBox ← Settings ← API Key. ينحفظ في هذا الجهاز بس.',
            style: TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _ctrl,
            obscureText: _keyOk == true,
            onSubmitted: _saveKey,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              hintText: 'الصق المفتاح هنا',
              suffixIcon: _busy
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                  : _keyOk == null
                      ? null
                      : Icon(_keyOk! ? Icons.check_circle : Icons.error,
                          color: _keyOk! ? Colors.greenAccent : Colors.redAccent),
            ),
          ),
          if (_keyOk == false)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('المفتاح غلط أو الاشتراك منتهي', style: TextStyle(color: Colors.redAccent)),
            ),
          const SizedBox(height: 14),
          Wrap(spacing: 12, runSpacing: 12, children: [
            _Btn('حفظ', Icons.save, () => _saveKey()),
            _Btn('لصق من الحافظة', Icons.content_paste, _paste),
          ]),
          const Divider(height: 56),
          const Text('التحديثات', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text('النسخة الحالية: ${Updater.currentBuild}',
              style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 14),
          Wrap(children: [_Btn('شيّك على التحديث', Icons.system_update, _checkUpdate)]),
          if (_updateText != null)
            Padding(padding: const EdgeInsets.only(top: 12), child: Text(_updateText!)),
          if (_progress != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(value: _progress! / 100, color: kAccent),
            ),
        ],
      ),
    );
  }
}

class _Btn extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _Btn(this.label, this.icon, this.onTap);

  @override
  Widget build(BuildContext context) => TvFocusable(
        radius: const BorderRadius.all(Radius.circular(24)),
        focusScale: 1.05,
        onTap: onTap,
        child: Container(
          color: kAccent,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: Colors.black),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ]),
        ),
      );
}
