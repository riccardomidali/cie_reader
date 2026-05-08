# CIE Reader

Flutter application for reading an Italian **Carta d'Identita' Elettronica (CIE)** using:

- camera-based OCR to acquire the **CAN** from the front of the card
- NFC to establish a **PACE** session
- secure messaging to read selected **Data Groups** from the chip

The app displays the recovered data directly on device. In its current state, it does not use a backend or remote synchronization.

## What It Does

The implemented flow is:

1. the user frames the front side of the CIE
2. the app extracts the **CAN** using `camera` and `google_mlkit_text_recognition`
3. the CAN is used to run **PACE** against the NFC chip
4. once the secure session is established, the app reads:
   - **DG1**: essential MRZ data
   - **DG2**: document photo
   - **DG11**: additional personal details
5. the result is shown in a summary screen

## Tech Stack

- **Flutter / Dart**
- **camera** for image capture
- **Google ML Kit Text Recognition** for CAN OCR
- **nfc_manager** for ISO 14443 NFC tag communication
- **pointycastle** for cryptographic primitives used by PACE and secure messaging
- native **JPEG2000** decoder on Android via `com.gemalto.jp2:jp2-android:1.0.3`

Note: this repository uses a local dependency override for `nfc_manager` in `packages/nfc_manager`.

## Project Architecture

### Entry Point

- `lib/main.dart`
  Configures the `MaterialApp` and the main routes:
  - `/can_scan`
  - `/nfc_scan`
  - `/result`

### Screens

- `lib/screens/can_scan_screen.dart`
  Handles camera access, framing overlay, image capture, and CAN OCR.

- `lib/screens/nfc_scan_screen.dart`
  Starts NFC reading and displays the current operation status.

- `lib/screens/result_screen.dart`
  Displays DG1, DG2, DG11, and session debug information.

### Data Model

- `lib/models/cie_session.dart`
  Stores the reading session:
  - extracted CAN
  - DG1 data
  - DG2 data
  - DG11 data
  - list of recovered data groups
  - partial errors, when available

### Services

- `lib/services/nfc_service.dart`
  Orchestrates the NFC reading flow:
  - checks NFC availability
  - opens the NFC session
  - runs PACE
  - selects the MRTD AID
  - reads DG1, DG2, and DG11
  - parses the data groups

- `lib/services/mrtd_pace_service.dart`
  Implements **PACE** negotiation and secure session setup.

- `lib/services/jpeg2000_service.dart`
  Flutter bridge to the native JPEG2000 decoder.

### Native Android Code

- `android/app/src/main/kotlin/com/rmidali/cie_reader/MainActivity.kt`
  Exposes the `cie/jpeg2000` `MethodChannel`.

- `android/app/src/main/kotlin/com/rmidali/cie_reader/Jpeg2000Decoder.kt`
  Decodes the DG2 image from JPEG2000 to PNG.

## Read Data Groups

### DG1

The app extracts the main MRZ fields:

- document type
- issuing state
- document number
- first name and last name
- date of birth
- sex
- nationality
- expiry date

### DG2

Contains the holder photo. The app:

- detects JPEG or JPEG2000 images
- stores the image bytes as base64 in the session
- attempts to render the image in the final result screen

### DG11

Contains additional personal details, for example:

- full name
- Codice Fiscale
- full date of birth
- place of birth
- address

## Requirements

### Functional

- device with a **camera**
- device with **NFC**
- a physical **CIE** card to read

### Platforms

- **Android**: primary target for this project, including JPEG2000 decoding
- **iOS**: configuration is present with `platform :ios, '15.5'` and NFC capability, but the DG2 photo pipeline currently depends on a native decoder implemented only on Android

## Permissions and Configuration

The project already declares the required permissions.

### Android

In `android/app/src/main/AndroidManifest.xml`:

- `android.permission.CAMERA`
- `android.permission.NFC`
- camera feature is optional
- NFC feature is required (`android.hardware.nfc`, `required=true`)
- ML Kit metadata triggers OCR model download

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

OCR and NFC require a physical device. Example:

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

- recovered data group tracking
- CAN key seed derivation
- 3DES key derivation and DES parity
- DG1 TD1 MRZ parsing
- malformed DG1 handling
- DG2 JPEG and JPEG2000 extraction
- DG11 personal details parsing

## User Flow

1. open the app
2. frame the front side of the CIE inside the highlighted area
3. take a picture to detect the CAN
4. place the CIE against the phone when requested
5. wait for PACE, chip reading, and data parsing
6. review the final screen with data and photo

## Current Limitations

- initial recognition focuses on the **CAN**, not on other identifiers
- the app currently attempts DG1, DG2, and DG11; other data groups are not exposed yet
- **JPEG2000** decoding is implemented through a native **Android** channel
- diagnostic logs are limited to debug builds

## Project Structure

```text
lib/
  main.dart
  models/
    cie_session.dart
  screens/
    can_scan_screen.dart
    nfc_scan_screen.dart
    result_screen.dart
  services/
    jpeg2000_service.dart
    mrtd_pace_service.dart
    nfc_service.dart

android/app/src/main/kotlin/com/rmidali/cie_reader/
  MainActivity.kt
  Jpeg2000Decoder.kt

packages/nfc_manager/
  local override of the NFC plugin
```

## Possible Improvements

- support for additional data groups
- saving/exporting recovered data
- improved CAN recognition UX
- structured logging
- broader automated tests for parsing, secure messaging, and real NFC edge cases
- native JPEG2000 support on iOS

## Project Status

This repository is a functional prototype for CIE reading focused on:

- CAN extraction
- PACE authentication
- secure reading of the main data groups
- local result display

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE).
