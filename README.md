<p align="center"><img src="pictures/inner-circle-ios.png" alt="Inner Circle for iOS by 4vrs — chat and calls on your own server" width="100%"></p>

# Inner Circle for iOS

Connect an iPhone or iPad to a self-hosted Inner Circle HTTPS server. The SwiftUI client uses the server's v1 password sign-in API and opens the first-party messenger in WKWebView. Choose Auto, English or Russian before connecting. Use **Other sign-in options** for the server's sign-in page.

## Build

Use Xcode 16 or newer on macOS, install XcodeGen with `brew install xcodegen`, then run `xcodegen generate` and open `InnerCircle.xcodeproj`. Choose the InnerCircle scheme and an iOS 17+ simulator. For hardware, choose a signing team and a bundle ID registered to your team. GitHub Actions runs the simulator tests and produces two separate artifacts.

## Test on iPhone from Windows

1. Download the unsigned `.ipa` and its `.sha256` file from [Releases](https://github.com/dk-1983/inner-circle-ios/releases). For an unreleased build, extract the **InnerCircle-iOS-Unsigned** artifact from a successful Actions run. **InnerCircle-iOS-Simulator** is for macOS simulators only.
2. Run `Get-FileHash .\InnerCircle-iOS-2026.12.1-unsigned.ipa -Algorithm SHA256` in PowerShell, adjusting the filename for the version. Compare the result with the checksum before signing.
3. Use [Sideloadly for Windows](https://sideloadly.io/) or AltStore Classic to sign and install the IPA with your own Apple account on an iPhone running iOS 17 or later. Follow the tool's device setup instructions. Opening the unsigned file directly on iPhone does not install it. No Apple signing credentials are used by CI.
4. Keep a trusted device linked during testing. Reuse the same signing account and application identifier for updates to preserve local storage.

Releases use year.month.release (2026.12.1). CI uses its workflow run number for the build number.

## Device checks

- Sign in with an existing user. The app remembers the server and language. The session token stays in memory and WebKit session storage. Use Sign out in the messenger to invalidate the server session.
- Open Devices and use a QR code or pairing link from a trusted device. Verify existing encrypted chats and exchange a new message with another account. Never share device links publicly.
- Test incoming and outgoing calls while open, approve camera and microphone access, record voice and video messages and check playback on another device. Test cancelling a prompt and denying access.
- Check that changing servers never opens the previous server's chats.

The server supplies the conversation UI, encryption, key storage, QR scanner, recording and WebRTC implementation. Hardware media, passkeys, file downloads, background notifications and lock-screen calls are not validated by the simulator tests. No APNs or PushKit integration is included.