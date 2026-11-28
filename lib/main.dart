import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'logic.dart';

late SharedPreferences prefs;
final settings = Settings();
final tts = FlutterTts();

class Settings extends ChangeNotifier {
  double rate = 1.0, font = 19;
  int theme = 0; // 0 hệ thống, 1 sáng, 2 tối, 3 sepia
  bool autoNext = true;
  String? voiceName, voiceLocale;
  void load() {
    rate = prefs.getDouble('rate') ?? 1.0;
    font = prefs.getDouble('font') ?? 19;
    theme = prefs.getInt('theme') ?? 0;
    autoNext = prefs.getBool('auto') ?? true;
    voiceName = prefs.getString('vn');
    voiceLocale = prefs.getString('vl');
  }

  void update({double? rate, double? font, int? theme, bool? autoNext, String? voiceName, String? voiceLocale}) {
    if (rate != null) { this.rate = rate; prefs.setDouble('rate', rate); }
    if (font != null) { this.font = font; prefs.setDouble('font', font); }
    if (theme != null) { this.theme = theme; prefs.setInt('theme', theme); }
    if (autoNext != null) { this.autoNext = autoNext; prefs.setBool('auto', autoNext); }
    if (voiceName != null) {
      this.voiceName = voiceName; this.voiceLocale = voiceLocale;
      prefs.setString('vn', voiceName); prefs.setString('vl', voiceLocale ?? 'vi-VN');
    }
    notifyListeners();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  settings.load();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: settings,
        builder: (_, __) {
          final t = settings.theme;
          return MaterialApp(
            title: 'Truyện Audio',
            debugShowCheckedModeBanner: false,
            themeMode: t == 2 ? ThemeMode.dark : (t == 0 ? ThemeMode.system : ThemeMode.light),
            theme: ThemeData(
                colorSchemeSeed: t == 3 ? Colors.brown : Colors.teal,
                useMaterial3: true,
                scaffoldBackgroundColor: t == 3 ? const Color(0xFFF1E6CF) : null),
            darkTheme: ThemeData(colorSchemeSeed: Colors.teal, brightness: Brightness.dark, useMaterial3: true),
            home: const LibraryPage(),
          );
        },
      );
}

// ---------------- Thư viện ----------------
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  List<Book> books = [];
  String q = '';
  bool busy = false;

  @override
  void initState() { super.initState(); _load(); }

  Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/books');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<void> _load() async {
    final out = <Book>[];
    for (final f in (await _dir()).listSync().whereType<File>()) {
      if (!f.path.endsWith('.json')) continue;
      try { out.add(Book.fromJson(jsonDecode(await f.readAsString()))); } catch (_) {}
    }
    out.sort((a, b) => b.id.compareTo(a.id));
    if (mounted) setState(() => books = out);
  }

  void _msg(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _import() async {
    final r = await FilePicker.platform.pickFiles(
        allowMultiple: true, type: FileType.custom,
        allowedExtensions: ['txt', 'md', 'epub', 'pdf', 'html', 'htm'], withData: true);
    if (r == null) return;
    setState(() => busy = true);
    for (final f in r.files) {
      try {
        final bytes = f.bytes!;
        final ext = (f.extension ?? '').toLowerCase();
        var title = f.name.replaceAll(RegExp(r'\.[^.]+$'), '');
        List<Chapter> ch;
        if (ext == 'epub') {
          final e = parseEpub(bytes);
          ch = e.chapters;
          if (e.title != null && e.title!.trim().isNotEmpty) title = e.title!.trim();
        } else if (ext == 'pdf') {
          final doc = PdfDocument(inputBytes: bytes);
          final text = PdfTextExtractor(doc).extractText();
          doc.dispose();
          ch = splitChapters(text);
        } else if (ext == 'html' || ext == 'htm') {
          ch = splitChapters(htmlToText(utf8.decode(bytes, allowMalformed: true)));
        } else {
          ch = splitChapters(utf8.decode(bytes, allowMalformed: true));
        }
        if (ch.isEmpty) throw 'Không có nội dung (PDF dạng ảnh scan chưa hỗ trợ)';
        final b = Book(DateTime.now().microsecondsSinceEpoch.toString(), title, ch);
        await File('${(await _dir()).path}/${b.id}.json').writeAsString(jsonEncode(b.toJson()));
      } catch (e) {
        _msg('Lỗi ${f.name}: $e');
      }
    }
    if (mounted) setState(() => busy = false);
    _load();
  }

  int _pos(Book b) => int.tryParse((prefs.getString('pos_${b.id}') ?? '0').split(',')[0]) ?? 0;

  @override
  Widget build(BuildContext context) {
    final list = books.where((b) => b.title.toLowerCase().contains(q.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Thư viện'), actions: [
        IconButton(
            icon: const Icon(Icons.palette_outlined),
            onPressed: () => settings.update(theme: (settings.theme + 1) % 4)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: busy ? null : _import, icon: const Icon(Icons.add), label: const Text('Thêm truyện')),
      body: Column(children: [
        if (busy) const LinearProgressIndicator(),
        Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
                onChanged: (v) => setState(() => q = v),
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search), hintText: 'Tìm theo tên truyện…', border: OutlineInputBorder()))),
        Expanded(
            child: list.isEmpty
                ? Center(child: Text(books.isEmpty ? 'Chưa có truyện.\nBấm “Thêm truyện” để nhập PDF, EPUB, TXT.' : 'Không tìm thấy.', textAlign: TextAlign.center))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, k) {
                      final b = list[k];
                      final c = _pos(b);
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.menu_book)),
                        title: Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${b.chapters.length} chương · đang ở chương ${c + 1}'),
                          LinearProgressIndicator(value: c / (b.chapters.length > 1 ? b.chapters.length - 1 : 1)),
                        ]),
                        trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (d) => AlertDialog(title: Text('Xoá “${b.title}”?'), actions: [
                                        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Huỷ')),
                                        TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Xoá')),
                                      ]));
                              if (ok == true) {
                                await File('${(await _dir()).path}/${b.id}.json').delete();
                                _load();
                              }
                            }),
                        onTap: () async {
                          await Navigator.push(context, MaterialPageRoute(builder: (_) => ReaderPage(b)));
                          _load();
                        },
                      );
                    })),
      ]),
    );
  }
}

// ---------------- Trình đọc ----------------
class ReaderPage extends StatefulWidget {
  final Book book;
  const ReaderPage(this.book, {super.key});
  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  Book get book => widget.book;
  int c = 0, i = 0;
  List<String> sents = [];
  List<GlobalKey> keys = [];
  bool playing = false, sleepAtEnd = false;
  List<Map<String, dynamic>> voices = [];
  final _sc = ScrollController();
  Timer? _tick;
  DateTime? _endAt;
  String timerLabel = 'Hẹn giờ';

  @override
  void initState() {
    super.initState();
    final p = (prefs.getString('pos_${book.id}') ?? '0,0').split(',');
    _initTts();
    _open(int.tryParse(p[0]) ?? 0, start: int.tryParse(p.length > 1 ? p[1] : '0') ?? 0);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_endAt == null) return;
      final left = _endAt!.difference(DateTime.now());
      if (left <= Duration.zero) { _sleepNow(); } else if (mounted) { setState(() => timerLabel = formatCountdown(left)); }
    });
  }

  @override
  void dispose() { _tick?.cancel(); tts.stop(); _sc.dispose(); super.dispose(); }

  Future<void> _initTts() async {
    await tts.setLanguage('vi-VN');
    tts.setCompletionHandler(() { if (playing && mounted) _speak(i + 1); });
    tts.setErrorHandler((_) { if (mounted) setState(() => playing = false); });
    try {
      final v = await tts.getVoices;
      voices = (v as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      int vi(Map m) => (m['locale'] ?? '').toString().startsWith('vi') ? 1 : 0;
      voices.sort((a, b) => vi(b) - vi(a));
    } catch (_) {}
    if (settings.voiceName != null) {
      await tts.setVoice({'name': settings.voiceName!, 'locale': settings.voiceLocale ?? 'vi-VN'});
    }
    if (mounted) setState(() {});
  }

  void _save() => prefs.setString('pos_${book.id}', '$c,$i');

  Future<void> _open(int n, {int start = 0, bool autoplay = false}) async {
    c = n.clamp(0, book.chapters.length - 1);
    sents = splitSentences(book.chapters[c].x);
    keys = List.generate(sents.length, (_) => GlobalKey());
    i = start.clamp(0, sents.isEmpty ? 0 : sents.length - 1);
    playing = autoplay;
    if (mounted) setState(() {});
    _save();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (start == 0 && _sc.hasClients) { _sc.jumpTo(0); } else { _scroll(); }
    });
    if (autoplay) await _speak(i);
  }

  void _scroll() {
    if (i >= keys.length) return;
    final ctx = keys[i].currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.35, duration: const Duration(milliseconds: 300));
  }

  Future<void> _speak(int n) async {
    if (n >= sents.length) {
      if (sleepAtEnd) { _sleepNow(); return; }
      if (settings.autoNext && c < book.chapters.length - 1) { await _open(c + 1, autoplay: true); return; }
      if (mounted) setState(() => playing = false);
      return;
    }
    setState(() { i = n; playing = true; });
    _save();
    _scroll();
    await tts.setSpeechRate(ttsRateFor(settings.rate));
    await tts.speak(sents[n]);
  }

  Future<void> _pause() async { setState(() => playing = false); await tts.stop(); }

  Future<void> _go(int n) async {
    if (n < 0 || n >= book.chapters.length) return;
    final was = playing;
    await tts.stop();
    await _open(n, autoplay: was);
  }

  Future<void> _skip(int d) async {
    final n = (i + d).clamp(0, sents.isEmpty ? 0 : sents.length - 1);
    if (playing) { await tts.stop(); await _speak(n); } else { setState(() => i = n); _save(); _scroll(); }
  }

  Future<void> _sleepNow() async {
    _endAt = null; sleepAtEnd = false;
    await tts.stop();
    if (mounted) setState(() { playing = false; timerLabel = 'Hẹn giờ'; });
    SystemNavigator.pop(); // đóng ứng dụng
  }

  void _setTimer(int? minutes, {bool atEnd = false}) {
    setState(() {
      sleepAtEnd = atEnd;
      _endAt = minutes == null ? null : DateTime.now().add(Duration(minutes: minutes));
      timerLabel = atEnd ? 'Hết chương' : (minutes == null ? 'Hẹn giờ' : '$minutes:00');
    });
  }

  void _timerSheet() => showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
          child: Wrap(children: [
        const ListTile(title: Text('Hẹn giờ tắt ứng dụng', style: TextStyle(fontWeight: FontWeight.bold))),
        ListTile(title: const Text('Tắt hẹn giờ'), onTap: () { Navigator.pop(ctx); _setTimer(null); }),
        for (final m in [15, 30, 45, 60, 90])
          ListTile(title: Text('$m phút'), onTap: () { Navigator.pop(ctx); _setTimer(m); }),
        ListTile(title: const Text('Hết chương này'), onTap: () { Navigator.pop(ctx); _setTimer(null, atEnd: true); }),
      ])));

  void _settingsSheet() => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
            final names = voices.map((v) => v['name'].toString()).toList();
            return SafeArea(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Giọng đọc', style: TextStyle(fontWeight: FontWeight.bold)),
                      DropdownButton<String>(
                          isExpanded: true,
                          value: names.contains(settings.voiceName) ? settings.voiceName : null,
                          hint: Text(names.isEmpty ? 'Không tìm thấy giọng' : 'Mặc định của máy'),
                          items: [for (final v in voices) DropdownMenuItem(value: v['name'].toString(), child: Text('${v['name']} (${v['locale']})', overflow: TextOverflow.ellipsis))],
                          onChanged: (n) async {
                            final v = voices.firstWhere((e) => e['name'].toString() == n);
                            settings.update(voiceName: n, voiceLocale: v['locale'].toString());
                            await tts.setVoice({'name': n!, 'locale': v['locale'].toString()});
                            set(() {});
                          }),
                      const Text('Thêm giọng miễn phí: Cài đặt Android → Quản lý chung → Chuyển văn bản thành giọng nói → Google → tải giọng.',
                          style: TextStyle(fontSize: 12)),
                      const SizedBox(height: 12),
                      Text('Tốc độ: ${settings.rate.toStringAsFixed(1)}×', style: const TextStyle(fontWeight: FontWeight.bold)),
                      Slider(
                          value: settings.rate, min: 0.5, max: 2.0, divisions: 15,
                          onChanged: (v) { settings.update(rate: double.parse(v.toStringAsFixed(1))); set(() {}); },
                          onChangeEnd: (_) { if (playing) { tts.stop().then((_) => _speak(i)); } }),
                      Text('Cỡ chữ: ${settings.font.round()}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      Slider(value: settings.font, min: 14, max: 30, divisions: 16,
                          onChanged: (v) { settings.update(font: v); set(() {}); setState(() {}); }),
                      SwitchListTile(
                          contentPadding: EdgeInsets.zero, title: const Text('Tự động qua chương'),
                          value: settings.autoNext, onChanged: (v) { settings.update(autoNext: v); set(() {}); }),
                      SegmentedButton<int>(
                          segments: const [
                            ButtonSegment(value: 0, label: Text('Auto')),
                            ButtonSegment(value: 1, label: Text('Sáng')),
                            ButtonSegment(value: 3, label: Text('Sepia')),
                            ButtonSegment(value: 2, label: Text('Tối')),
                          ],
                          selected: {settings.theme},
                          onSelectionChanged: (s) { settings.update(theme: s.first); set(() {}); }),
                    ])));
          }));

  void _chaptersSheet() {
    final qc = TextEditingController();
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
              final hits = searchChapters(book.chapters, qc.text);
              return Padding(
                  padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
                  child: SizedBox(
                      height: MediaQuery.of(ctx).size.height * .75,
                      child: Column(children: [
                        Padding(
                            padding: const EdgeInsets.all(12),
                            child: TextField(
                                controller: qc,
                                onChanged: (_) => set(() {}),
                                decoration: const InputDecoration(
                                    prefixIcon: Icon(Icons.search),
                                    hintText: 'Tìm theo số chương, tên hoặc nội dung…',
                                    border: OutlineInputBorder()))),
                        Expanded(
                            child: hits.isEmpty
                                ? const Center(child: Text('Không có kết quả'))
                                : ListView.builder(
                                    itemCount: hits.length,
                                    itemBuilder: (_, n) {
                                      final h = hits[n];
                                      return ListTile(
                                          selected: h.index == c,
                                          title: Text('${h.index + 1}. ${book.chapters[h.index].t}', maxLines: 1, overflow: TextOverflow.ellipsis),
                                          subtitle: h.snippet == null ? null : Text(h.snippet!, maxLines: 2, overflow: TextOverflow.ellipsis),
                                          onTap: () { Navigator.pop(ctx); _go(h.index); });
                                    })),
                      ])));
            }));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
          title: Text(book.chapters[c].t, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(icon: const Icon(Icons.list), tooltip: 'Mục lục', onPressed: _chaptersSheet),
            IconButton(icon: const Icon(Icons.tune), tooltip: 'Cài đặt', onPressed: _settingsSheet),
          ]),
      body: SingleChildScrollView(
          controller: _sc,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 30),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(book.chapters[c].t, style: Theme.of(context).textTheme.titleLarge)),
            for (var k = 0; k < sents.length; k++)
              GestureDetector(
                  key: keys[k],
                  onTap: () async { if (playing) await tts.stop(); await _speak(k); },
                  child: Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      decoration: BoxDecoration(color: k == i ? cs.primaryContainer : null, borderRadius: BorderRadius.circular(6)),
                      child: Text(sents[k], style: TextStyle(fontSize: settings.font, height: 1.7)))),
          ])),
      bottomNavigationBar: SafeArea(
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  ActionChip(label: Text('${settings.rate.toStringAsFixed(1)}×'), onPressed: _settingsSheet),
                  Text('Chương ${c + 1}/${book.chapters.length}'),
                  ActionChip(avatar: const Icon(Icons.timer_outlined, size: 18), label: Text(timerLabel), onPressed: _timerSheet),
                ]),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton(icon: const Icon(Icons.skip_previous), tooltip: 'Chương trước', onPressed: () => _go(c - 1)),
                  IconButton(icon: const Icon(Icons.replay_10), onPressed: () => _skip(-3)),
                  IconButton.filled(
                      iconSize: 36,
                      icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                      onPressed: () => playing ? _pause() : _speak(i)),
                  IconButton(icon: const Icon(Icons.forward_10), onPressed: () => _skip(3)),
                  IconButton(icon: const Icon(Icons.skip_next), tooltip: 'Chương sau', onPressed: () => _go(c + 1)),
                ]),
              ]))),
    );
  }
}
