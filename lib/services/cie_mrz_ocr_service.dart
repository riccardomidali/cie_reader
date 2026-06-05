import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:mrz_parser/mrz_parser.dart';

import '../models/cie_session.dart';

void _debugLog(String message) {
  if (kDebugMode) {
    debugPrint(message);
  }
}

/// Error thrown when CIE TD1 MRZ OCR cannot produce usable lines.
class CieMrzOcrException implements Exception {
  /// User-readable failure message.
  final String message;

  const CieMrzOcrException(this.message);

  @override
  String toString() => message;
}

/// OCR service for CIE TD1 MRZ extraction.
///
/// The CIE MRZ is made of three TD1 lines of 30 characters. The extracted lines
/// are used as BAC MRZ password material for NFC chip access.
class CieMrzOcrService {
  static final _td1LinePattern = RegExp(r'^[A-Z0-9<]{30}$');
  static final _td1StartPattern = RegExp(r'^[IC]<');

  /// Writes [bytes] to a temporary image file and scans it as a CIE TD1 MRZ.
  Future<CieSession> scanCieBytes(List<int> bytes) async {
    final file = File(
      '${Directory.systemTemp.path}/cie_reader_cie_mrz_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await file.writeAsBytes(bytes, flush: true);
    try {
      return scanCieImage(file.path);
    } finally {
      if (await file.exists()) {
        await file.delete();
      }
    }
  }

  /// Scans the image at [imagePath] and parses a CIE session from TD1 MRZ.
  Future<CieSession> scanCieImage(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final text = await recognizer.processImage(inputImage);
      return parseRecognizedText(text);
    } finally {
      recognizer.close();
    }
  }

  /// Parses ML Kit recognized text into a CIE session.
  CieSession parseRecognizedText(RecognizedText text) {
    return parseRawText(text.text);
  }

  /// Extracts and validates TD1 MRZ lines from raw OCR text.
  CieSession parseRawText(String rawText) {
    _debugLog('CIE MRZ OCR raw: ${rawText.replaceAll('\n', '|')}');

    final lines = extractTd1Lines(rawText);
    if (lines == null) {
      throw const CieMrzOcrException(
        'MRZ non trovata. Inquadra le tre righe sul retro della CIE e riprova.',
      );
    }

    final result = MRZParser.tryParse(lines);
    if (result == null) {
      throw const CieMrzOcrException(
        'MRZ CIE non valida. Allinea meglio le tre righe e riprova.',
      );
    }

    _debugLog(
      'CIE MRZ parser result: '
      'document=${result.documentNumber} '
      'birth=${result.birthDate.toIso8601String()} '
      'expiry=${result.expiryDate.toIso8601String()}',
    );
    _debugLog('CIE MRZ selected:\n${lines.join('\n')}');
    return CieSession.fromMrz(mrzLines: lines);
  }

  /// Returns the three TD1 MRZ lines found in [rawText], if any.
  List<String>? extractTd1Lines(String rawText) {
    final normalizedLines = rawText
        .split(RegExp(r'\r?\n'))
        .map(_normalizeMrzLine)
        .where((line) => line.isNotEmpty)
        .toList();
    _debugLog('CIE MRZ normalized lines: ${normalizedLines.join('|')}');

    _Td1Candidate? best;

    for (var i = 0; i < normalizedLines.length - 2; i++) {
      for (final first in _td1LineCandidates(
        normalizedLines[i],
        firstLine: true,
      )) {
        for (final second in _td1LineCandidates(normalizedLines[i + 1])) {
          for (final third in _td1LineCandidates(normalizedLines[i + 2])) {
            best = _pickBest(best, [first, second, third]);
          }
        }
      }
    }

    final compact = normalizedLines.join();
    for (final start in _td1Starts(compact)) {
      if (compact.length >= start + 90) {
        final candidate = compact.substring(start, start + 90);
        best = _pickBest(best, [
          candidate.substring(0, 30),
          candidate.substring(30, 60),
          candidate.substring(60, 90),
        ]);
      }
    }

    if (best != null) {
      _debugLog(
        'CIE MRZ best candidate score=${best.score} '
        'lines=${best.lines.join('|')}',
      );
    }

    return best != null && best.score >= 20 ? best.lines : null;
  }

  String _normalizeMrzLine(String value) {
    return value
        .toUpperCase()
        .replaceAll(RegExp(r'[«‹＜〈]'), '<')
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll(RegExp(r'[^A-Z0-9<]'), '');
  }

  Iterable<String> _td1LineCandidates(
    String value, {
    bool firstLine = false,
  }) sync* {
    final starts = firstLine ? _td1Starts(value) : [0];
    for (final start in starts) {
      final available = value.substring(start);
      if (available.length < 30) {
        continue;
      }

      final maxWindowOffset = available.length == 30
          ? 0
          : available.length - 30;
      for (var offset = 0; offset <= maxWindowOffset; offset++) {
        final line = available.substring(offset, offset + 30);
        if (_td1LinePattern.hasMatch(line)) {
          yield firstLine ? _normalizeFirstLineStart(line) : line;
        }
      }
    }
  }

  Iterable<int> _td1Starts(String value) sync* {
    for (var i = 0; i < value.length - 1; i++) {
      final first = value[i];
      final second = value[i + 1];
      if ((first == 'I' || first == 'C' || first == '1' || first == 'L') &&
          (second == '<' || second == 'K')) {
        yield i;
      }
    }

    final itaIndex = value.indexOf('ITA');
    if (itaIndex >= 2) {
      yield itaIndex - 2;
    }
  }

  String _normalizeFirstLineStart(String line) {
    final chars = line.split('');
    if (chars[0] == '1' || chars[0] == 'L') {
      chars[0] = 'I';
    }
    if (chars[1] == 'K') {
      chars[1] = '<';
    }
    return chars.join();
  }

  _Td1Candidate? _pickBest(_Td1Candidate? best, List<String> lines) {
    final normalized = _normalizeTd1Fields(lines);
    final score = _scoreTd1Lines(normalized);
    if (best == null || score > best.score) {
      return _Td1Candidate(lines: normalized, score: score);
    }
    return best;
  }

  List<String> _normalizeTd1Fields(List<String> lines) {
    final first = lines[0].split('');
    final second = lines[1].split('');

    first[14] = _normalizeDigitLikeChar(first[14]);
    for (final index in const [
      0,
      1,
      2,
      3,
      4,
      5,
      6,
      8,
      9,
      10,
      11,
      12,
      13,
      14,
      29,
    ]) {
      second[index] = _normalizeDigitLikeChar(second[index]);
    }

    return [first.join(), second.join(), lines[2]];
  }

  int _scoreTd1Lines(List<String> lines) {
    if (lines.length != 3 || lines.any((line) => line.length != 30)) {
      return 0;
    }
    if (!_td1StartPattern.hasMatch(lines[0])) {
      return 0;
    }
    if (!_td1LinePattern.hasMatch(lines[1]) ||
        !_td1LinePattern.hasMatch(lines[2])) {
      return 0;
    }
    if (MRZParser.tryParse(lines) == null) {
      return 0;
    }

    var score = 20;
    if (lines[0].substring(2, 5) == 'ITA') {
      score += 2;
    }
    if (_hasValidCheckDigit(lines[0].substring(5, 14), lines[0][14])) {
      score += 2;
    }
    if (_hasValidCheckDigit(lines[1].substring(0, 6), lines[1][6])) {
      score += 2;
    }
    if (_hasValidCheckDigit(lines[1].substring(8, 14), lines[1][14])) {
      score += 2;
    }
    if (RegExp(r'^[MF<]$').hasMatch(lines[1][7])) {
      score += 1;
    }
    if (lines[1].substring(15, 18) == 'ITA') {
      score += 1;
    }

    return score;
  }

  bool _hasValidCheckDigit(String value, String checkDigit) {
    return RegExp(r'^\d$').hasMatch(checkDigit) &&
        _checkDigit(value) == checkDigit;
  }

  String _checkDigit(String value) {
    const weights = [7, 3, 1];
    var sum = 0;
    for (var i = 0; i < value.length; i++) {
      sum += _mrzCharValue(value.codeUnitAt(i)) * weights[i % weights.length];
    }
    return '${sum % 10}';
  }

  int _mrzCharValue(int codeUnit) {
    if (codeUnit >= 48 && codeUnit <= 57) return codeUnit - 48;
    if (codeUnit >= 65 && codeUnit <= 90) return codeUnit - 55;
    return 0;
  }

  String _normalizeDigitLikeChar(String char) {
    switch (char) {
      case 'O':
      case 'Q':
      case 'D':
        return '0';
      case 'I':
      case 'L':
        return '1';
      case 'Z':
        return '2';
      case 'S':
        return '5';
      case 'G':
        return '6';
      case 'B':
        return '8';
      default:
        return char;
    }
  }
}

class _Td1Candidate {
  final List<String> lines;
  final int score;

  const _Td1Candidate({required this.lines, required this.score});
}
