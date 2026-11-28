import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_audio/logic.dart';

List<int> buildEpub() {
  final a = Archive();
  void add(String n, String s) {
    final b = utf8.encode(s);
    a.addFile(ArchiveFile(n, b.length, b));
  }
  add('META-INF/container.xml', '<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>');
  add('OEBPS/content.opf',
      '<package><metadata><dc:title>Sách Thử</dc:title></metadata><manifest>'
      '<item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/>'
      '<item id="c2" href="ch2.xhtml" media-type="application/xhtml+xml"/></manifest>'
      '<spine><itemref idref="c1"/><itemref idref="c2"/></spine></package>');
  add('OEBPS/ch1.xhtml', '<html><body><h1>Mở đầu</h1><p>${'Nội dung một. ' * 20}</p></body></html>');
  add('OEBPS/ch2.xhtml', '<html><body><h2>Chương hai</h2><p>${'Nội dung hai. ' * 20}</p></body></html>');
  return ZipEncoder().encode(a)!;
}

void main() {
  final txt = [for (var i = 1; i <= 5; i++) 'Chương $i: Tiêu đề $i\nĐây là câu một. Câu hai! Câu ba?\nTừ khoá rồng$i${i == 3 ? ' vàng' : ''}.\n'].join('\n');

  group('splitChapters', () {
    test('tách 5 chương đúng tiêu đề', () {
      final c = splitChapters(txt);
      expect(c.length, 5);
      expect(c[0].t, startsWith('Chương 1'));
      expect(c[4].t, startsWith('Chương 5'));
    });
    test('không có tiêu đề -> chia khúc', () {
      final c = splitChapters('Đoạn văn dài. ' * 1200);
      expect(c.isNotEmpty, true);
      expect(c.first.t, 'Phần 1');
    });
    test('rỗng', () => expect(splitChapters('   '), isEmpty));
  });

  group('splitSentences', () {
    test('tách theo dấu câu', () => expect(splitSentences('Một. Hai! Ba?').length, 3));
    test('cắt câu quá dài', () {
      final s = splitSentences('a' * 600, max: 260);
      expect(s.length, 3);
      expect(s.every((e) => e.length <= 260), true);
    });
    test('bỏ dòng trống', () => expect(splitSentences('Một.\n\n\nHai.').length, 2));
  });

  group('searchChapters', () {
    final cs = splitChapters(txt);
    test('theo số', () => expect(searchChapters(cs, '3').first.index, 2));
    test('theo tên', () => expect(searchChapters(cs, 'tiêu đề 4').single.index, 3));
    test('theo nội dung', () {
      final h = searchChapters(cs, 'vàng');
      expect(h.single.index, 2);
      expect(h.single.snippet, isNotNull);
    });
    test('không thấy', () => expect(searchChapters(cs, 'zzzzz'), isEmpty));
    test('rỗng -> tất cả', () => expect(searchChapters(cs, '').length, 5));
  });

  group('EPUB', () {
    test('đọc tiêu đề sách và chương', () {
      final e = parseEpub(buildEpub());
      expect(e.title, 'Sách Thử');
      expect(e.chapters.length, 2);
      expect(e.chapters[0].t, 'Mở đầu');
      expect(e.chapters[1].t, 'Chương hai');
      expect(e.chapters[1].x, contains('Nội dung hai'));
    });
    test('file hỏng báo lỗi', () => expect(() => parseEpub(ZipEncoder().encode(Archive())!), throwsFormatException));
  });

  group('HTML', () {
    test('bỏ script, giữ chữ', () {
      final t = htmlToText('<body><script>x=1</script><p>Xin chào</p><p>Thế giới</p></body>');
      expect(t, contains('Xin chào'));
      expect(t, isNot(contains('x=1')));
    });
  });

  group('Tốc độ & hẹn giờ', () {
    test('ttsRateFor', () {
      expect(ttsRateFor(1.0), 0.5);
      expect(ttsRateFor(2.0), 1.0);
      expect(ttsRateFor(0.1), 0.1);
    });
    test('formatCountdown', () {
      expect(formatCountdown(const Duration(minutes: 5, seconds: 7)), '5:07');
      expect(formatCountdown(const Duration(seconds: 59)), '0:59');
    });
  });

  test('Book JSON khứ hồi', () {
    final b = Book('1', 'T', [const Chapter('a', 'b')]);
    final r = Book.fromJson(jsonDecode(jsonEncode(b.toJson())));
    expect(r.title, 'T');
    expect(r.chapters.single.x, 'b');
  });
}
