import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/torbox.dart';
import '../api/key_check.dart';
import '../api/translate.dart';
import '../api/ratings.dart';
import '../data/settings_store.dart';
import '../data/updater.dart';
import 'tv_pointer.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _ctrl = TextEditingController();
  bool? _keyOk;
  Map? _account;
  bool _busy = false;
  String? _updateText;
  int _quality = 3;
  bool _autoplay = true;
  bool _autoNext = true;
  String _audio = 'eng';
  final _mdbCtrl = TextEditingController();
  final _subdlCtrl = TextEditingController();
  final _tmdbCtrl = TextEditingController();
  final _geminiCtrl = TextEditingController();
  final _syncCtrl = TextEditingController();
  bool _arabic = true;
  Map<String, String>? _checks;
  bool _checking = false;

  Future<void> _checkKeys() async {
    setState(() {
      _checking = true;
      _checks = null;
    });
    Translate.instance.reset();
    RatingsService.instance.reset();
    final r = await Future.wait(
        [KeyCheck.tmdb(), KeyCheck.gemini(), KeyCheck.mdblist(), KeyCheck.subdl()]);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _checks = {'TMDB': r[0], 'Gemini': r[1], 'MDBList': r[2], 'SubDL': r[3]};
    });
  }
  int? _progress;

  @override
  void initState() {
    super.initState();
    () async {
      final q = await SettingsStore.instance.quality();
      final a = await SettingsStore.instance.autoplay();
      final n = await SettingsStore.instance.autoNext();
      final au = await SettingsStore.instance.audioLang();
      _mdbCtrl.text = await SettingsStore.instance.mdblistKey() ?? '';
      _subdlCtrl.text = await SettingsStore.instance.subdlKey() ?? '';
      _tmdbCtrl.text = await SettingsStore.instance.tmdbKey() ?? '';
      _geminiCtrl.text = await SettingsStore.instance.geminiKey() ?? '';
      _syncCtrl.text = await SettingsStore.instance.subSyncLink() ?? '';
      final ar = await SettingsStore.instance.arabicDescriptions();
      if (mounted) setState(() => _arabic = ar);
      if (mounted) {
        setState(() {
          _quality = q;
          _autoplay = a;
          _autoNext = n;
          _audio = au;
        });
      }
    }();
    SettingsStore.instance.torboxKey().then((k) async {
      if (!mounted) return;
      setState(() => _ctrl.text = k ?? '');
      if (k == null) return;
      setState(() => _busy = true);
      final acc = await TorBox.instance.account(k);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _account = acc;
        _keyOk = acc != null;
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
    final acc = await TorBox.instance.account(key);
    if (acc != null) await SettingsStore.instance.setTorboxKey(key);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _account = acc;
      _keyOk = acc != null;
      _ctrl.text = key;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(acc != null ? 'انحفظ المفتاح ✓' : 'المفتاح ما اشتغل، وما انحفظ'),
    ));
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
      backgroundColor: kBg,
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.all(28),
        children: [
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
          const Divider(height: 56),
          const Text('مفتاح TorBox',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text(
            'تلقاه في موقع TorBox ← Settings ← API Key. ينحفظ في هذا الجهاز بس.',
            style: TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: TvTextField(
                controller: _ctrl,
                hint: 'اضغط هنا والصق المفتاح',
                icon: Icons.key,
                obscure: _keyOk == true,
                onSubmitted: _saveKey,
              ),
            ),
            const SizedBox(width: 10),
            if (_busy)
              const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
            else if (_keyOk != null)
              Icon(_keyOk! ? Icons.check_circle : Icons.error,
                  color: _keyOk! ? Colors.greenAccent : Colors.redAccent),
          ]),
          if (_keyOk == true)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'المفتاح محفوظ ويشتغل ✓'
                '${_account?['email'] != null ? '\nالحساب: ${_account!['email']}' : ''}',
                style: const TextStyle(height: 1.5),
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
          const Text('التشغيل', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          const Text('الجودة المفضّلة', style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final q in const [(4, '4K'), (3, '1080p'), (2, '720p'), (0, 'أي جودة')])
              ChoiceChip(
                label: Text(q.$2),
                selected: _quality == q.$1,
                selectedColor: kAccent,
                onSelected: (_) {
                  setState(() => _quality = q.$1);
                  SettingsStore.instance.setQuality(q.$1);
                },
              ),
          ]),
          const SizedBox(height: 14),
          const Text('لغة الصوت المفضّلة (إذا الملف فيه أكثر من صوت)',
              style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final a in const [
              ('eng', 'الإنجليزية'),
              ('ara', 'العربية'),
              ('jpn', 'اليابانية'),
              ('kor', 'الكورية'),
              ('file', 'مثل ما في الملف'),
            ])
              ChoiceChip(
                label: Text(a.$2),
                selected: _audio == a.$1,
                selectedColor: kAccent,
                onSelected: (_) {
                  setState(() => _audio = a.$1);
                  SettingsStore.instance.setAudioLang(a.$1);
                },
              ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('شغّل أفضل رابط على طول'),
            subtitle: const Text('بدون ما تختار من قائمة الروابط'),
            value: _autoplay,
            activeColor: kAccent,
            onChanged: (v) {
              setState(() => _autoplay = v);
              SettingsStore.instance.setAutoplay(v);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('شغّل الحلقة اللي بعدها تلقائيًا'),
            value: _autoNext,
            activeColor: kAccent,
            onChanged: (v) {
              setState(() => _autoNext = v);
              SettingsStore.instance.setAutoNext(v);
            },
          ),
          const Divider(height: 56),
          const Text('المفاتيح', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(children: [_Btn('اختبر كل المفاتيح', Icons.fact_check, _checkKeys)]),
          if (_checking)
            const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator(color: kAccent)),
          if (_checks != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final e in _checks!.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('${e.key}: ${e.value}',
                        style: TextStyle(
                            color: e.value.contains('✓') ? Colors.greenAccent : Colors.orangeAccent)),
                  ),
              ]),
            ),
          const Divider(height: 56),
          const Text('الترجمة واللغة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('وصف الأفلام والمسلسلات بالعربي'),
            value: _arabic,
            activeColor: kAccent,
            onChanged: (v) {
              setState(() => _arabic = v);
              SettingsStore.instance.setArabicDescriptions(v);
            },
          ),
          const Text(
            'الوصف العربي الرسمي يجي من TMDB (مفتاح مجاني من themoviedb.org ← Settings ← API). '
            'وإذا ما له وصف عربي، يترجمه الذكاء الاصطناعي Gemini بالمعنى مو حرفيًا (مفتاح مجاني من aistudio.google.com ← Get API key). '
            'بدون المفتاحين يطلع الوصف بالإنجليزي.',
            style: TextStyle(color: Colors.white70, height: 1.5),
          ),
          const SizedBox(height: 10),
          _KeyField(
            controller: _tmdbCtrl,
            hint: 'مفتاح TMDB',
            onSave: (v) async {
              await SettingsStore.instance.setTmdbKey(v);
              Translate.instance.reset();
              RatingsService.instance.reset();
            },
          ),
          const SizedBox(height: 14),
          _KeyField(
            controller: _geminiCtrl,
            hint: 'مفتاح Gemini',
            onSave: (v) async {
              await SettingsStore.instance.setGeminiKey(v);
              Translate.instance.reset();
              RatingsService.instance.reset();
            },
          ),
          const SizedBox(height: 20),
          const Text(
            'ترجمات SubDL: أضف مفتاحك المجاني من subdl.com (حسابك ← API). ترجمات OpenSubtitles تشتغل بدون مفتاح.',
            style: TextStyle(color: Colors.white70, height: 1.5),
          ),
          const SizedBox(height: 10),
          _KeyField(
            controller: _subdlCtrl,
            hint: 'مفتاح SubDL',
            onSave: (v) => SettingsStore.instance.setSubdlKey(v),
          ),
          const SizedBox(height: 20),
          const Text(
            'Subtitle Sync: ترجمة مضبوطة على توقيت الملف اللي تشغله بالضبط، وتشتغل تلقائيًا مع كل حلقة. '
            'الصق رابط إضافة Subtitle Sync حقك (من VortX في جوالك: أيقونة 🔗 جنبها).',
            style: TextStyle(color: Colors.white70, height: 1.5),
          ),
          const SizedBox(height: 10),
          _KeyField(
            controller: _syncCtrl,
            hint: 'رابط Subtitle Sync',
            onSave: (v) => SettingsStore.instance.setSubSyncLink(v),
          ),
          const Divider(height: 56),
          const Text('تقييم Rotten Tomatoes (اختياري)',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text(
            'تقييم IMDb يطلع على البوسترات بدون أي شيء. عشان يطلع Rotten Tomatoes بجانبه، أضف مفتاح MDBList المجاني (mdblist.com ← Preferences ← API).',
            style: TextStyle(color: Colors.white70, height: 1.5),
          ),
          const SizedBox(height: 10),
          _KeyField(
            controller: _mdbCtrl,
            hint: 'مفتاح MDBList',
            onSave: (v) async {
              await SettingsStore.instance.setMdblistKey(v);
              Translate.instance.reset();
              RatingsService.instance.reset();
            },
          ),
          const Divider(height: 56),
          const Text('المؤشر', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text(
            'الأسهم تحرك المؤشر، وزر الوسط يضغط، والوصول لطرف الشاشة يمرّر الصفحة. زر القائمة في الريموت يشغّله ويطفيه.',
            style: TextStyle(color: Colors.white70, height: 1.5),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: TvPointer.instance.enabled,
            builder: (_, on, __) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('استخدم المؤشر'),
              value: on,
              activeColor: kAccent,
              onChanged: (v) => TvPointer.instance.setEnabled(v),
            ),
          ),
          const Divider(height: 56),
          const Text(
            'This product uses the TMDB API but is not endorsed or certified by TMDB.',
            style: TextStyle(color: Colors.white38, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _KeyField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final Future<void> Function(String) onSave;
  const _KeyField({required this.controller, required this.hint, required this.onSave});

  @override
  Widget build(BuildContext context) {
    Future<void> save() async {
      await onSave(controller.text);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('انحفظ ✓')));
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TvTextField(
        controller: controller,
        hint: 'اضغط هنا وأدخل $hint',
        icon: Icons.key,
        onSubmitted: (_) => save(),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 12, children: [
        _Btn('حفظ', Icons.save, save),
        _Btn('لصق', Icons.content_paste, () async {
          final d = await Clipboard.getData(Clipboard.kTextPlain);
          if (d?.text != null) {
            controller.text = d!.text!.trim();
            await save();
          }
        }),
      ]),
    ]);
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
