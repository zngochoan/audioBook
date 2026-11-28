import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

class Chapter {
  final String t, x;
  const Chapter(this.t, this.x);
  Map<String, dynamic> toJson() => {'t': t, 'x': x};
  factory Chapter.fromJson(Map<String, dynamic> j) => Chapter(j['t'] as String, j['x'] as String);
}

class Book {
  final String id, title;
  final List<Chapter> chapters;
  Book(this.id, this.title, this.chapters);
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'chapters': chapters.map((c) => c.toJson()).toList()};
  factory Book.fromJson(dynamic j) => Book(j['id'] as String, j['title'] as String,
      (j['chapters'] as List).map((c) => Chapter.fromJson(Map<String, dynamic>.from(c as Map))).toList());
}

class ChapterHit {
  final int index;
  final String? snippet;
  const ChapterHit(this.index, this.snippet);
}

class ParsedEpub {
  final String? title;
  final List<Chapter> chapters;
  ParsedEpub(this.title, this.chapters);
}

final _chapRe = RegExp(
    r'^[ \t]*(?:chương|chapter|hồi|quyển|phần)\s+(?:\d+|[IVXLC]+)\b[^\n]{0,80}$',
    multiLine: true, caseSensitive: false, unicode: true);

/// Tách văn bản thành chương theo tiêu đề; nếu không có thì chia khúc ~6000 ký tự.
List<Chapter> splitChapters(String raw) {
  final text = raw.replaceAll('\r', '').trim();
  if (text.isEmpty) return [];
  final ms = _chapRe.allMatches(text).toList();
  if (ms.length >= 2) {
    final out = <Chapter>[];
    if (ms.first.start > 300) out.add(Chapter('Mở đầu', text.substring(0, ms.first.start).trim()));
    for (var k = 0; k < ms.length; k++) {
      final end = k + 1 < ms.length ? ms[k + 1].start : text.length;
      final body = text.substring(ms[k].end, end).trim();
      if (body.length > 20) out.add(Chapter(ms[k].group(0)!.trim(), body));
    }
    return out;
  }
  final out = <Chapter>[];
  final buf = StringBuffer();
  for (final p in text.split(RegExp(r'\n+'))) {
    buf.writeln(p);
    if (buf.length > 6000) {
      out.add(Chapter('Phần ${out.length + 1}', buf.toString().trim()));
      buf.clear();
    }
  }
  if (buf.toString().trim().isNotEmpty) out.add(Chapter('Phần ${out.length + 1}', buf.toString().trim()));
  return out;
}

final _sentRe = RegExp(r'[^.!?…。]+[.!?…。]*["”’)]*\s*');

/// Tách thành câu để đọc từng câu (câu quá dài được cắt nhỏ).
List<String> splitSentences(String text, {int max = 260}) {
  final out = <String>[];
  for (final par in text.split(RegExp(r'\n+'))) {
    final p = par.trim();
    if (p.isEmpty) continue;
    for (final m in _sentRe.allMatches(p)) {
      final s = m.group(0)!.trim();
      if (s.isEmpty) continue;
      for (var k = 0; k < s.length; k += max) {
        out.add(s.substring(k, k + max > s.length ? s.length : k + max));
      }
    }
  }
  return out;
}

/// Tìm chương theo số, tên, hoặc nội dung (từ 3 ký tự).
List<ChapterHit> searchChapters(List<Chapter> cs, String q) {
  final s = q.trim().toLowerCase();
  final out = <ChapterHit>[];
  for (var k = 0; k < cs.length; k++) {
    if (s.isEmpty || cs[k].t.toLowerCase().contains(s) || '${k + 1}' == s) {
      out.add(ChapterHit(k, null));
      continue;
    }
    if (s.length >= 3) {
      final p = cs[k].x.toLowerCase().indexOf(s);
      if (p >= 0) {
        final a = p - 30 < 0 ? 0 : p - 30;
        final b = p + 60 > cs[k].x.length ? cs[k].x.length : p + 60;
        out.add(ChapterHit(k, '…${cs[k].x.substring(a, b).replaceAll('\n', ' ')}…'));
      }
    }
  }
  return out;
}

String htmlToText(String src) {
  final d = html.parse(src);
  d.querySelectorAll('script,style').forEach((e) => e.remove());
  d.querySelectorAll('p,div,br,h1,h2,h3,h4,li').forEach((e) => e.append(dom.Text('\n')));
  return (d.body?.text ?? '').replaceAll(RegExp(r'\n\s*\n+'), '\n').trim();
}

String? _attr(String tag, String name) => RegExp('\\s$name="([^"]*)"').firstMatch(tag)?.group(1);

String _norm(String p) {
  final o = <String>[];
  for (final s in p.split('/')) {
    if (s == '..') {
      if (o.isNotEmpty) o.removeLast();
    } else if (s.isNotEmpty && s != '.') {
      o.add(s);
    }
  }
  return o.join('/');
}

ParsedEpub parseEpub(List<int> bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  String? read(String name) {
    final f = zip.findFile(name);
    if (f == null || !f.isFile) return null;
    return utf8.decode(f.content as List<int>, allowMalformed: true);
  }

  final container = read('META-INF/container.xml');
  final opfPath = container == null ? null : RegExp(r'full-path="([^"]+)"').firstMatch(container)?.group(1);
  final opf = opfPath == null ? null : read(opfPath);
  if (opfPath == null || opf == null) throw const FormatException('EPUB không hợp lệ');
  final base = opfPath.contains('/') ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1) : '';
  final manifest = <String, String>{};
  for (final m in RegExp(r'<item\b[^>]*>').allMatches(opf)) {
    final tag = m.group(0)!;
    final id = _attr(tag, 'id'), href = _attr(tag, 'href');
    if (id != null && href != null) manifest[id] = href;
  }
  final chapters = <Chapter>[];
  var n = 0;
  for (final m in RegExp(r'<itemref\b[^>]*>').allMatches(opf)) {
    final href = manifest[_attr(m.group(0)!, 'idref')];
    if (href == null) continue;
    final src = read(_norm(base + Uri.decodeFull(href)));
    if (src == null) continue;
    final text = htmlToText(src);
    if (text.length < 80) continue;
    n++;
    final h = html.parse(src).querySelector('h1,h2,h3');
    final t = h?.text.trim() ?? '';
    chapters.add(Chapter(t.isEmpty ? 'Chương $n' : (t.length > 80 ? t.substring(0, 80) : t), text));
  }
  final title = RegExp(r'<dc:title[^>]*>([^<]+)</dc:title>').firstMatch(opf)?.group(1);
  return ParsedEpub(title, chapters);
}

/// Tốc độ hiển thị 0.5–2.0× -> thang của flutter_tts trên Android (0.5 ≈ bình thường).
double ttsRateFor(double speed) => (speed / 2).clamp(0.1, 1.0).toDouble();

String formatCountdown(Duration d) {
  final m = d.inMinutes, s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}
