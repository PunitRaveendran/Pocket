import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'bank_statement_pdf_parser.dart';

class PickedPdfFile {
  const PickedPdfFile({
    required this.filename,
    required this.bytes,
  });

  final String filename;
  final Uint8List bytes;
}

/// 100% on-device service to pick a bank statement PDF and decrypt/parse it locally.
class PdfStatementService {
  const PdfStatementService();

  static const _channel = MethodChannel('app.pocket.pocket/pdf_import');

  bool get isPickerSupported => !kIsWeb && Platform.isAndroid;

  /// Opens the system document picker filtered to PDFs and returns filename + bytes,
  /// or null if the user cancelled.
  Future<PickedPdfFile?> pickPdfFile() async {
    if (!isPickerSupported) {
      throw UnsupportedError('PDF file picking is currently supported on Android devices.');
    }

    final res = await _channel.invokeMapMethod<String, dynamic>('pickPdfFile');
    if (res == null) return null;

    final rawBytes = res['bytes'];
    final Uint8List bytes;
    if (rawBytes is Uint8List) {
      bytes = rawBytes;
    } else if (rawBytes is List<int>) {
      bytes = Uint8List.fromList(rawBytes);
    } else {
      throw Exception('Failed to read PDF file contents.');
    }

    final filename = (res['filename'] as String?)?.trim();
    return PickedPdfFile(
      filename: (filename != null && filename.isNotEmpty) ? filename : 'statement.pdf',
      bytes: bytes,
    );
  }

  /// Decrypts (if [password] is provided) and parses a bank statement PDF in-memory.
  PdfStatementParseResult parsePdfBytes(
    Uint8List bytes, {
    String? password,
  }) {
    return BankStatementPdfParser.loadAndParse(bytes, password: password);
  }
}
