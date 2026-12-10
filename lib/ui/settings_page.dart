import 'dart:io';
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
import 'player_page.dart';
import '../data/pairing.dart';
import '../api/models.dart';
import '../api/stremio.dart';
import 'profiles_page.dart';
import '../data/sync_service.dart';
import '../api/trakt.dart';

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
  bool _heroTrailers = true;
  double _audioDelay = 0;
  String _engine = 'exo';
  double _subSize = 44;
  int _subColor = 0xFFFFFFFF;
  bool _subBg = false;
  final _m3uCtrl = TextEditingController();
  String? _syncCode;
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
      final ht = await SettingsStore.instance.heroTrailers();
      final ad = await SettingsStore.instance.audioDelay();
      final en = await SettingsStore.instance.engine();
      if (mounted) {
        setState(() {
          _audioDelay = ad;
          _engine = en;
        });
      }
      final ss = await SettingsStore.instance.subSize();
      final sc = await SettingsStore.instance.subColor();
      final sb = await SettingsStore.instance.subBackground();
      if (mounted) {
        setState(() {
          _subSize = ss;
          _subColor = sc;
          _subBg = sb;
        });
      }
      final au = await SettingsStore.instance.audioLang();
      _mdbCtrl.text = await SettingsStore.instance.mdblistKey() ?? '';
      _subdlCtrl.text = await SettingsStore.instance.subdlKey() ?? '';
      _tmdbCtrl.text = await SettingsStore.instance.tmdbKey() ?? '';
      _geminiCtrl.text = await SettingsStore.instance.geminiKey() ?? '';
      _syncCtrl.text = await SettingsStore.instance.subSyncLink() ?? '';
      _m3uCtrl.text = await SettingsStore.instance.m3uLink() ?? '';
      _syncCode = await SyncService.instance.code();
      final ar = await SettingsStore.instance.arabicDescriptions();
      if (mounted) setState(() => _arabic = ar);
      if (mounted) {
        setState(() {
          _quality = q;
          _autoplay = a;
          _autoNext = n;
          _heroTrailers = ht;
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

  Future<void> _traktLogin(BuildContext context) async {
    final start = await Trakt.instance.startDeviceLogin();
    if (start == null || !context.mounted) return;
    final (code, url, device, interval, expires) = start;
    var open = true;
    () async {
      final end = DateTime.now().add(Duration(seconds: expires));
      while (open && DateTime.now().isBefore(end)) {
        await Future.delayed(Duration(seconds: interval));
        if (!open) return;
        final r = await Trakt.instance.pollDeviceLogin(device);
        if (r != null) {
          if (open && context.mounted) Navigator.of(context).pop();
          return;
        }
      }
    }();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('ربط Trakt'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('من جوالك افتح:\n$url\nواكتب الرمز:', textAlign: TextAlign.center,
              style: const TextStyle(height: 1.6)),
          const SizedBox(height: 14),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(code,
                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: 6, color: kAccent)),
          ),
          const SizedBox(height: 14),
          const LinearProgressIndicator(color: kAccent),
        ]),
        actions: [TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء'))],
      ),
    );
    open = false;
  }

  Widget _hint(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(t, style: const TextStyle(color: Colors.white60, height: 1.55, fontSize: 14)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: AmbientBackground(
        child: Padding(
          padding: EdgeInsets.fromLTRB(sideMargin(context), 26, sideMargin(context), 0),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(children: [
              const BackArrow(),
              const Text('الإعدادات', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: kAccent.withValues(alpha: 0.14),
                ),
                child: Text('Waleed TV · ${Updater.currentBuild}',
                    style: const TextStyle(color: kAccent, fontWeight: FontWeight.w700)),
              ),
            ]),
            const SizedBox(height: 20),
            Expanded(child: _SettingsLayout(sections: <_Section>[
              _Section(
                icon: Icons.system_update_alt_rounded,
                title: 'التحديثات',
                children: [
                  _hint('النسخة الحالية: ${Updater.currentBuild}'),
                  Wrap(children: [_Btn('شيّك على التحديث', Icons.refresh_rounded, _checkUpdate)]),
                  if (_updateText != null)
                    Padding(padding: const EdgeInsets.only(top: 12), child: Text(_updateText!)),
                  if (_progress != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                            value: _progress! / 100, color: kAccent, minHeight: 6),
                      ),
                    ),
                ],
              ),
              _Section(
                icon: Icons.people_alt_rounded,
                title: 'الملفات والمزامنة',
                children: [
                  _hint('لكل شخص ملف بقائمته ومكان توقفه. ومع المزامنة يكمل من نفس المكان على التلفزيون والجوال.'),
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    _Btn('الملفات الشخصية', Icons.people_alt_rounded, () => ProfilesPage.open(context)),
                  ]),
                  const SizedBox(height: 16),
                  if (!SyncService.instance.available)
                    _hint('المزامنة بين الأجهزة تتفعّل في التحديث الجاي.')
                  else ...[
                    ValueListenableBuilder<bool>(
                      valueListenable: SyncService.instance.linked,
                      builder: (_, on, __) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: (on ? Colors.greenAccent : Colors.white).withValues(alpha: 0.07),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(children: [
                          Icon(on ? Icons.check_circle_rounded : Icons.wifi_find_rounded,
                              color: on ? Colors.greenAccent : Colors.white70),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ValueListenableBuilder<String>(
                              valueListenable: Pairing.instance.state,
                              builder: (_, st, __) => Text(
                                on
                                    ? 'أجهزتك مربوطة: الإضافات والمفاتيح والمشاهدات والقوائم تنتقل بينها مباشرة.'
                                    : (st.isEmpty ? 'يبحث عن أجهزتك على نفس الواي فاي…' : st),
                                style: const TextStyle(height: 1.5),
                              ),
                            ),
                          ),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _hint('الربط تلقائي بدون رمز: افتح التطبيق على التلفزيون والآيفون وهم على نفس الواي فاي مرة وحدة.'),
                    ValueListenableBuilder<String?>(
                      valueListenable: SyncService.instance.status,
                      builder: (_, st, __) => st == null ? const SizedBox() : _hint(st),
                    ),
                    Wrap(spacing: 12, runSpacing: 12, children: [
                      _Btn('زامن الحين', Icons.sync_rounded, () => SyncService.instance.syncNow()),
                      _Btn('ابحث عن أجهزتي', Icons.wifi_find_rounded, () => Pairing.instance.scan(force: true)),
                    ]),
                  ],
                ],
              ),
              if (Trakt.instance.available)
                _Section(
                  icon: Icons.check_circle_rounded,
                  title: 'Trakt',
                  children: [
                    ValueListenableBuilder<String?>(
                      valueListenable: Trakt.instance.user,
                      builder: (context, u, _) {
                        if (u == null) {
                          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            _hint('يسجّل اللي تخلص مشاهدته في Trakt، ويعطيك توصيات وقائمة مشاهدة وإحصائيات.'),
                            Wrap(children: [_Btn('اربط Trakt', Icons.link_rounded, () => _traktLogin(context))]),
                          ]);
                        }
                        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          _Status(ok: true, text: 'مربوط بحساب $u'),
                          FutureBuilder<(int, int, int)?>(
                            future: Trakt.instance.stats(),
                            builder: (_, st) {
                              final v = st.data;
                              if (v == null) return const SizedBox();
                              return Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: _hint('شاهدت ${v.$1} فيلم و${v.$2} حلقة · ${(v.$3 / 60).round()} ساعة'),
                              );
                            },
                          ),
                          const SizedBox(height: 10),
                          Wrap(children: [_Btn('فك الربط', Icons.link_off_rounded, Trakt.instance.signOut)]),
                        ]);
                      },
                    ),
                  ],
                ),
              const _Section(
                icon: Icons.link_rounded,
                title: 'روابط الإضافات',
                children: [_AddonManager()],
              ),
              _Section(
                icon: Icons.bolt_rounded,
                title: 'TorBox',
                children: [
                  _hint('تلقاه في موقع TorBox ← Settings ← API Key. ينحفظ في هذا الجهاز بس.'),
                  Row(children: [
                    Expanded(
                      child: TvTextField(
                        controller: _ctrl,
                        hint: 'اضغط هنا والصق المفتاح',
                        icon: Icons.key_rounded,
                        obscure: _keyOk == true,
                        onSubmitted: _saveKey,
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (_busy)
                      const SizedBox(
                          width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    else if (_keyOk != null)
                      Icon(_keyOk! ? Icons.check_circle_rounded : Icons.error_rounded,
                          color: _keyOk! ? Colors.greenAccent : Colors.redAccent),
                  ]),
                  if (_keyOk == true)
                    _Status(
                      ok: true,
                      text: 'المفتاح محفوظ ويشتغل'
                          '${_account?['email'] != null ? ' · ${_account!['email']}' : ''}',
                    ),
                  if (_keyOk == false) const _Status(ok: false, text: 'المفتاح غلط أو الاشتراك منتهي'),
                  const SizedBox(height: 12),
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    _Btn('حفظ', Icons.save_rounded, () => _saveKey()),
                    _Btn('لصق', Icons.content_paste_rounded, _paste),
                  ]),
                ],
              ),
              _Section(
                icon: Icons.play_circle_outline_rounded,
                title: 'التشغيل',
                children: [
                  _hint('جرّب المشغّل بمقطع قصير: تشوف الأزرار وتتأكد إن الصوت مطابق للصورة.'),
                  Wrap(children: [
                    _Btn('جرّب المشغّل', Icons.play_arrow_rounded, () {
                      Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
                        builder: (_) => PlayerPage(
                          meta: MetaItem(id: 'test', type: 'movie', name: 'تجربة المشغّل'),
                          type: 'movie',
                          videoId: 'test',
                          stream: StreamItem(addonName: 'test', name: 'test', title: 'test', rank: 3),
                          url: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
                        ),
                      ));
                    }),
                  ]),
                  const SizedBox(height: 16),
                  _hint('الجودة المفضّلة'),
                  _Pills<int>(
                    value: _quality,
                    options: const [(4, '4K'), (3, '1080p'), (2, '720p'), (0, 'أي جودة')],
                    onChanged: (v) {
                      setState(() => _quality = v);
                      SettingsStore.instance.setQuality(v);
                    },
                  ),
                  const SizedBox(height: 16),
                  _hint('لغة الصوت المفضّلة'),
                  _Pills<String>(
                    value: _audio,
                    options: const [
                      ('orig', 'الأصلية للعمل'),
                      ('eng', 'الإنجليزية'),
                      ('ara', 'العربية'),
                      ('jpn', 'اليابانية'),
                      ('kor', 'الكورية'),
                      ('file', 'مثل الملف'),
                    ],
                    onChanged: (v) {
                      setState(() => _audio = v);
                      SettingsStore.instance.setAudioLang(v);
                    },
                  ),
                  const SizedBox(height: 16),
                  _Toggle(
                    title: 'شغّل أفضل رابط على طول',
                    subtitle: 'بدون قائمة الروابط',
                    value: _autoplay,
                    onChanged: (v) {
                      setState(() => _autoplay = v);
                      SettingsStore.instance.setAutoplay(v);
                    },
                  ),
                  if (Platform.isAndroid) ...[
                    _hint('محرك التشغيل. ExoPlayer أسلس وأخف ويضبط تأخير البلوتوث تلقائيًا، ولو ما شغّل ملف ينتقل لـ mpv لحاله.'),
                    _Pills<String>(
                      value: _engine,
                      options: const [('exo', 'ExoPlayer (مستحسن)'), ('mpv', 'mpv')],
                      onChanged: (v) {
                        setState(() => _engine = v);
                        SettingsStore.instance.setEngine(v);
                      },
                    ),
                    const SizedBox(height: 16),
                  ],
                  _hint('تقديم الصوت (لسماعات البلوتوث والساوندبار، مع mpv). يتحفظ لهذا الجهاز.'),
                  _Pills<double>(
                    value: _audioDelay,
                    options: const [
                      (0.0, 'بدون'),
                      (-0.1, '100 ms'),
                      (-0.15, '150 ms'),
                      (-0.2, '200 ms'),
                      (-0.25, '250 ms'),
                      (-0.3, '300 ms'),
                      (-0.4, '400 ms'),
                    ],
                    onChanged: (v) {
                      setState(() => _audioDelay = v);
                      SettingsStore.instance.setAudioDelay(v);
                    },
                  ),
                  const SizedBox(height: 16),
                  _Toggle(
                    title: 'إعلان متحرك في الواجهة',
                    subtitle: 'يشتغل بدون صوت لما تقف على البانر',
                    value: _heroTrailers,
                    onChanged: (v) {
                      setState(() => _heroTrailers = v);
                      SettingsStore.instance.setHeroTrailers(v);
                    },
                  ),
                  _Toggle(
                    title: 'الحلقة اللي بعدها تلقائيًا',
                    value: _autoNext,
                    onChanged: (v) {
                      setState(() => _autoNext = v);
                      SettingsStore.instance.setAutoNext(v);
                    },
                  ),
                ],
              ),
              _Section(
                icon: Icons.format_size_rounded,
                title: 'شكل الترجمة',
                children: [
                  // Live preview
                  Container(
                    height: 120,
                    alignment: Alignment.bottomCenter,
                    padding: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: const LinearGradient(colors: [Color(0xFF334155), Color(0xFF0F172A)]),
                    ),
                    child: Text('هذا شكل الترجمة أثناء المشاهدة',
                        style: TextStyle(
                          fontSize: _subSize * 0.55,
                          fontWeight: FontWeight.w600,
                          color: Color(_subColor),
                          backgroundColor: _subBg ? const Color(0xAA000000) : Colors.transparent,
                          shadows: _subBg ? null : const [Shadow(color: Colors.black, blurRadius: 6)],
                        )),
                  ),
                  const SizedBox(height: 16),
                  _hint('الحجم'),
                  _Pills<double>(
                    value: _subSize,
                    options: const [(34, 'صغير'), (44, 'متوسط'), (56, 'كبير'), (70, 'كبير جدًا')],
                    onChanged: (v) {
                      setState(() => _subSize = v);
                      SettingsStore.instance.setSubSize(v);
                    },
                  ),
                  const SizedBox(height: 16),
                  _hint('اللون'),
                  _Pills<int>(
                    value: _subColor,
                    options: const [(0xFFFFFFFF, 'أبيض'), (0xFFFDE047, 'أصفر'), (0xFF7DD3FC, 'سماوي')],
                    onChanged: (v) {
                      setState(() => _subColor = v);
                      SettingsStore.instance.setSubColor(v);
                    },
                  ),
                  const SizedBox(height: 16),
                  _Toggle(
                    title: 'خلفية سوداء خلف الكلام',
                    subtitle: 'أوضح على المشاهد الفاتحة',
                    value: _subBg,
                    onChanged: (v) {
                      setState(() => _subBg = v);
                      SettingsStore.instance.setSubBackground(v);
                    },
                  ),
                ],
              ),
              _Section(
                icon: Icons.translate_rounded,
                title: 'الوصف العربي',
                children: [
                  _Toggle(
                    title: 'وصف الأفلام والمسلسلات بالعربي',
                    value: _arabic,
                    onChanged: (v) {
                      setState(() => _arabic = v);
                      SettingsStore.instance.setArabicDescriptions(v);
                    },
                  ),
                  _hint('الوصف الرسمي من TMDB، وإذا ما فيه عربي يترجمه Gemini بالمعنى.'),
                  _KeyField(
                    controller: _tmdbCtrl,
                    hint: 'مفتاح TMDB',
                    onSave: (v) async {
                      await SettingsStore.instance.setTmdbKey(v);
                      Translate.instance.reset();
                    },
                  ),
                  const SizedBox(height: 14),
                  _KeyField(
                    controller: _geminiCtrl,
                    hint: 'مفتاح Gemini',
                    onSave: (v) async {
                      await SettingsStore.instance.setGeminiKey(v);
                      Translate.instance.reset();
                    },
                  ),
                ],
              ),
              _Section(
                icon: Icons.closed_caption_rounded,
                title: 'الترجمات',
                children: [
                  _hint('Subtitle Sync يضبط الترجمة على توقيت الملف ويشتغل تلقائيًا مع كل حلقة. '
                      'الصق رابط الإضافة حقك من VortX (أيقونة 🔗).'),
                  _KeyField(
                    controller: _syncCtrl,
                    hint: 'رابط Subtitle Sync',
                    onSave: (v) => SettingsStore.instance.setSubSyncLink(v),
                  ),
                  const SizedBox(height: 16),
                  _hint('SubDL: مفتاح مجاني من subdl.com. OpenSubtitles يشتغل بدون مفتاح.'),
                  _KeyField(
                    controller: _subdlCtrl,
                    hint: 'مفتاح SubDL',
                    onSave: (v) => SettingsStore.instance.setSubdlKey(v),
                  ),
                ],
              ),
              _Section(
                icon: Icons.star_rate_rounded,
                title: 'التقييمات',
                children: [
                  _hint('IMDb يطلع بدون إعداد. Rotten Tomatoes يحتاج مفتاح MDBList المجاني.'),
                  _KeyField(
                    controller: _mdbCtrl,
                    hint: 'مفتاح MDBList',
                    onSave: (v) async {
                      await SettingsStore.instance.setMdblistKey(v);
                      RatingsService.instance.reset();
                    },
                  ),
                ],
              ),
              _Section(
                icon: Icons.live_tv_rounded,
                title: 'القنوات المباشرة',
                children: [
                  _hint('الصق رابط قائمة قنوات M3U (من مزوّد الاشتراك حقك). تطلع في القائمة الجانبية ← قنوات مباشرة.'),
                  _KeyField(
                    controller: _m3uCtrl,
                    hint: 'رابط M3U',
                    onSave: (v) => SettingsStore.instance.setM3uLink(v),
                  ),
                ],
              ),
              _Section(
                icon: Icons.fact_check_rounded,
                title: 'فحص المفاتيح',
                children: [
                  _hint('يتأكد إن كل مفتاح شغال، ويقول لك وش الخطأ إذا فيه.'),
                  Wrap(children: [_Btn('اختبر كل المفاتيح', Icons.fact_check_rounded, _checkKeys)]),
                  if (_checking)
                    const Padding(
                        padding: EdgeInsets.only(top: 14), child: LinearProgressIndicator(color: kAccent)),
                  if (_checks != null)
                    for (final e in _checks!.entries)
                      _Status(ok: e.value.contains('✓'), text: '${e.key}: ${e.value}'),
                ],
              ),
              _Section(
                icon: Icons.mouse_rounded,
                title: 'المؤشر',
                children: [
                  _hint('الأسهم تحرك المؤشر، الوسط يضغط، ومسكه يفتح الخيارات. زر القائمة يشغّله ويطفيه.'),
                  ValueListenableBuilder<bool>(
                    valueListenable: TvPointer.instance.enabled,
                    builder: (_, on, __) => _Toggle(
                      title: 'استخدم المؤشر',
                      value: on,
                      onChanged: (v) => TvPointer.instance.setEnabled(v),
                    ),
                  ),
                ],
              ),
            ])),
          ],
        ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<Widget> children;
  const _Section({required this.icon, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: const Color(0xFF111A2A).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(16),
        
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(colors: [kAccent, kAccent.withValues(alpha: 0.55)]),
            ),
            child: Icon(icon, color: const Color(0xFF04121F)),
          ),
          const SizedBox(width: 12),
          Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 16),
        ...children,
      ]),
    );
  }
}

class _Status extends StatelessWidget {
  final bool ok;
  final String text;
  const _Status({required this.ok, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: (ok ? Colors.greenAccent : Colors.orangeAccent).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.info_rounded,
              size: 18, color: ok ? Colors.greenAccent : Colors.orangeAccent),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
        ]),
      );
}

class _Toggle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _Toggle({required this.title, this.subtitle, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TvFocusable(
          focusScale: 1.02,
          radius: const BorderRadius.all(Radius.circular(16)),
          onTap: () => onChanged(!value),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            color: Colors.white.withValues(alpha: 0.05),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                  if (subtitle != null)
                    Text(subtitle!, style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
                ]),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 52,
                height: 30,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: value ? kAccent : Colors.white24,
                ),
                child: AnimatedAlign(
                  duration: const Duration(milliseconds: 160),
                  alignment: value ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
}

class _Pills<T> extends StatelessWidget {
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  const _Pills({required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 10, runSpacing: 10, children: [
        for (final o in options)
          TvFocusable(
            focusScale: 1.06,
            radius: const BorderRadius.all(Radius.circular(22)),
            onTap: () => onChanged(o.$1),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              color: o.$1 == value ? Colors.white.withValues(alpha: 0.92) : Colors.white.withValues(alpha: 0.07),
              child: Text(o.$2,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: o.$1 == value ? const Color(0xFF0B0F18) : Colors.white)),
            ),
          ),
      ]);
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
        radius: const BorderRadius.all(Radius.circular(10)),
        focusScale: 1.04,
        ring: false,
        onTap: onTap,
        child: GlassButtonBody(icon: icon, label: label, small: true),
      );
}


/// Netflix/Shahid-style settings: categories on one side, the chosen
/// category on the other (moving through the list shows each one).
/// Narrow screens (iPhone portrait): categories as a scrolling strip on top.
class _SettingsLayout extends StatefulWidget {
  final List<_Section> sections;
  const _SettingsLayout({required this.sections});
  @override
  State<_SettingsLayout> createState() => _SettingsLayoutState();
}

class _SettingsLayoutState extends State<_SettingsLayout> {
  static const _order = [
    'الملفات والمزامنة', 'الإضافات', 'التشغيل', 'شكل الترجمة', 'Trakt', 'المؤشر', 'التحديثات',
  ];
  // Everything that needs a key or a link lives together under "الإضافات".
  static const _addons = [
    'روابط الإضافات',
    'TorBox', 'الترجمات', 'الوصف العربي', 'التقييمات', 'القنوات المباشرة', 'فحص المفاتيح',
  ];
  int _sel = 0;

  List<_Section> get _sorted {
    final parts = widget.sections.where((s) => _addons.contains(s.title)).toList()
      ..sort((a, b) => _addons.indexOf(a.title).compareTo(_addons.indexOf(b.title)));
    final l = [
      ...widget.sections.where((s) => !_addons.contains(s.title)),
      if (parts.isNotEmpty)
        _Section(
          icon: Icons.extension_rounded,
          title: 'الإضافات',
          children: [
            for (var i = 0; i < parts.length; i++) ...[
              if (i > 0)
                Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 22), color: Colors.white10),
              Row(children: [
                Icon(parts[i].icon, size: 20, color: kAccent),
                const SizedBox(width: 10),
                Text(parts[i].title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 12),
              ...parts[i].children,
            ],
          ],
        ),
    ];
    int rank(_Section s) {
      final i = _order.indexOf(s.title);
      return i < 0 ? 99 : i;
    }
    l.sort((a, b) => rank(a).compareTo(rank(b)));
    return l;
  }

  Widget _content(_Section s) => ListView(
        padding: EdgeInsets.only(bottom: 40 + MediaQuery.viewPaddingOf(context).bottom),
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: KeyedSubtree(key: ValueKey(s.title), child: s),
          ),
          const SizedBox(height: 26),
          const Text('This product uses the TMDB API but is not endorsed or certified by TMDB.',
              style: TextStyle(color: Colors.white24, fontSize: 11)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final list = _sorted;
    if (_sel >= list.length) _sel = 0;
    final wide = MediaQuery.sizeOf(context).width > 760;
    if (!wide) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 50,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => _NavChip(
              icon: list[i].icon,
              label: list[i].title,
              selected: i == _sel,
              onTap: () => setState(() => _sel = i),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Expanded(child: _content(list[_sel])),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: 290,
        child: ListView(children: [
          for (var i = 0; i < list.length; i++)
            _NavItem(
              autofocus: i == 0,
              icon: list[i].icon,
              label: list[i].title,
              selected: i == _sel,
              onFocus: () => setState(() => _sel = i),
            ),
        ]),
      ),
      Container(
        width: 1,
        margin: const EdgeInsets.symmetric(horizontal: 22),
        color: Colors.white10,
      ),
      Expanded(child: _content(list[_sel])),
    ]);
  }
}

class _NavItem extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool autofocus;
  final VoidCallback onFocus;
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onFocus,
    this.autofocus = false,
  });
  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) {
    final on = widget.selected || _focused;
    final color = on ? Colors.white : Colors.white.withValues(alpha: 0.55);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: TvFocusable(
        autofocus: widget.autofocus,
        focusScale: 1.0,
        ring: false,
        radius: const BorderRadius.all(Radius.circular(10)),
        onFocus: (f) {
          setState(() => _focused = f);
          if (f) widget.onFocus();
        },
        onTap: widget.onFocus,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          color: _focused
              ? Colors.white.withValues(alpha: 0.16)
              : widget.selected
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.transparent,
          child: Row(children: [
            Icon(widget.icon, size: 22, color: on ? kAccent : color),
            const SizedBox(width: 14),
            Expanded(
              child: Text(widget.label,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                    color: color,
                  )),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 3,
              height: widget.selected ? 22 : 0,
              decoration: BoxDecoration(color: kAccent, borderRadius: BorderRadius.circular(2)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _NavChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _NavChip({required this.icon, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => TvFocusable(
        focusScale: 1.04,
        radius: const BorderRadius.all(Radius.circular(14)),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? Colors.white.withValues(alpha: 0.92) : Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: selected ? const Color(0xFF0B0F18) : Colors.white70),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected ? const Color(0xFF0B0F18) : Colors.white,
                )),
          ]),
        ),
      );
}


/// One box to paste an add-on link; the added add-ons are listed below,
/// each showing whether it answers right now (like Stremio / VortX).
class _AddonManager extends StatefulWidget {
  const _AddonManager();
  @override
  State<_AddonManager> createState() => _AddonManagerState();
}

class _AddonManagerState extends State<_AddonManager> {
  final _ctrl = TextEditingController();
  List<String> _urls = [];
  final _status = <String, Addon?>{}; // null value = not answering
  final _checking = <String>{};
  bool _adding = false;
  String? _msg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _urls = await SettingsStore.instance.userAddons();
    if (mounted) setState(() {});
    for (final u in _urls) {
      _check(u);
    }
  }

  Future<void> _check(String u) async {
    setState(() => _checking.add(u));
    final a = await Stremio.instance.check(u);
    if (!mounted) return;
    setState(() {
      _checking.remove(u);
      _status[u] = a;
    });
  }

  Future<void> _add() async {
    final raw = _ctrl.text.trim();
    if (raw.isEmpty) return;
    final url = Stremio.manifestUrl(raw);
    if (_urls.contains(url)) {
      setState(() => _msg = 'هذي الإضافة موجودة');
      return;
    }
    setState(() {
      _adding = true;
      _msg = null;
    });
    final a = await Stremio.instance.check(url);
    if (!mounted) return;
    if (a == null) {
      setState(() {
        _adding = false;
        _msg = 'الرابط ما يستجيب. تأكد إنه رابط الإضافة (manifest.json).';
      });
      return;
    }
    _urls = [..._urls, url];
    _status[url] = a;
    await SettingsStore.instance.setUserAddons(_urls);
    Stremio.instance.resetAddons();
    SyncService.instance.pushSoon(after: const Duration(seconds: 3));
    _ctrl.clear();
    setState(() {
      _adding = false;
      _msg = 'انضافت: ${a.name}';
    });
  }

  Future<void> _remove(String u) async {
    _urls = _urls.where((x) => x != u).toList();
    await SettingsStore.instance.setUserAddons(_urls);
    Stremio.instance.resetAddons();
    SyncService.instance.pushSoon(after: const Duration(seconds: 3));
    setState(() => _status.remove(u));
  }

  String _what(Addon a) {
    const names = {
      'stream': 'روابط تشغيل',
      'subtitles': 'ترجمات',
      'catalog': 'قوائم',
      'meta': 'معلومات',
    };
    return a.resources.map((r) => names[r] ?? r).toSet().join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('الصق رابط الإضافة (مثل رابط Comet أو Torrentio من VortX أو Stremio) واضغط «إضافة».',
          style: TextStyle(color: Colors.white60, height: 1.5)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: TvTextField(
            controller: _ctrl,
            hint: 'https://…/manifest.json',
            icon: Icons.link_rounded,
            onSubmitted: (_) => _add(),
          ),
        ),
        const SizedBox(width: 10),
        _adding
            ? const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2))
            : _Btn('إضافة', Icons.add_rounded, _add),
      ]),
      if (_msg != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(_msg!, style: const TextStyle(color: Colors.white70)),
        ),
      const SizedBox(height: 16),
      if (_urls.isEmpty)
        const Text('ما فيه إضافات مضافة. المصادر المدمجة (TorBox) شغالة لحالها.',
            style: TextStyle(color: Colors.white38)),
      for (final u in _urls)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white10),
          ),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 42,
                height: 42,
                child: _status[u]?.logo != null
                    ? NetImage(_status[u]!.logo, fit: BoxFit.cover, cacheWidth: 120)
                    : Container(
                        color: Colors.white10,
                        child: const Icon(Icons.extension_rounded, color: Colors.white54)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_status[u]?.name ?? Uri.tryParse(u)?.host ?? u,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 2),
                Row(children: [
                  if (_checking.contains(u))
                    const Text('يفحص…', style: TextStyle(color: Colors.white54, fontSize: 12.5))
                  else ...[
                    Icon(
                      _status[u] != null ? Icons.circle : Icons.circle_outlined,
                      size: 10,
                      color: _status[u] != null ? Colors.greenAccent : Colors.redAccent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _status[u] != null
                            ? 'يعمل · ${_what(_status[u]!)}'
                            : 'لا يستجيب',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                      ),
                    ),
                  ],
                ]),
              ]),
            ),
            IconButton(
              tooltip: 'إعادة الفحص',
              onPressed: () => _check(u),
              icon: const Icon(Icons.refresh_rounded, color: Colors.white54),
            ),
            IconButton(
              tooltip: 'حذف',
              onPressed: () => _remove(u),
              icon: const Icon(Icons.delete_outline_rounded, color: Colors.white54),
            ),
          ]),
        ),
    ]);
  }
}
