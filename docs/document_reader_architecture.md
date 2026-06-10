# Document Reader Architecture

This document describes how the current document reader is organized after the
first modularization pass, and how the same pieces can be moved into a shared
library or reused from other application flows.

## Goals

The reader should behave as a reusable capability, not as a standalone app. Any
screen in the host app should be able to start the flow, read a CIE or passport,
receive a structured result, and decide which fields to use.

The low-level services should also be reusable independently. For example, a
future flow might use NFC only to validate a chip, parse MRZ OCR text, or parse
Data Group bytes that were loaded from another source.

## Current Layers

### UI Layer

The UI currently lives under `lib/screens` and `lib/widgets`.

Responsibilities:

- Camera preview and capture.
- User guidance, retry actions, and navigation.
- Displaying extracted document data.

The UI should not know APDU details, BAC internals, secure messaging, TLV
structure, MRZ parsing rules, or result-shaping rules. It should read Cubit
state, call Cubit actions, and handle only user interaction.

### Cubit And State Layer

The application flow is split into Cubit/State pairs under `lib/cubits`.

Responsibilities:

- Own scanner callbacks and stop/restart scanner previews.
- Convert recognized MRZ text into scan models through `MrzScanParserService`.
- Start, retry, and stop NFC reads through `NfcDocumentManager`.
- Translate service status messages into screen state.
- Create the final `DocumentReaderResultModel` returned to the UI.

Screens should remain stateless unless they own local presentation-only state
that cannot reasonably live in a Cubit.

### Navigation Layer

Document Reader navigation is centralized in
`lib/navigation/document_reader_router.dart`.

Responsibilities:

- Configure the GoRouter tree for the reader flow.
- Define stable route names and paths.
- Keep typed `extra` payload handling for scan models and final results in one
  place.
- Expose `DocumentReaderNavigation` so screens do not construct routes or call
  `MaterialPageRoute` directly.

The current route tree is:

```text
/
/cie/mrz
/cie/nfc
/cie/result
/passport/mrz
/passport/nfc
/passport/result
```

### Model Layer

The current model layer separates the three data shapes used by the reader:

- `DocumentScanModel` and the document-specific `CieScanModel` /
  `PassportScanModel` hold temporary MRZ access data required for BAC.
- `CieDocumentDataModel` and `PassportDocumentDataModel` hold the personal data
  read from NFC data groups.
- `CieDocumentReaderResultModel` and `PassportDocumentReaderResultModel` are the
  final immutable payloads returned to callers.

Final retained fields are intentionally limited:

- CIE: first name, last name, date of birth, tax code.
- Passport: first name, last name, date of birth.

### Service Facade

`lib/services/nfc_document_manager.dart` is the manager used by the shared NFC
Cubit.

Responsibilities:

- Start and stop NFC sessions through `flutter_nfc_kit`.
- Select the correct document workflow.
- Emit user-facing status messages.
- Orchestrate BAC, MRTD file reading, and Data Group parsing.
- Map platform errors to user-readable messages.

The facade is intentionally thin. It should not contain cryptography, TLV
parsing, APDU adapters, or Data Group parsing code.

The current demo exposes two entry paths:

- CIE with TD1 MRZ scan.
- Passport with TD3 MRZ scan.

Both document flows select the MRTD application first and use BAC with
MRZ-derived key material.

### MRTD Modules

The reusable MRTD modules live under `lib/services/mrtd`.

`mrtd_apdu.dart`

- Defines the APDU abstraction used by BAC and file reading.
- Adapts NFC tags into a common APDU interface.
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

- Parses DG1 and DG11 bytes into the current scan models. CIE reads DG1 and
  DG11; passport reads DG1 only.
- Extracts only the personal data retained by the document data models.

`tlv_helper.dart`

- Contains small TLV utilities used by Data Group parsers and secure messaging.

### Authentication

The current CIE and passport flows use BAC with MRZ-derived key material. For
CIE TD1 and passport TD3, the MRZ information string is built from:

```text
document number + check digit
date of birth + check digit
date of expiry + check digit
```

`lib/services/mrtd_key_derivation_service.dart` contains reusable MRZ key and
3DES key derivation utilities used by BAC internals.

### MRZ Scan And Parsing

MRZ scanning is handled by the custom camera widget in
`lib/widgets/mrz_camera_scanner.dart`, which captures frames and runs ML Kit
text recognition.

`lib/services/mrz_scan_parser_service.dart` normalizes OCR text, extracts TD1
or TD3 MRZ lines, validates them with `mrz_parser`, and builds `CieScanModel`
or `PassportScanModel` instances. MRZ values are used to derive BAC input only;
final displayed fields are populated from NFC data groups.

The previous standalone ML Kit text-recognition services are no longer used by
the app flow and have been removed.

## Suggested Host App API

The banking app should not push the internal screens directly. Prefer a single
public entrypoint that behaves like an async flow:

```dart
final result = await DocumentReaderFlow.open(
  context,
  config: const DocumentReaderConfig(
    allowedDocuments: {DocumentType.cie, DocumentType.passport},
    requiredFields: {
      DocumentField.firstName,
      DocumentField.lastName,
      DocumentField.dateOfBirth,
    },
  ),
);

if (result != null) {
  // The caller decides which fields are relevant for its use case.
}
```

Internally the flow can navigate through multiple pages, but the caller should
receive a single `DocumentReaderResultModel` through a flow-level API. Keep route
changes behind `DocumentReaderNavigation`, because direct route construction in
screens makes the reader depend on the host app's navigation stack.

## Suggested Shared Package Shape

```text
shared/lib/document_reader/
  auth/
    bac_auth_service.dart
    mrtd_key_derivation_service.dart
    secure_messaging.dart
  models/
    document_data_model.dart
    document_reader_result_model.dart
    document_scan_model.dart
  mrtd/
    mrtd_apdu.dart
    mrtd_file_reader.dart
    tlv_helper.dart
  mrz/
    mrz_scan_parser_service.dart
  parsers/
    dg_parsers.dart
  document_reader_service.dart
```

UI, cubits, pages, and route entrypoints should live in the UI/a11y package.
Cryptography, APDU, MRZ parsing, and Data Group parsing should live in shared
code.

## Testing Strategy

Keep unit tests around pure modules:

- BAC key/session derivation where deterministic test vectors are available.
- TLV parsing.
- DG1 and DG11 parsing.
- MRZ scanner result parsing.
- Final result model shaping.

Use integration/device tests for NFC session behavior, because tag discovery and
APDU transport require platform support and real or simulated NFC hardware.
