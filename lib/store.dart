import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'templates.dart';

/// تخزين ملفات كل مشروع على الجهاز (يعمل بدون أي ربط).
class LocalStore {
  static Future<Directory> _dir(String id) async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/projects/$id');
    await d.create(recursive: true);
    return d;
  }

  static Future<void> write(String id, Map<String, String> files) async {
    final d = await _dir(id);
    for (final e in files.entries) {
      await File('${d.path}/${e.key.split('/').last}').writeAsString(e.value, flush: true);
    }
  }

  static Future<Map<String, String>> read(String id) async {
    final d = await _dir(id);
    final out = <String, String>{};
    for (final n in const ['index.html', 'app.js', 'style.css']) {
      final f = File('${d.path}/$n');
      if (await f.exists()) out['$kWww/$n'] = await f.readAsString();
    }
    return out;
  }

  static Future<List<int>?> icon(String id) async {
    final f = File('${(await _dir(id)).path}/icon.png');
    return await f.exists() ? f.readAsBytes() : null;
  }

  static Future<void> saveIcon(String id, List<int> png) async {
    await File('${(await _dir(id)).path}/icon.png').writeAsBytes(png, flush: true);
  }

  static Future<String> singleHtml(String id, Map<String, String> f) async {
    var html = f['index.html'] ?? '';
    html = html.replaceAllMapped(RegExp(r'''<link[^>]*href=["']style\.css["'][^>]*>'''), (_) => '<style>\n${f['style.css'] ?? ''}\n</style>');
    final scripts = <String>[];
    html = html.replaceAllMapped(RegExp(r'''<script([^>]*?)\ssrc=["']([\w.]+\.js)["']([^>]*)>\s*</script>'''), (m) {
      final code = (f[m[2]] ?? '').replaceAll('</script', r'<\/script');
      scripts.add('<script${m[1]}${m[3]}>\n$code\n</script>');
      return '';
    });
    // السكربتات المدمجة تُنقل إلى نهاية الصفحة حتى تكون العناصر موجودة.
    final end = html.lastIndexOf('</body>');
    final all = scripts.join('\n');
    html = end < 0 ? '$html$all' : '${html.substring(0, end)}$all\n${html.substring(end)}';
    final dir = await getApplicationDocumentsDirectory();
    final out = File('${dir.path}/web-$id.html');
    await out.writeAsString(html, encoding: utf8, flush: true);
    return out.path;
  }

  static void delete(String id) {
    getApplicationDocumentsDirectory().then((d) async {
      for (final FileSystemEntity f in [Directory('${d.path}/projects/$id'), File('${d.path}/web-$id.html')]) {
        try {
          await f.delete(recursive: true);
        } catch (_) {}
      }
    }).catchError((_) {});
  }
}
