/// Data Group metadata recovered during a document NFC read.
class RecoveredDataGroup {
  /// Human-readable group name, such as `DG1` or `DG11`.
  final String name;

  /// File identifier used to read the Data Group from the MRTD app.
  final int fid;

  /// Number of bytes read from the chip.
  final int length;

  const RecoveredDataGroup({
    required this.name,
    required this.fid,
    required this.length,
  });
}

/// Base mutable session shared by CIE and passport reads.
///
/// The current UI writes parsed values directly into session models. A future
/// shared-library version should likely convert these sessions into immutable
/// result objects before returning data to the host app.
abstract class DocumentSession {
  /// Raw DG2 photo encoded as base64.
  String? photoBase64;

  /// Detected photo format, currently `JPEG` or `JPEG2000`.
  String? photoFormat;

  /// Raw photo byte length.
  int? photoByteLength;

  /// Error captured while reading or parsing DG2.
  String? dg2Error;

  /// Data Groups successfully recovered from the chip.
  final List<RecoveredDataGroup> recoveredDataGroups = [];

  /// Adds metadata for a recovered Data Group.
  void addRecoveredDataGroup({
    required String name,
    required int fid,
    required int length,
  }) {
    recoveredDataGroups.add(
      RecoveredDataGroup(name: name, fid: fid, length: length),
    );
  }
}
