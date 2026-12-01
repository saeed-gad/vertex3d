import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class UpdateInfo {
  final int build;
  final String tag;
  final String url; // صفحة الإصدار
  final String apkUrl; // رابط تحميل الملف مباشرة
  UpdateInfo(this.build, this.tag, this.url, [this.apkUrl = '']);
}

/// يتحقق من آخر Release على GitHub (الوسم بيكون build-N ورقم البناء N).
/// لو الريبو Private لازم UPDATE_TOKEN (توكن قراءة فقط) يتمرر وقت البناء.
class UpdateService {
  static const repo = 'saeed-gad/vertex3d';
  static const _token = String.fromEnvironment('UPDATE_TOKEN');

  static Future<int> currentBuild() async {
    final p = await PackageInfo.fromPlatform();
    return int.tryParse(p.buildNumber) ?? 0;
  }

  static Future<UpdateInfo?> latest() async {
    final r = await http.get(
      Uri.parse('https://api.github.com/repos/$repo/releases/latest'),
      headers: {
        'Accept': 'application/vnd.github+json',
        if (_token.isNotEmpty) 'Authorization': 'Bearer $_token',
      },
    ).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final tag = (j['tag_name'] ?? '') as String;
    final build = int.tryParse(tag.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    final url = (j['html_url'] ?? '') as String;
    String apk = '';
    if (_token.isEmpty) {
      for (final a in (j['assets'] ?? []) as List) {
        final name = (a['name'] ?? '') as String;
        if (name.endsWith('.apk')) {
          apk = a['browser_download_url'] as String;
          break;
        }
      }
    }
    return UpdateInfo(build, tag, url, apk);
  }

  /// يرجّع التحديث لو فيه إصدار أحدث، وإلا null. يرمي استثناء لو فشل الاتصال.
  static Future<UpdateInfo?> check() async {
    final cur = await currentBuild();
    final l = await latest();
    return (l != null && l.build > cur) ? l : null;
  }

  /// يحمّل ملف الـ APK ويرجّع مساره. [onProgress] من 0 إلى 1.
  static Future<String> downloadApk(
      String url, void Function(double) onProgress) async {
    final client = http.Client();
    try {
      final res = await client
          .send(http.Request('GET', Uri.parse(url)))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/invoicer-update.apk');
      final sink = file.openWrite();
      final total = res.contentLength ?? 0;
      var got = 0;
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress(got / total);
      }
      await sink.close();
      return file.path;
    } finally {
      client.close();
    }
  }

  /// يفتح مثبّت أندرويد للملف (هيطلب تأكيد "تحديث" مرة واحدة).
  static Future<void> install(String path) async {
    await OpenFilex.open(path, type: 'application/vnd.android.package-archive');
  }

  static Future<void> open(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }
}
