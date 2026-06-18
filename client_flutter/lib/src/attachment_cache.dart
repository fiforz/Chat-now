import 'dart:io';

import 'api_client.dart';

class AttachmentCache {
  static Directory get _root {
    final exe = File(Platform.resolvedExecutable);
    final installDir = exe.parent;
    return Directory(
      '${installDir.path}${Platform.pathSeparator}Chat-now-cache${Platform.pathSeparator}attachments',
    );
  }

  static String _safeName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[^a-zA-Z0-9._ -]+'), '_').trim();
    return cleaned.isEmpty ? 'file' : cleaned;
  }

  static Future<File?> fileFor(Map<String, dynamic>? attachment) async {
    if (attachment == null) {
      return null;
    }
    final id = attachment['id'];
    if (id == null) {
      return null;
    }
    final name = _safeName('${attachment['original_name'] ?? 'file'}');
    final file = File('${_root.path}${Platform.pathSeparator}${id}_$name');
    return file;
  }

  static Future<String?> existingPath(Map<String, dynamic>? attachment) async {
    final file = await fileFor(attachment);
    if (file == null || !await file.exists()) {
      return null;
    }
    return file.path;
  }

  static Future<String?> copyFromLocal(
    Map<String, dynamic>? attachment,
    String sourcePath,
  ) async {
    final file = await fileFor(attachment);
    if (file == null) {
      return null;
    }
    await file.parent.create(recursive: true);
    await File(sourcePath).copy(file.path);
    return file.path;
  }

  static Future<String?> download(
    ApiClient api,
    Map<String, dynamic>? attachment, {
    DownloadProgress? onProgress,
  }) async {
    final file = await fileFor(attachment);
    if (file == null || attachment == null) {
      return null;
    }
    if (await file.exists()) {
      onProgress?.call(await file.length(), await file.length());
      return file.path;
    }
    final downloadUrl = attachment['download_url'] as String?;
    if (downloadUrl == null || downloadUrl.isEmpty) {
      return null;
    }
    final bytes = await api.downloadFile(downloadUrl, onProgress: onProgress);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes);
    return file.path;
  }
}
