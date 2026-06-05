# Document Reader Architecture

This document describes how the current document reader is organized after the
first modularization pass, and how the same pieces can be moved into a shared
library or reused from other application flows.

## Goals

The reader should behave as a reusable capability, not as a standalone app. Any
screen in the host app should be able to start the flow, read a CIE or passport,
receive a structured result, and decide which fields to use.

The low-level services should also be reusable independently. For example, a
future flow might use NFC only to validate a chip, use OCR only to extract a MRZ,
or decode a DG2 photo from bytes that were loaded from another source.

## Current Layers

### UI Layer

The UI currently lives under `lib/screens` and `lib/widgets`.

Responsibilities:

- Camera preview and capture.
- User guidance, loading states, retry actions, and navigation.
- Mapping a successful scan into the next screen.
- Displaying extracted document data.

The UI should not know APDU details, PACE/BAC internals, secure messaging, TLV
structure, or image parsing rules. It should call service-level APIs and handle
only user interaction.

### Service Facade

`lib/services/nfc_service.dart` is the compatibility facade used by the existing
screens.

Responsibilities:

- Start and stop NFC sessions through `nfc_manager`.
- Select the correct document workflow.
- Emit user-facing status messages.
- Orchestrate PACE or BAC, MRTD file reading, and Data Group parsing.
- Map platform errors to user-readable messages.

The facade is intentionally thin. It should not contain cryptography, TLV
parsing, APDU adapters, or Data Group parsing code.

The current demo exposes three entry paths:

- CIE with CAN OCR.
- CIE with TD1 MRZ OCR.
- Passport with TD3 MRZ OCR.

Both CIE paths converge on MRTD Data Group reading, but they establish secure
messaging differently:

- CIE with CAN uses PACE, then selects the MRTD application through Secure
  Messaging.
- CIE with TD1 MRZ selects the MRTD application first and uses BAC with
  MRZ-derived key material.

### MRTD Modules

The reusable MRTD modules live under `lib/services/mrtd`.

`mrtd_apdu.dart`

- Defines the APDU abstraction used by PACE, BAC, and file reading.
- Adapts `nfc_manager` tags (`Iso7816` and `IsoDep`) into a common interface.
- Converts APDU responses into a normalized `ApduResponse`.

`secure_messaging.dart`

- Wraps plain APDU commands with Secure Messaging.
- Verifies and unwraps protected card responses.
- Owns SSC handling and 3DES MAC/encryption details.

`bac_auth_service.dart`

- Performs Basic Access Control for passports and CIE MRZ flows using
  MRZ-derived data.
- Produces a `SmSession` that can read protected MRTD files.

`mrtd_file_reader.dart`

- Selects the MRTD application.
- Selects and reads Data Groups by FID.
- Does not parse the returned bytes.

`dg_parsers.dart`

- Parses DG1, DG2, and DG11 bytes into the current session models.
- Extracts MRZ fields, document photo bytes, and additional personal data.

`tlv_helper.dart`

- Contains small TLV utilities used by Data Group parsers and secure messaging.

### PACE

`lib/services/mrtd_pace_service.dart` performs PACE for CIE CAN access. It
depends on the common `MrtdApduTransceiver` interface from `mrtd_apdu.dart`, so
it can be used with any APDU implementation, not only `nfc_manager`.

The service implementation also supports the MRZ password reference, but the
current CIE MRZ user flow uses BAC because it matches the observed card behavior.
CAN mode derives the PACE key seed directly from the normalized CAN. MRZ/BAC key
material is built from TD1 MRZ information:

```text
document number + check digit
date of birth + check digit
date of expiry + check digit
```

### OCR

`lib/services/mrz_ocr_service.dart` performs MRZ OCR and TD3 parsing for
passports. It uses a temporary file when OCR is invoked with image bytes because
ML Kit expects an image path.

The CAN extraction logic still lives inside `CanScanScreen`. It should be moved
into a dedicated shared service in a later refactor, for example:

```text
lib/services/ocr/can_ocr_service.dart
lib/services/ocr/can_extractor.dart
lib/services/ocr/text_recognition_service.dart
```

`lib/services/cie_mrz_ocr_service.dart` extracts the three TD1 MRZ lines from a
CIE image and creates a `CieSession.fromMrz(...)`.

### Image Decoding

`lib/services/jpeg2000_service.dart` is a platform-channel wrapper for JPEG2000
decoding. On Android the channel is implemented by:

```text
android/app/src/main/kotlin/com/rmidali/cie_reader/MainActivity.kt
android/app/src/main/kotlin/com/rmidali/cie_reader/Jpeg2000Decoder.kt
```

For a shared library integration, this should become either a dedicated plugin
or a platform module integrated with the host app's existing channel strategy.

## Suggested Host App API

The banking app should not push the internal screens directly. Prefer a single
public entrypoint that behaves like an async flow:

```dart
final result = await DocumentReaderFlow.open(
  context,
  config: const DocumentReaderConfig(
    allowedDocuments: {DocumentType.cie, DocumentType.passport},
    requiredFields: {
      DocumentField.documentNumber,
      DocumentField.firstName,
      DocumentField.lastName,
    },
  ),
);

if (result != null) {
  // The caller decides which fields are relevant for its use case.
}
```

Internally the flow can navigate through multiple pages, but the caller should
receive a single `DocumentReaderResult` through `Navigator.pop(context, result)`.
Avoid `pushReplacement` and `popUntil(route.isFirst)` inside the reusable flow,
because those operations make the reader depend on the host app's navigation
stack.

## Suggested Shared Package Shape

```text
shared/lib/document_reader/
  auth/
    bac_auth_service.dart
    pace_auth_service.dart
    secure_messaging.dart
  image_decoder/
    document_image_decoder_service.dart
    jpeg2000_decoder_channel.dart
  mrtd/
    mrtd_apdu.dart
    mrtd_file_reader.dart
    tlv_helper.dart
  ocr/
    can_ocr_service.dart
    mrz_ocr_service.dart
    text_recognition_service.dart
  parsers/
    dg_parsers.dart
  document_reader_service.dart
  document_reader_result.dart
```

UI, cubits, pages, and route entrypoints should live in the UI/a11y package.
Cryptography, APDU, parsing, OCR, and decoding should live in shared code.

## Testing Strategy

Keep unit tests around pure modules:

- PACE key derivation.
- BAC key/session derivation where deterministic test vectors are available.
- TLV parsing.
- DG1, DG2, and DG11 parsing.
- MRZ OCR text normalization and parsing.

Use integration/device tests for NFC session behavior, because tag discovery and
APDU transport require platform support and real or simulated NFC hardware.
