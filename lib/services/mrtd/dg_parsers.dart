import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../models/cie_session.dart';
import '../../models/document_session.dart';
import '../../models/passport_session.dart';
import 'tlv_helper.dart';

void _debugLog(String message) {
  if (kDebugMode) {
    debugPrint(message);
  }
}

/// Parses CIE DG1 and copies TD1 MRZ fields into a [CieSession].
class CieDg1Parser {
  /// Parses the DG1 bytes in place.
  ///
  /// Invalid or unsupported DG1 data is ignored and logged in debug mode,
  /// leaving the existing session values unchanged.
  static void parse(Uint8List dg1, CieSession session) {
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

    final line1 = mrz.substring(0, 30);
    final line2 = mrz.substring(30, 60);
    final line3 = mrz.substring(60, 90);

    session.documentCode = _clean(line1.substring(0, 2));
    session.issuingState = _clean(line1.substring(2, 5));
    session.documentNumber = _clean(line1.substring(5, 14));
    session.dateOfBirth = line2.substring(0, 6);
    session.gender = line2[7] == '<' ? null : line2[7];
    session.dateOfExpiry = line2.substring(8, 14);
    session.nationality = _clean(line2.substring(15, 18));

    final parts = line3.split('<<');
    session.lastName = _mrzName(parts.isNotEmpty ? parts[0] : '');
    session.firstName = _mrzName(parts.length > 1 ? parts[1] : '');

    _debugLog(
      'DG1: ${session.firstName} ${session.lastName} '
      'doc=${session.documentNumber} dob=${session.dateOfBirth}',
    );
  }

  static String? _clean(String raw) {
    final value = raw.replaceAll('<', '').trim();
    return value.isEmpty ? null : value;
  }

  static String? _mrzName(String raw) {
    final value = raw
        .replaceAll('<', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return value.isEmpty ? null : value;
  }
}

/// Parses passport DG1 and copies TD3 MRZ fields into a [PassportSession].
class PassportDg1Parser {
  /// Parses the DG1 bytes in place.
  ///
  /// On malformed data, this method stores a readable error in
  /// [PassportSession.dg1Error] and leaves other fields unchanged.
  static void parse(Uint8List dg1, PassportSession session) {
    final mrzBytes = TlvHelper.findNested(dg1, [
      [0x61],
      [0x5F, 0x1F],
    ]);
    if (mrzBytes == null) {
      session.dg1Error = 'DG1: 5F1F non trovato';
      _debugLog(session.dg1Error!);
      return;
    }

    final mrz = String.fromCharCodes(
      mrzBytes,
    ).replaceAll('\n', '').replaceAll('\r', '');
    if (mrz.length < 88) {
      session.dg1Error = 'DG1: MRZ TD3 troppo corta (${mrz.length})';
      _debugLog(session.dg1Error!);
      return;
    }

    final line1 = mrz.substring(0, 44);
    final line2 = mrz.substring(44, 88);

    session.documentType = _clean(line1.substring(0, 2));
    session.issuingState = _clean(line1.substring(2, 5));
    session.documentNumber = _clean(line2.substring(0, 9));
    session.nationality = _clean(line2.substring(10, 13));
    session.dateOfBirth = _parseMrzDate(
      line2.substring(13, 19),
      pastDate: true,
    );
    session.gender = line2[20] == '<' ? null : line2[20];
    session.dateOfExpiry = _parseMrzDate(
      line2.substring(21, 27),
      pastDate: false,
    );
    session.personalNumber = _clean(line2.substring(28, 42));

    final nameParts = line1.substring(5).split('<<');
    session.lastName = _mrzName(nameParts.isNotEmpty ? nameParts[0] : '');
    session.firstName = _mrzName(nameParts.length > 1 ? nameParts[1] : '');
  }

  static String? _clean(String raw) {
    final value = raw.replaceAll('<', '').trim();
    return value.isEmpty ? null : value;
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

/// Extracts the document photo from DG2 biometric data.
///
/// The parser supports JPEG and JPEG2000 byte detection. It stores the raw image
/// as base64 in the session because the current UI model already exposes photos
/// in that format.
class Dg2PhotoParser {
  /// Parses DG2 bytes and writes image metadata to [session].
  static void parse(Uint8List dg2, DocumentSession session) {
    final bdb = TlvHelper.findNested(dg2, [
      [0x7F, 0x61],
      [0x7F, 0x60],
      [0x5F, 0x2E],
    ]);

    Uint8List? image = bdb != null ? _extractFromBdb(bdb) : null;
    image ??= _scanMagic(dg2);

    if (image != null) {
      session.photoFormat = _formatName(image);
      session.photoByteLength = image.length;
      session.photoBase64 = base64Encode(image);
      _debugLog(
        'DG2: immagine ${image.length} byte format=${session.photoFormat}',
      );
    } else {
      _debugLog('DG2: immagine non trovata');
    }
  }

  static Uint8List? _extractFromBdb(Uint8List bdb) {
    if (bdb.length > 46) {
      final candidate = bdb.sublist(46);
      if (_isJpeg(candidate) || _isJp2(candidate)) {
        return candidate;
      }
    }
    return _scanMagic(bdb);
  }

  static Uint8List? _scanMagic(Uint8List data) {
    for (int i = 0; i < data.length - 4; i++) {
      final candidate = data.sublist(i);
      if (_isJpeg(candidate) || _isJp2(candidate)) {
        return candidate;
      }
    }
    return null;
  }

  static bool _isJpeg(Uint8List data) {
    return data.length >= 3 &&
        data[0] == 0xFF &&
        data[1] == 0xD8 &&
        data[2] == 0xFF;
  }

  static bool _isJp2(Uint8List data) {
    if (data.length >= 2 && data[0] == 0xFF && data[1] == 0x4F) {
      return true;
    }
    if (data.length >= 8 &&
        data[0] == 0x00 &&
        data[1] == 0x00 &&
        data[2] == 0x00 &&
        data[3] == 0x0C &&
        data[4] == 0x6A &&
        data[5] == 0x50 &&
        data[6] == 0x20 &&
        data[7] == 0x20) {
      return true;
    }
    return false;
  }

  static String? _formatName(Uint8List data) {
    if (_isJpeg(data)) {
      return 'JPEG';
    }
    if (_isJp2(data)) {
      return 'JPEG2000';
    }
    return null;
  }
}

/// Backward-compatible CIE DG2 parser name.
///
/// Existing tests and screens import `CieDg2Parser`; internally DG2 photo
/// extraction is document-agnostic and delegated to [Dg2PhotoParser].
class CieDg2Parser {
  /// Parses DG2 bytes and writes image metadata to [session].
  static void parse(Uint8List dg2, DocumentSession session) {
    Dg2PhotoParser.parse(dg2, session);
  }
}

/// Parses CIE DG11 additional personal details.
class CieDg11Parser {
  /// Parses DG11 bytes and copies full name, birth, address, and tax code fields
  /// into [session] when present.
  static void parse(Uint8List dg11, CieSession session) {
    final body = TlvHelper.findTag(dg11, [0x6B]) ?? dg11;

    final nameRaw = _str(TlvHelper.findTag(body, [0x5F, 0x0E]));
    if (nameRaw != null) {
      session.fullName = nameRaw;
      final parts = nameRaw.split('<<');
      session.fullLastName = _name(parts.isNotEmpty ? parts[0] : '');
      session.fullFirstName = _name(parts.length > 1 ? parts[1] : '');
    }

    session.fullDateOfBirth = _field(TlvHelper.findTag(body, [0x5F, 0x2B]));
    session.placeOfBirth = _field(TlvHelper.findTag(body, [0x5F, 0x11]));

    final addrRaw = _str(TlvHelper.findTag(body, [0x5F, 0x42]));
    if (addrRaw != null) {
      session.address = addrRaw
          .replaceAll('<', ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    }

    session.taxCode = _field(TlvHelper.findTag(body, [0x5F, 0x10]));

    _debugLog(
      'DG11: cf=${session.taxCode} dob=${session.fullDateOfBirth} '
      'pob=${session.placeOfBirth} addr=${session.address}',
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
}

/// Parses passport DG11 additional personal details when present.
class PassportDg11Parser {
  /// Parses DG11 bytes and copies available additional details into [session].
  static void parse(Uint8List dg11, PassportSession session) {
    final body = TlvHelper.findTag(dg11, [0x6B]) ?? dg11;

    final nameRaw = _str(TlvHelper.findTag(body, [0x5F, 0x0E]));
    if (nameRaw != null) {
      session.fullName = nameRaw;
      final parts = nameRaw.split('<<');
      session.fullLastName = _name(parts.isNotEmpty ? parts[0] : '');
      session.fullFirstName = _name(parts.length > 1 ? parts[1] : '');
    }

    session.fullDateOfBirth = _field(TlvHelper.findTag(body, [0x5F, 0x2B]));
    session.placeOfBirth = _field(TlvHelper.findTag(body, [0x5F, 0x11]));

    final addrRaw = _str(TlvHelper.findTag(body, [0x5F, 0x42]));
    if (addrRaw != null) {
      session.address = addrRaw
          .replaceAll('<', ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    }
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
}
