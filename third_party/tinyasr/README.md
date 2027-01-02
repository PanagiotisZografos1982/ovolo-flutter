# TinyASR: offline Greek speech recognition

Ovolo recognizes speech on the device with [TinyASR](https://github.com/dkaraush/tinyasr).
It makes no network request and the app has no `INTERNET` permission.
The native library supports 64-bit ARM Android only.

## Bundled files

| File under `android/app/src/main/` | Source | SHA-256 |
| --- | --- | --- |
| `jniLibs/arm64-v8a/libtinyasr.so` | TinyASR commit `1aeee83863b9fd795a8b994965d379735dfdab67` | `1d654010513a29ecfa609c233aa7d6e0e7ece17a62199837a7620df6e724f3a0` |
| `assets/voice/el.tzf` | Hugging Face `TelegramMessenger/TinyASR`, revision `92e3cd22052e233b2eec70f91f5fafb6ceda338b` | `1812d4438bf59356ffc03658f2a6889b59a7dec00269f3735a0c7465e55c5c6a` |
| `assets/voice/silero_vad.onnx` | Silero VAD, as distributed with TinyASR | `f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31` |

Gradle removes 8 bytes from the library while packaging, so its hash inside the
APK is `d6c4f96bfa87fcb30817955b8e04d5721f1d961d3e1666a034969f3614152d21`.

The app copies each model once to its private no-backup storage and checks its
SHA-256. The expected values are in
`lib/features/voice_entry/services/voice_model_store.dart`.

## Licenses

The texts are in `assets/voice/licenses/` and are shipped inside the app.

- TinyASR: Apache-2.0
- Silero VAD: MIT
- Rust standard library and the crates it contains, linked into the native library:
  MIT, and Unicode-3.0 for its character tables

These licenses allow redistribution if their texts and copyright notices come with
the files, so keep the folder when the files move. TinyASR has no `NOTICE` file and
no other dependencies. The library and the models are unmodified; the models are
only decompressed.

The TinyASR authors state that the models were trained primarily on
[YODAS v3](https://huggingface.co/datasets/espnet/yodas3) (ESPnet, CC BY 3.0).
We have not verified this independently.

## Accuracy status: not accepted for live speech

Voice entry is not connected to the app and must stay inactive until the A9 review.

| Live speech, first attempt | Result | Required |
| --- | --- | --- |
| Amounts | 6 of 9, **failed** | 90% |
| Items | 2 of 10, **failed** | 90% |

One person spoke 9 of 19 planned phrases into an emulator. The other phrases, a real
phone and speech on the integrated page have not been tested. A wrong amount can
look perfectly clear, so the app only offers it and the user must confirm it.

## Rebuild the library

Needs git, Rust 1.101.0 with the `aarch64-linux-android` target and Android NDK
28.2.13676358.

```sh
rustup toolchain install 1.101.0 --profile minimal --target aarch64-linux-android
third_party/tinyasr/build_android.sh
```

The script builds the pinned source in a temporary folder and compares the result
with the bundled file. It does not replace the file. `exports.map` lists the only
functions that the library exports.

## Update

1. Change the commit in `build_android.sh` and run it. It reports a difference and
   prints the path of the new library.
2. Replace the library, and the models if needed, and update the hashes above and
   in `voice_model_store.dart`.
3. Check the licenses of the new versions.
4. Repeat the accuracy, memory and release APK checks on a device. Unit tests use
   a fake recognizer and do not cover the native library.
