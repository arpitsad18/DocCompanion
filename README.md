# DocCompanion

A private clinical companion for doctors, interns and residents. Android and
iOS, one Flutter codebase. Everything is encrypted and stays on the phone; there
is no account and no server.

> **Not a medical device.** The calculators and cheat sheets were drafted by AI
> and no clinician has reviewed them. See [the review record](docs/CLINICAL_REVIEW.md)
> before relying on, or sharing, any of it.

## What it does

| | |
|---|---|
| **Vault** | Photos of X-rays, CT, MRI, bloods, ECGs, microscopy, wounds and reports, encrypted and never in the phone's gallery. Sorted by type and patient, with window and contrast controls, side-by-side comparison and a redaction brush |
| **Ward** | HandoffGuard: today's plan, jobs with owner and due time, and results with trends for every inpatient. One tap drafts an I-PASS handover and checks it against the chart. See [its notes and limits](docs/handoffguard/README.md) |
| **Scan** | Reads photos of printed lab reports and history sheets on the phone. You check each value beside its picture before it is saved |
| **Patients** | Inpatient and outpatient lists, a timeline, results with trends and flags, summary export |
| **Record** | Doctor and patient recordings with consent, transcribed on the phone, with each voice labelled |
| **History** | Guided history and examination by complaint, exported as text or PDF |
| **Notes** | Templates for SOAP, progress, procedure, discharge, meetings and teaching, with dictation |
| **Journals** | PubMed search with filters, abstracts, citations and saved papers; links to guideline sites |
| **Toolkit** | 64 calculators, 34 cheat sheets plus your own, unit converter |
| **Work** | Schedule with reminders, jobs, consults (SBAR), CME credits and certificates, procedure logbook |
| **Phone** | Home-screen widget and long-press shortcuts (Android) |

## Privacy

- A random 256-bit key encrypts the database (SQLite3MultipleCiphers) and every
  picture and recording (AES-256-GCM, one key per file). Audio is encrypted as it
  is recorded.
- That key is wrapped by your PIN (PBKDF2, 600,000 rounds), by a recovery code
  and, if you choose, by fingerprint or face. **Lose both the PIN and the recovery
  code and the records can't be opened by anyone.**
- The app locks itself, blocks screenshots, and is left out of phone backups. Use
  **Settings › Back up** for an encrypted copy with its own passphrase.
- It goes online for three things: PubMed searches (your search words go to NCBI,
  so leave out patient details), free full-text lookups, and downloading a speech
  pack once from Hugging Face.

Your hospital's rules on personal devices, photography and recording still apply.

## Build

Flutter 3.50 or later and Java 21. (On Java 17 the release build stops in Android's lint step.)

```sh
flutter pub get
flutter run                                  # on a connected phone
flutter build apk --release --split-per-abi  # Android, one APK per processor
flutter build ipa                            # iOS, on a Mac with Xcode
```

iOS is configured but hasn't been built or run yet. App Store Connect will ask
about encryption: the app uses its own AES encryption for storage, so answer for
your own circumstances.

### Signing

Without a key of your own, release builds are signed with the debug key of the
machine that built them. That's fine for a trial, **but not for real patients**:
Android refuses an update signed with a different key, and uninstalling deletes
the records. Make one key and keep it safe:

```sh
keytool -genkey -v -keystore android/doccompanion.jks -keyalg RSA -keysize 4096 -validity 10000 -alias doccompanion
```

Then create `android/key.properties` (both files are ignored by git):

```properties
storeFile=doccompanion.jks
storePassword=…
keyAlias=doccompanion
keyPassword=…
```

## Test

```sh
flutter analyze
flutter test
```

`test/screens_test.dart` walks every screen with sample patients in light, dark
and at large text on a small phone. Set `DC_SHOTS=some/folder` to save pictures.

### Sheet reader

`test/scan_engine_test.dart` runs the real reader and is skipped unless `DC_ORT`
points at ONNX Runtime, for example `linux/x64/libonnxruntime.so` in the
`sherpa_onnx_linux` package in your pub cache. Everything else about scanning is
tested from saved readings.

How HandoffGuard was tested on made-up charts and sheets, and where it fails, is in
[research/handoffguard](research/handoffguard/README.md).

### Speech model tests

`test/speech_models_test.dart` runs the real speech models and is skipped unless
`DC_MODELS` points at a folder holding the unpacked
[sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx/releases) packs. On Linux,
`LD_LIBRARY_PATH` must also include the `linux/x64` folder of the
`sherpa_onnx_linux` package in your pub cache.

## Layout

```
lib/core       encryption, lock, vault files, backup, PDF, theme, shared widgets
lib/data       database, records, lab tests and ranges
lib/features   one folder per area of the app
android/app/src/main/kotlin   recording service, widget, sharing
docs           clinical review record, HandoffGuard notes and draft trial protocol
research       simulations, sheet generator and raw results
```

## Licences

Atkinson Hyperlegible is under the SIL Open Font Licence. The sheet reader's models
are PP-OCRv6 small by the PaddleOCR authors, under the Apache Licence 2.0
(`assets/models/ppocrv6_LICENSE.txt`). Silero VAD, pyannote
segmentation, MedASR, Whisper and WeSpeaker have their own terms; read MedASR's
before distributing the app.
