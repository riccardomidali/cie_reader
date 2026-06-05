import 'package:flutter/foundation.dart';

/// Small BER-TLV helper used by MRTD parsers.
///
/// This helper intentionally supports only the operations needed by the reader:
/// finding top-level/nested tags and encoding lengths for Secure Messaging.
class TlvHelper {
  const TlvHelper._();

  /// Finds the first top-level [tag] and returns its value bytes.
  static Uint8List? findTag(Uint8List data, List<int> tag) {
    int offset = 0;
    while (offset < data.length) {
      final tagStart = offset;
      if ((data[offset] & 0x1F) == 0x1F) {
        offset++;
        while (offset < data.length && (data[offset] & 0x80) != 0) {
          offset++;
        }
        if (offset >= data.length) {
          break;
        }
        offset++;
      } else {
        offset++;
      }

      final foundTag = data.sublist(tagStart, offset);
      if (offset >= data.length) {
        break;
      }

      final lengthRead = _readLength(data, offset);
      if (lengthRead == null) {
        break;
      }
      offset = lengthRead.nextOffset;

      final end = offset + lengthRead.length;
      if (end > data.length) {
        break;
      }

      final value = data.sublist(offset, end);
      offset = end;

      if (_bytesEqual(foundTag, tag)) {
        return value;
      }
    }

    return null;
  }

  /// Walks a nested TLV path and returns the value at the final tag.
  static Uint8List? findNested(Uint8List data, List<List<int>> path) {
    Uint8List? current = data;
    for (final tag in path) {
      if (current == null) {
        return null;
      }
      current = findTag(current, tag);
    }
    return current;
  }

  /// Encodes a BER-TLV length field.
  static List<int> encodeLength(int length) {
    if (length < 0x80) {
      return [length];
    }

    final bytes = <int>[];
    var value = length;
    while (value > 0) {
      bytes.insert(0, value & 0xFF);
      value >>= 8;
    }
    return [0x80 | bytes.length, ...bytes];
  }

  static _LengthRead? _readLength(Uint8List data, int offset) {
    if (offset >= data.length) {
      return null;
    }

    if (data[offset] < 0x80) {
      return _LengthRead(length: data[offset], nextOffset: offset + 1);
    }

    final byteCount = data[offset] & 0x7F;
    if (byteCount == 0 || offset + 1 + byteCount > data.length) {
      return null;
    }

    var length = 0;
    var cursor = offset + 1;
    for (int i = 0; i < byteCount; i++) {
      length = (length << 8) | data[cursor++];
    }

    return _LengthRead(length: length, nextOffset: cursor);
  }

  static bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) {
      return false;
    }
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }
}

class _LengthRead {
  final int length;
  final int nextOffset;

  const _LengthRead({required this.length, required this.nextOffset});
}
