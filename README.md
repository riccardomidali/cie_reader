# CIE Reader

Flutter application for reading an Italian **Carta d'Identita' Elettronica (CIE)** using:

- MRZ scanning from the document
- NFC with MRZ-derived BAC
- Cubit/State based scan and NFC flows
- secure messaging to read selected **Data Groups** from the chip

The app displays the recovered data directly on device. In its current state, it does not use a backend or remote synchronization.

## What It Does

The implemented flow is:

1. the user selects CIE or passport
2. the app scans the MRZ with a camera + ML Kit OCR flow and parses it with
   `mrz_parser`
3. the MRZ is used to derive BAC access keys for NFC
4. once secure messaging is established, the app reads:
   - **CIE**: **DG1** plus **DG11** for Codice Fiscale when present
   - **Passport**: **DG1** only
5. the result is shown in a summary screen with only the retained fields

## Tech Stack

- **Flutter / Dart**
- **camera** and **google_mlkit_text_recognition** for MRZ OCR
- **mrz_parser** for MRZ validation and BAC input extraction
- **flutter_bloc** for Cubit/State separation
- **go_router** for centralized Document Reader navigation
- **flutter_nfc_kit** for ISO 14443 NFC tag communication
- **pointycastle** for cryptographic primitives used by BAC and secure messaging

## Project Architecture

### Entry Point

- `lib/main.dart`
  Configures `MaterialApp.router` and delegates route setup to
  `lib/navigation/document_reader_router.dart`.

### Navigation

- `lib/navigation/document_reader_router.dart`
  Centralizes the Document Reader GoRouter configuration and route names:
  - `/`
  - `/cie/mrz`
  - `/cie/nfc`
  - `/cie/result`
  - `/passport/mrz`
  - `/passport/nfc`
  - `/passport/result`

Screens use `DocumentReaderNavigation` instead of constructing routes manually.

### Screens

- `lib/screens/cie_mrz_scan_screen.dart`
  Displays the CIE MRZ scanner and navigates when the Cubit emits a valid scan
  model.

- `lib/screens/passport_mrz_scan_screen.dart`
  Displays the passport MRZ scanner and navigates to NFC after a valid MRZ is
  recognized.

- `lib/screens/nfc_scan_screen.dart`
  Shared NFC page for CIE and passport. It receives the document scan model,
  displays reading progress, and delegates NFC work to the Cubit/manager layer.

- `lib/screens/result_screen.dart`
  Displays the final retained CIE fields.

- `lib/screens/passport_result_screen.dart`
  Displays the final retained passport fields.

Screens are intentionally UI/navigation only. MRZ parsing, scanner callbacks,
NFC orchestration, validation, and result creation live in Cubits and services.

### Cubits And State

- `lib/cubits/cie_mrz_scan_cubit.dart` and
  `lib/cubits/passport_mrz_scan_cubit.dart`
  Own scanner callbacks and convert scanner results into scan models.

- `lib/cubits/nfc_scan_cubit.dart`
  Owns shared NFC progress state, retry, and final result handling.

### Data Model

- `lib/models/document_scan_model.dart`
  Temporary scan state shared by CIE and passport flows, including MRZ access
  data needed for BAC.

- `lib/models/document_data_model.dart`
  Data read from NFC data groups and retained by document type:
  - CIE: first name, last name, date of birth, tax code
  - Passport: first name, last name, date of birth

- `lib/models/document_reader_result_model.dart`
  Immutable final payload returned by the reader flow.

- `lib/models/cie_scan_model.dart` and `lib/models/passport_scan_model.dart`
  Document-specific scan models. They avoid `session` naming and expose
  `toResult()` to produce the final result model.

### Services

- `lib/services/nfc_document_manager.dart`
  Manages the NFC document reading flow:
  - checks NFC availability
  - opens the NFC session
  - selects the MRTD AID
  - runs BAC with MRZ-derived key material
  - reads CIE DG1/DG11 and passport DG1
  - parses the data groups

- `lib/services/mrz_scan_parser_service.dart`
  Converts raw OCR text into MRZ lines used to build CIE and passport scan
  models. The MRZ is used for BAC input only; displayed fields are populated
  from NFC data groups.

## Read Data Groups

### DG1

The app extracts only the retained personal fields:

- first name and last name
- date of birth

### DG11

The app retains only the fields required by the result:

- full name
- Codice Fiscale
- full date of birth

## Requirements

### Functional

- device with a **camera**
- device with **NFC**
- a physical **CIE** card or passport to read

### Platforms

- **Android**: primary target for this project
- **iOS**: configuration is present with `platform :ios, '15.5'` and NFC capability

## Permissions and Configuration

The project already declares the required permissions.

### Android

In `android/app/src/main/AndroidManifest.xml`:

- `android.permission.CAMERA`
- `android.permission.NFC`
- camera feature is optional
- NFC feature is required (`android.hardware.nfc`, `required=true`)

### iOS

Configured items:

- `NSCameraUsageDescription`
- `NFCReaderUsageDescription`
- NFC `TAG` entitlement
- selectable ISO7816 AID `A0000002471001`

## Running the Project

### 1. Install Dependencies

```bash
flutter pub get
```

### 2. Run on a Device

MRZ scan and NFC require a physical device. Example:

```bash
flutter run
```

For Android:

```bash
flutter run -d android
```

For a connected iPhone:

```bash
flutter run -d ios
```

## Tests and Analysis

Run static analysis:

```bash
flutter analyze
```

Run tests:

```bash
flutter test
```

The test suite includes unit coverage for:

- 3DES key derivation and DES parity
- MRZ scanner result parsing
- DG1 TD1 MRZ parsing
- malformed DG1 handling
- DG11 personal details parsing
- final result model shaping

## User Flow

1. open the app
2. scan the MRZ for the selected document
3. place the selected document against the phone when requested
4. wait for BAC, chip reading, and data parsing
5. review the final screen with the retained document data

## Current Limitations

- the app currently reads CIE DG1/DG11 and passport DG1; other data groups are
  not exposed yet
- printed-code access and chip image extraction are not part of the current flow
- diagnostic logs are limited to debug builds

## Project Structure

```text
lib/
  main.dart
  models/
    cie_scan_model.dart
    document_data_model.dart
    document_reader_result_model.dart
    document_scan_model.dart
    passport_scan_model.dart
  cubits/
    cie_mrz_scan_cubit.dart
    cie_mrz_scan_state.dart
    nfc_scan_cubit.dart
    nfc_scan_state.dart
    passport_mrz_scan_cubit.dart
    passport_mrz_scan_state.dart
  navigation/
    document_reader_router.dart
  screens/
    cie_mrz_scan_screen.dart
    nfc_scan_screen.dart
    passport_mrz_scan_screen.dart
    passport_result_screen.dart
    result_screen.dart
  services/
    mrz_scan_parser_service.dart
    mrtd_key_derivation_service.dart
    nfc_document_manager.dart

```

## Possible Improvements

- support for additional data groups
- saving/exporting recovered data
- improved MRZ recognition UX
- structured logging
- broader automated tests for parsing, secure messaging, and real NFC edge cases

## Project Status

This repository is a functional prototype for CIE reading focused on:

- MRZ scan and parsing
- BAC authentication
- secure reading of the main data groups
- local result display

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE).
