import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path_provider/path_provider.dart';

class ExportFileResult {
  const ExportFileResult({
    required this.file,
    this.uri,
    required this.displayPath,
    required this.filename,
    required this.mimeType,
    this.isPublicDownload = false,
  });

  final File file;
  final String? uri;
  final String displayPath;
  final String filename;
  final String mimeType;
  final bool isPublicDownload;
}

class ExportFileSaver {
  const ExportFileSaver._();

  static const _channel = MethodChannel('app.pocket.pocket/pdf_export');

  /// Sanitizes an arbitrary label (like an outing title) into a safe filename token.
  static String safeFileToken(String raw, {String fallback = 'Session'}) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return fallback;
    return cleaned.length > 36 ? cleaned.substring(0, 36) : cleaned;
  }

  /// Saves binary bytes directly into Android's public Downloads via MediaStore,
  /// with clean fallback to app downloads/documents/temp directories on other targets or tests.
  static Future<ExportFileResult> saveBytes({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
  }) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final res = await _channel.invokeMapMethod<String, dynamic>('saveFileToDownloads', {
          'bytes': bytes,
          'filename': filename,
          'mimeType': mimeType,
        });
        if (res != null) {
          final path = res['path'] as String? ?? '/storage/emulated/0/Download/$filename';
          final uri = res['uri'] as String?;
          return ExportFileResult(
            file: File(path),
            uri: uri,
            displayPath: 'Downloads/$filename',
            filename: filename,
            mimeType: mimeType,
            isPublicDownload: true,
          );
        }
      } catch (_) {
        // Fall back to local file storage if platform channel is unavailable
      }
    }

    final candidateDirs = <Directory>[];
    try {
      final downloads = await getDownloadsDirectory();
      if (downloads != null) candidateDirs.add(downloads);
    } catch (_) {}

    try {
      final docs = await getApplicationDocumentsDirectory();
      candidateDirs.add(docs);
    } catch (_) {}

    for (final dir in candidateDirs) {
      try {
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        final file = File('${dir.path}/$filename');
        await file.writeAsBytes(bytes);
        return ExportFileResult(
          file: file,
          displayPath: file.path,
          filename: filename,
          mimeType: mimeType,
          isPublicDownload: false,
        );
      } catch (_) {
        // Fall back to next directory if scoped storage prohibits writing
      }
    }

    Directory fallbackDir;
    try {
      fallbackDir = await getApplicationDocumentsDirectory();
    } catch (_) {
      fallbackDir = Directory.systemTemp;
    }
    final fallbackFile = File('${fallbackDir.path}/$filename');
    await fallbackFile.writeAsBytes(bytes);
    return ExportFileResult(
      file: fallbackFile,
      displayPath: fallbackFile.path,
      filename: filename,
      mimeType: mimeType,
      isPublicDownload: false,
    );
  }

  /// Opens the exported file in an external viewer app (PDF reader, Excel, Google Sheets, etc.).
  static Future<void> openFile(ExportFileResult result, {String? title}) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('openFile', {
          'uri': result.uri,
          'path': result.file.path,
          'mimeType': result.mimeType,
          'title': title ?? (result.mimeType == 'text/csv' ? 'Open Spreadsheet' : 'Open Statement'),
        });
      } catch (_) {}
    }
  }

  /// Shares the exported file via the Android share sheet.
  static Future<void> shareFile(ExportFileResult result, {String? title}) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('shareFile', {
          'uri': result.uri,
          'path': result.file.path,
          'mimeType': result.mimeType,
          'title': title ?? (result.mimeType == 'text/csv' ? 'Share Spreadsheet' : 'Share Statement'),
        });
      } catch (_) {}
    }
  }
}

