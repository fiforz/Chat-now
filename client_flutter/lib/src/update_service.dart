import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class AppVersion {
  const AppVersion({
    required this.versionName,
    required this.buildNumber,
    required this.downloadUrl,
    required this.releaseNotes,
  });

  final String versionName;
  final int buildNumber;
  final String downloadUrl;
  final String releaseNotes;

  factory AppVersion.fromJson(Map<String, dynamic> json) {
    return AppVersion(
      versionName: json['versionName'] as String? ?? '',
      buildNumber: json['buildNumber'] as int? ?? 0,
      downloadUrl: json['downloadUrl'] as String? ?? '',
      releaseNotes: json['releaseNotes'] as String? ?? '',
    );
  }
}

class UpdateService {
  static const currentVersionName = '0.2.3';
  static const currentBuildNumber = 28;
  static const latestVersionUrl =
      'https://fiforz.duckdns.org/downloads/latest.json';

  static Future<AppVersion?> fetchLatest() async {
    for (var attempt = 0; attempt < 4; attempt++) {
      try {
        final response = await http
            .get(Uri.parse(latestVersionUrl))
            .timeout(const Duration(seconds: 12));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          return null;
        }
        final data = jsonDecode(response.body);
        if (data is! Map<String, dynamic>) {
          return null;
        }
        return AppVersion.fromJson(data);
      } catch (error) {
        if (attempt == 3) {
          break;
        }
        await Future<void>.delayed(Duration(seconds: attempt + 1));
      }
    }
    return null;
  }

  static bool hasUpdate(AppVersion latest) {
    return latest.buildNumber > currentBuildNumber;
  }

  static bool mustUpdate(AppVersion latest) {
    return latest.buildNumber - currentBuildNumber > 5;
  }

  static Future<void> openDownload(String url) async {
    if (url.isEmpty) {
      return;
    }
    if (Platform.isWindows) {
      await Process.start('cmd', ['/c', 'start', '', url], runInShell: false);
      return;
    }
    await Process.start('xdg-open', [url], runInShell: false);
  }
}
