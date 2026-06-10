import 'package:mrz_parser/mrz_parser.dart';

import '../models/cie_scan_model.dart';
import '../models/passport_scan_model.dart';

/// Error thrown when scanner MRZ data cannot be converted into a scan model.
class MrzScanParserException implements Exception {
  /// User-readable failure message.
  final String message;

  const MrzScanParserException(this.message);

  @override
  String toString() => message;
}

/// Converts MRZ scanner results into document scan models.
class MrzScanParserService {
  static final _td1LinePattern = RegExp(r'^[A-Z0-9<]{30}$');
  static final _td1StartPattern = RegExp(r'^[IC]<');
  static final _td3LinePattern = RegExp(r'^[A-Z0-9<]{44}$');

  /// Builds a CIE scan model from a TD1 MRZ scanner result.
  CieScanModel parseCieResult(MRZResult result) {
    if (!isCieResult(result)) {
      throw const MrzScanParserException(
        'MRZ rilevata ma non sembra una CIE italiana.',
      );
    }

    return CieScanModel.fromMrz(mrzLines: _td1LinesFromResult(result));
  }

  /// Tries to build a CIE scan model from raw OCR text emitted by the scanner.
  CieScanModel? tryParseCieText(String rawText) {
    final lines = extractTd1Lines(rawText);
    if (lines == null) return null;

    final result = MRZParser.tryParse(lines);
    if (result == null) return null;

    return parseCieResult(result);
  }

  /// Builds a passport scan model from a TD3 MRZ scanner result.
  PassportScanModel parsePassportResult(MRZResult result) {
    return PassportScanModel.fromMrzLines(
      mrzLines: _td3LinesFromResult(result),
    );
  }

  /// Tries to build a passport scan model from raw OCR text emitted by scanner.
  PassportScanModel? tryParsePassportText(String rawText) {
    final lines = extractTd3Lines(rawText);
    if (lines == null) return null;

    final result = MRZParser.tryParse(lines);
    if (result == null) return null;

    return parsePassportResult(result);
  }

  /// Returns whether [result] represents an Italian CIE-compatible MRZ.
  bool isCieResult(MRZResult result) {
    final documentType = result.documentType.toUpperCase();
    final countryCode = result.countryCode.toUpperCase();
    return countryCode == 'ITA' &&
        (documentType == 'I' ||
            documentType == 'ID' ||
            documentType == 'C' ||
            documentType.startsWith('I') ||
            documentType.startsWith('C'));
  }

  /// Returns the three TD1 MRZ lines found in [rawText], if any.
  List<String>? extractTd1Lines(String rawText) {
    final normalizedLines = rawText
        .split(RegExp(r'\r?\n'))
        .map(_normalizeOcrMrzLine)
        .where((line) => line.isNotEmpty)
        .toList();

    _Td1Candidate? best;

    for (var i = 0; i < normalizedLines.length - 2; i++) {
      for (final first in _td1LineCandidates(
        normalizedLines[i],
        firstLine: true,
      )) {
        for (final second in _td1LineCandidates(normalizedLines[i + 1])) {
          for (final third in _td1LineCandidates(normalizedLines[i + 2])) {
            best = _pickBestTd1(best, [first, second, third]);
          }
        }
      }
    }

    final compact = normalizedLines.join();
    for (final start in _td1Starts(compact)) {
      if (compact.length >= start + 90) {
        final candidate = compact.substring(start, start + 90);
        best = _pickBestTd1(best, [
          candidate.substring(0, 30),
          candidate.substring(30, 60),
          candidate.substring(60, 90),
        ]);
      }
    }

    final firstLineCandidates = normalizedLines
        .expand(_td1FirstLineFragments)
        .toSet();
    final secondLineCandidates = normalizedLines
        .expand(_td1SecondLineFragments)
        .toSet();
    final thirdLineCandidates = normalizedLines
        .expand(_td1NameLineFragments)
        .toSet();

    for (final first in firstLineCandidates) {
      for (final second in secondLineCandidates) {
        for (final third in thirdLineCandidates) {
          best = _pickBestTd1(best, [first, second, third]);
        }
      }
    }

    return best != null && best.score >= 20 ? best.lines : null;
  }

  /// Returns whether [rawText] contains a likely TD1 MRZ prefix.
  bool hasLikelyTd1Text(String rawText) {
    final normalizedLines = rawText
        .split(RegExp(r'\r?\n'))
        .map(_normalizeOcrMrzLine)
        .where((line) => line.isNotEmpty)
        .toList();
    final compact = normalizedLines.join();
    return normalizedLines.any(_hasTd1Start) || _hasTd1Start(compact);
  }

  /// Returns the two TD3 MRZ lines found in [rawText], if any.
  List<String>? extractTd3Lines(String rawText) {
    final normalizedLines = rawText
        .split(RegExp(r'\r?\n'))
        .map(_normalizeOcrMrzLine)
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

  /// Returns whether [rawText] contains a likely TD3 passport MRZ prefix.
  bool hasLikelyTd3Text(String rawText) {
    final normalizedLines = rawText
        .split(RegExp(r'\r?\n'))
        .map(_normalizeOcrMrzLine)
        .where((line) => line.isNotEmpty)
        .toList();
    final compact = normalizedLines.join();
    return normalizedLines.any((line) => line.contains('P<')) ||
        compact.contains('P<');
  }

  List<String> _td1LinesFromResult(MRZResult result) {
    final documentType = _padRight(_mrz(result.documentType), 2);
    final countryCode = _padRight(_mrz(result.countryCode), 3);
    final documentNumber = _padRight(_mrz(result.documentNumber), 9);
    final birthDate = _yyMMdd(result.birthDate);
    final expiryDate = _yyMMdd(result.expiryDate);
    final nationality = _padRight(_mrz(result.nationalityCountryCode), 3);
    final optionalData1 = _padRight(_mrz(result.personalNumber), 15);
    final optionalData2 = _padRight(_mrz(result.personalNumber2 ?? ''), 11);

    final line1 =
        '$documentType$countryCode$documentNumber'
        '${_checkDigit(documentNumber)}$optionalData1';
    final line2WithoutComposite =
        '$birthDate${_checkDigit(birthDate)}'
        '${_sexMrz(result.sex)}'
        '$expiryDate${_checkDigit(expiryDate)}'
        '$nationality$optionalData2';
    final compositeSource =
        '$documentNumber${_checkDigit(documentNumber)}'
        '$optionalData1'
        '$birthDate${_checkDigit(birthDate)}'
        '$expiryDate${_checkDigit(expiryDate)}'
        '$optionalData2';
    final line2 = '$line2WithoutComposite${_checkDigit(compositeSource)}';
    final line3 = _padRight(
      '${_mrzName(result.surnames)}<<${_mrzName(result.givenNames)}',
      30,
    );

    return [
      line1.substring(0, 30),
      line2.substring(0, 30),
      line3.substring(0, 30),
    ];
  }

  List<String> _td3LinesFromResult(MRZResult result) {
    final documentNumber = _mrz(
      result.documentNumber,
    ).padRight(9, '<').substring(0, 9);
    final birthDate = _yyMMdd(result.birthDate);
    final expiryDate = _yyMMdd(result.expiryDate);
    final personalNumber = _mrz(
      result.personalNumber,
    ).padRight(14, '<').substring(0, 14);
    final line2WithoutComposite =
        '$documentNumber${_checkDigit(documentNumber)}'
        '${_mrz(result.nationalityCountryCode).padRight(3, '<').substring(0, 3)}'
        '$birthDate${_checkDigit(birthDate)}'
        '${_sexMrz(result.sex)}'
        '$expiryDate${_checkDigit(expiryDate)}'
        '$personalNumber${_checkDigit(personalNumber)}';
    final compositeSource =
        line2WithoutComposite.substring(0, 10) +
        line2WithoutComposite.substring(13, 20) +
        line2WithoutComposite.substring(21, 43);

    final firstLine = _padRight44(
      '${_mrz(result.documentType).padRight(2, '<').substring(0, 2)}'
      '${_mrz(result.countryCode).padRight(3, '<').substring(0, 3)}'
      '${_mrzName(result.surnames)}<<${_mrzName(result.givenNames)}',
    );

    final secondLine = '$line2WithoutComposite${_checkDigit(compositeSource)}';

    return [firstLine, secondLine];
  }

  String _normalizeOcrMrzLine(String value) {
    return value
        .toUpperCase()
        .replaceAll(RegExp(r'[«‹＜〈⟨≪⪡《]'), '<')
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

  Iterable<String> _td1FirstLineFragments(String value) sync* {
    for (final start in _td1Starts(value)) {
      final available = value.substring(start);
      if (available.length < 15) continue;

      final line = _normalizeFirstLineStart(
        available.length >= 30
            ? available.substring(0, 30)
            : available.padRight(30, '<'),
      );
      if (_td1LinePattern.hasMatch(line) && line.substring(2, 5) == 'ITA') {
        yield line;
      }
    }
  }

  Iterable<String> _td1SecondLineFragments(String value) sync* {
    for (var start = 0; start <= value.length - 18; start++) {
      final available = value.substring(start);
      final prefix = available.length >= 18
          ? available.substring(0, 18)
          : available.padRight(18, '<');
      final optionalData2 = available.length >= 29
          ? available.substring(18, 29)
          : ''.padRight(11, '<');
      final line = '$prefix$optionalData2<';
      if (line.length != 30 || !_td1LinePattern.hasMatch(line)) continue;

      final normalized = _normalizeTd1SecondLine(line);
      if (normalized[7] != 'M' &&
          normalized[7] != 'F' &&
          normalized[7] != '<') {
        continue;
      }
      if (normalized.substring(15, 18) != 'ITA') continue;
      if (!_hasValidCheckDigit(normalized.substring(0, 6), normalized[6])) {
        continue;
      }
      if (!_hasValidCheckDigit(normalized.substring(8, 14), normalized[14])) {
        continue;
      }
      yield normalized;
    }
  }

  Iterable<String> _td1NameLineFragments(String value) sync* {
    final normalizedValue = value.contains('<<')
        ? value
        : value.replaceFirst('K<', '<<').replaceFirst('<K', '<<');
    if (!normalizedValue.contains('<<')) return;

    final windows = <String>[];
    if (normalizedValue.length <= 30) {
      windows.add(normalizedValue.padRight(30, '<'));
    } else {
      for (var start = 0; start <= normalizedValue.length - 30; start++) {
        windows.add(normalizedValue.substring(start, start + 30));
      }
    }

    for (final window in windows) {
      if (!window.contains('<<') || !_td1LinePattern.hasMatch(window)) {
        continue;
      }
      if (!RegExp(r'[A-Z]').hasMatch(window.replaceAll('<', ''))) {
        continue;
      }
      yield window;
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

  bool _hasTd1Start(String value) {
    return value.contains('I<ITA') ||
        value.contains('C<ITA') ||
        value.contains('1<ITA') ||
        value.contains('L<ITA') ||
        value.contains('IKITA') ||
        value.contains('CKITA');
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

  _Td1Candidate? _pickBestTd1(_Td1Candidate? best, List<String> lines) {
    final normalized = _normalizeTd1Fields(lines);
    final score = _scoreTd1Lines(normalized);
    if (best == null || score > best.score) {
      return _Td1Candidate(lines: normalized, score: score);
    }
    return best;
  }

  List<String> _normalizeTd1Fields(List<String> lines) {
    final first = lines[0].split('');
    final second = _normalizeTd1SecondLine(lines[1]).split('');
    final third = lines[2].split('');

    for (final index in const [2, 3, 4]) {
      first[index] = _normalizeLetterLikeChar(first[index]);
    }

    first[14] = _normalizeDigitLikeChar(first[14]);
    if (!_hasValidCheckDigit(first.join().substring(5, 14), first[14])) {
      first[14] = _checkDigit(first.join().substring(5, 14));
    }

    for (var i = 0; i < third.length; i++) {
      third[i] = _normalizeLetterLikeChar(third[i]);
    }

    final firstLine = first.join();
    final secondBeforeComposite = second.join();
    final compositeSource =
        firstLine.substring(5, 30) +
        secondBeforeComposite.substring(0, 7) +
        secondBeforeComposite.substring(8, 15) +
        secondBeforeComposite.substring(18, 29);
    second[29] = _checkDigit(compositeSource);

    return [firstLine, second.join(), third.join()];
  }

  String _normalizeTd1SecondLine(String line) {
    final second = line.padRight(30, '<').substring(0, 30).split('');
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
    for (final index in const [15, 16, 17]) {
      second[index] = _normalizeLetterLikeChar(second[index]);
    }
    if (second[7] == 'P') {
      second[7] = 'F';
    }
    return second.join();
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
    return _td3LinePattern.hasMatch(line) ? line : null;
  }

  String _padRight(String value, int length) {
    if (value.length >= length) return value.substring(0, length);
    return value.padRight(length, '<');
  }

  String _padRight44(String value) {
    final normalized = _mrz(value);
    if (normalized.length >= 44) {
      return normalized.substring(0, 44);
    }
    return normalized.padRight(44, '<');
  }

  String _mrzName(String value) {
    return _mrz(value).replaceAll(RegExp(r'\s+'), '<');
  }

  String _mrz(String value) {
    return value.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9<]'), '<');
  }

  String _sexMrz(Sex sex) {
    switch (sex) {
      case Sex.male:
        return 'M';
      case Sex.female:
        return 'F';
      case Sex.none:
        return '<';
    }
  }

  String _yyMMdd(DateTime date) {
    return '${(date.year % 100).toString().padLeft(2, '0')}'
        '${date.month.toString().padLeft(2, '0')}'
        '${date.day.toString().padLeft(2, '0')}';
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

  String _normalizeLetterLikeChar(String char) {
    switch (char) {
      case '0':
        return 'O';
      case '1':
        return 'I';
      case '2':
        return 'Z';
      case '5':
        return 'S';
      case '6':
        return 'G';
      case '8':
        return 'B';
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
