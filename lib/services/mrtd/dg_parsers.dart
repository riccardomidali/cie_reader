import 'package:flutter/foundation.dart';

import '../../models/cie_scan_model.dart';
import '../../models/passport_scan_model.dart';
import 'tlv_helper.dart';

void _debugLog(String message) {
  if (kDebugMode) {
    debugPrint(message);
  }
}

/// Parses CIE DG1 and copies TD1 MRZ fields into a [CieScanModel].
class CieDg1Parser {
  /// Parses the DG1 bytes in place.
  ///
  /// Invalid or unsupported DG1 data is ignored and logged in debug mode,
  /// leaving the existing scan values unchanged.
  static void parse(Uint8List dg1, CieScanModel scanModel) {
    final mrzBytes = TlvHelper.findNested(dg1, [
      [0x61],
      [0x5F, 0x1F],
    ]);
    if (mrzBytes == null) {
      _debugLog('DG1: 5F1F non trovato');
      return;
    }

    final mrz = String.fromCharCodes(
      mrzBytes,
    ).replaceAll('\n', '').replaceAll('\r', '');
    if (mrz.length < 90) {
      _debugLog('DG1: MRZ troppo corta (${mrz.length})');
      return;
    }

    final line2 = mrz.substring(30, 60);
    final line3 = mrz.substring(60, 90);

    scanModel.data.dateOfBirth = _parseMrzDate(
      line2.substring(0, 6),
      pastDate: true,
    );

    final parts = line3.split('<<');
    scanModel.data.lastName = _mrzName(parts.isNotEmpty ? parts[0] : '');
    scanModel.data.firstName = _mrzName(parts.length > 1 ? parts[1] : '');

    _debugLog(
      'DG1: ${scanModel.data.firstName} ${scanModel.data.lastName} '
      'dob=${scanModel.data.dateOfBirth}',
    );
  }

  static String? _mrzName(String raw) {
    final value = raw
        .replaceAll('<', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return value.isEmpty ? null : value;
  }

  static DateTime? _parseMrzDate(String value, {required bool pastDate}) {
    if (!RegExp(r'^\d{6}$').hasMatch(value)) {
      return null;
    }

    final year = int.parse(value.substring(0, 2));
    final month = int.parse(value.substring(2, 4));
    final day = int.parse(value.substring(4, 6));
    final now = DateTime.now();
    var fullYear = 2000 + year;
    if (pastDate && fullYear > now.year) {
      fullYear -= 100;
    }
    if (!pastDate && fullYear < now.year - 20) {
      fullYear += 100;
    }
    return DateTime(fullYear, month, day);
  }
}

/// Parses passport DG1 and copies TD3 MRZ fields into a [PassportScanModel].
class PassportDg1Parser {
  /// Parses the DG1 bytes in place.
  ///
  /// On malformed data, this method logs the issue in debug mode and leaves
  /// other fields unchanged.
  static void parse(Uint8List dg1, PassportScanModel scanModel) {
    final mrzBytes = TlvHelper.findNested(dg1, [
      [0x61],
      [0x5F, 0x1F],
    ]);
    if (mrzBytes == null) {
      _debugLog('DG1: 5F1F non trovato');
      return;
    }

    final mrz = String.fromCharCodes(
      mrzBytes,
    ).replaceAll('\n', '').replaceAll('\r', '');
    if (mrz.length < 88) {
      _debugLog('DG1: MRZ TD3 troppo corta (${mrz.length})');
      return;
    }

    final line1 = mrz.substring(0, 44);
    final line2 = mrz.substring(44, 88);

    scanModel.data.dateOfBirth = _parseMrzDate(
      line2.substring(13, 19),
      pastDate: true,
    );

    final nameParts = line1.substring(5).split('<<');
    scanModel.data.lastName = _mrzName(
      nameParts.isNotEmpty ? nameParts[0] : '',
    );
    scanModel.data.firstName = _mrzName(
      nameParts.length > 1 ? nameParts[1] : '',
    );
  }

  static String? _mrzName(String raw) {
    final value = raw
        .replaceAll('<', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return value.isEmpty ? null : value;
  }

  static DateTime? _parseMrzDate(String value, {required bool pastDate}) {
    if (!RegExp(r'^\d{6}$').hasMatch(value)) {
      return null;
    }

    final year = int.parse(value.substring(0, 2));
    final month = int.parse(value.substring(2, 4));
    final day = int.parse(value.substring(4, 6));
    final now = DateTime.now();
    var fullYear = 2000 + year;
    if (pastDate && fullYear > now.year) {
      fullYear -= 100;
    }
    if (!pastDate && fullYear < now.year - 20) {
      fullYear += 100;
    }
    return DateTime(fullYear, month, day);
  }
}

/// Parses CIE DG11 additional personal details.
class CieDg11Parser {
  /// Parses DG11 bytes and copies retained CIE fields into [scanModel].
  static void parse(Uint8List dg11, CieScanModel scanModel) {
    final body = TlvHelper.findTag(dg11, [0x6B]) ?? dg11;

    final nameRaw = _str(TlvHelper.findTag(body, [0x5F, 0x0E]));
    if (nameRaw != null) {
      final parts = nameRaw.split('<<');
      scanModel.data.lastName = _name(parts.isNotEmpty ? parts[0] : '');
      scanModel.data.firstName = _name(parts.length > 1 ? parts[1] : '');
    }

    final dateOfBirth = _parseFullDate(
      _field(TlvHelper.findTag(body, [0x5F, 0x2B])),
    );
    if (dateOfBirth != null) {
      scanModel.data.dateOfBirth = dateOfBirth;
    }

    scanModel.data.taxCode = _field(TlvHelper.findTag(body, [0x5F, 0x10]));

    _debugLog(
      'DG11: cf=${scanModel.data.taxCode} dob=${scanModel.data.dateOfBirth}',
    );
  }

  static String? _str(Uint8List? bytes) {
    return bytes == null ? null : String.fromCharCodes(bytes);
  }

  static String? _field(Uint8List? bytes) {
    if (bytes == null) {
      return null;
    }
    final value = String.fromCharCodes(bytes).replaceAll('<', '').trim();
    return value.isEmpty ? null : value;
  }

  static String? _name(String raw) {
    final value = raw
        .replaceAll('<', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return value.isEmpty ? null : value;
  }

  static DateTime? _parseFullDate(String? value) {
    if (value == null || !RegExp(r'^\d{8}$').hasMatch(value)) {
      return null;
    }
    return DateTime(
      int.parse(value.substring(0, 4)),
      int.parse(value.substring(4, 6)),
      int.parse(value.substring(6, 8)),
    );
  }
}
