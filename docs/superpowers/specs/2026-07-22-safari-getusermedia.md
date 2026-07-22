# Safari getUserMedia — FauxCam support

## Goal

MobileSafari on the iOS Simulator can call `navigator.mediaDevices.getUserMedia({ video: true })` and receive FauxCam frames (including a QR source that a web barcode scanner can decode). Safari networking must remain intact.

## Non-goals

- Full FigCaptureSession coverage for every RN/Flutter client (may share hooks later).
- Desktop Safari / macOS WebKit host XPCs (they do not receive Simulator `DYLD_INSERT_LIBRARIES`).
- Re-loading capture into `WebKit.Networking`, Safe Browsing, or `webprivacyd`.

## Architecture notes

- Guest is split: thin `libFaux.dylib` stub + `libFauxCapture.dylib` (AVFoundation swizzles).
- iOS 26 Simulator WebKit capture XPCs live under RuntimeRoot ExtensionKit:
  - `.../GPUExtension.appex/com.apple.WebKit.GPU`
  - `.../WebContentExtension.appex/com.apple.WebKit.WebContent`
  - `.../NetworkingExtension.appex/com.apple.WebKit.Networking` (must never load capture)
- WebKit media capture uses AVFoundation (`AVCaptureDeviceManager` / `AVVideoCaptureSource`) after device enumeration in the UI process. Stub allowlist includes MobileSafari + GPU + WebContent paths.
- ExtensionKit WebContent/GPU do not inherit plain `DYLD_INSERT_LIBRARIES` alone. Host sets both `DYLD_INSERT_LIBRARIES` and `__XPC_DYLD_INSERT_LIBRARIES` (SimCam pattern); libxpc strips the `__XPC_` prefix for XPC children. Direct `launchctl debug --environment DYLD_INSERT` on those helpers is rejected by library validation and must not be used.
- Fake `AVCaptureDeviceFormat` must advertise non-empty `videoSupportedFrameRateRanges` or WebKit rejects capabilities (`max frame rate is 0`).
- Fixture requires **HTTPS** (`Scripts/serve-getusermedia-fixture.sh`); HTTP to a LAN IP is not a secure context.

## Acceptance

1. `make dylib`; Quit FauxCam; reboot Simulator; relaunch FauxCam.
2. Serve `Fixture/GetUserMedia` with `Scripts/serve-getusermedia-fixture.sh`; open the HTTPS URL in MobileSafari.
3. Video element shows non-black frames from FauxCam once WebContent/GPU have loaded the guest; with QR source, page can decode the payload.
4. Ordinary pages still load while FauxCam is injecting; Networking never loads capture.

Spike details: `soft-memory/2026-07-22-safari-getusermedia.md`.
