import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:mrz_parser/mrz_parser.dart';

import '../models/passport_session.dart';

/// Error thrown when MRZ OCR or parsing cannot produce a usable passport MRZ.
class MrzOcrException implements Exception {
  /// User-readable failure message.
  final String message;
  const MrzOcrException(this.message);

  @override
  String toString() => message;
}

/// OCR service for passport TD3 MRZ extraction.
///
/// This service uses ML Kit to read text from an image and `mrz_parser` to
/// validate and normalize the two TD3 lines. It is independent from the UI and
/// can be reused by any flow that provides image bytes or an image path.
class MrzOcrService {
  /// Writes [bytes] to a temporary image file and scans it as a passport MRZ.
  ///
  /// ML Kit expects an image path for this flow, so the temporary file handling
  /// is an implementation detail of the service rather than a public file
  /// management concern.
  Future<PassportSession> scanPassportBytes(List<int> bytes) async {
    final file = File(
      '${Directory.systemTemp.path}/cie_reader_mrz_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await file.writeAsBytes(bytes, flush: true);
    try {
      return scanPassportImage(file.path);
    } finally {
      if (await file.exists()) {
        await file.delete();
      }
    }
  }

  /// Scans the image at [imagePath] and parses a passport session from TD3 MRZ.
  Future<PassportSession> scanPassportImage(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final text = await recognizer.processImage(inputImage);
      return parseRecognizedText(text);
    } finally {
      recognizer.close();
    }
  }

  /// Parses ML Kit recognized text into a passport session.
  PassportSession parseRecognizedText(RecognizedText text) {
    return parseRawText(text.text);
  }

  /// Extracts and validates TD3 MRZ lines from raw OCR text.
  PassportSession parseRawText(String rawText) {
    final lines = extractTd3Lines(rawText);
    if (lines == null) {
      throw const MrzOcrException(
        'MRZ non trovata. Inquadra le due righe in basso al passaporto e riprova.',
      );
    }

    try {
      final result = MRZParser.parse(lines);
      return PassportSession.fromMrzResult(result, mrzLines: lines);
    } on MRZException catch (error) {
      throw MrzOcrException('MRZ non valida: $error');
    } catch (error) {
      throw MrzOcrException('Parsing MRZ fallito: $error');
    }
  }

  /// Returns the two TD3 MRZ lines found in [rawText], if any.
  List<String>? extractTd3Lines(String rawText) {
    final normalizedLines = rawText
        .split(RegExp(r'\r?\n'))
        .map(_normalizeMrzLine)
        .where((line) => line.isNotEmpty)
        .toList();

    for (var i = 0; i < normalizedLines.length - 1; i++) {
      final first = _fitTd3Line(normalizedLines[i], startsWithPassport: true);
      final second = _fitTd3Line(normalizedLines[i + 1]);
      if (first != null && second != null) {
        return [first, second];
      }
    }

    final compact = normalizedLines.join();
    final start = compact.indexOf('P<');
    if (start >= 0 && compact.length >= start + 88) {
      final candidate = compact.substring(start, start + 88);
      return [candidate.substring(0, 44), candidate.substring(44, 88)];
    }

    return null;
  }

  String _normalizeMrzLine(String value) {
    return value
        .toUpperCase()
        .replaceAll(RegExp(r'[«‹＜]'), '<')
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll(RegExp(r'[^A-Z0-9<]'), '');
  }

  String? _fitTd3Line(String value, {bool startsWithPassport = false}) {
    if (value.length < 40 || value.length > 48) {
      return null;
    }

    if (startsWithPassport && !value.startsWith('P<')) {
      final start = value.indexOf('P<');
      if (start < 0) return null;
      value = value.substring(start);
    }

    if (value.length < 44) return null;
    final line = value.length == 44 ? value : value.substring(0, 44);
    return RegExp(r'^[A-Z0-9<]{44}$').hasMatch(line) ? line : null;
  }
}
