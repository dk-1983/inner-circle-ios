<p align="center"><img src="pictures/inner-circle-ios.png" alt="Inner Circle for iOS by 4vrs — chat and calls on your own server" width="100%"></p>

**Contact links.** Open a public `?contact=login` link and choose Open in Inner. Sign in to the matching server and confirm the login. The `innercircle://host/contact/login` handler never changes your server or accepts keys. If unavailable, continue in the browser or paste the link in Inner search. The scanner beside search also accepts profile QR codes. These actions require the updated server web client.

# Inner Circle for iOS

2026.12.8 adds a separate sign-in choice for locked background use of the remembered device session after first unlock. Off by default. Sign out and sign in again to change it. Chat keys retain their existing policy. Enable push in the app on a provisioned build. APNs alert fetch can acknowledge received ciphertext without opening a thread. iOS controls scheduling. Test with screen locked after process eviction, decline on a second device and verify that force quitting, missing keys and reboot before first unlock do not give false receipts or answers.

### Message previews
With the matching frontend, enable notifications and choose Settings → Notification preview. When Inner is open, a current APNs binding can show a temporary, tappable in-app card with the sender, available photo and message type. Full previews can expose codes and filenames to nearby people. Private mode, locked or background delivery and unavailable sessions use generic notifications. APNs receives no preview content. This requires an APNs-enabled signed build. Check all three settings with a second account, including switching accounts and locking the phone during delivery.

2026.12.7 — с веб-клиентом 2026.12.8 нажмите имя контакта, выберите аудио или видео, затем «Звук». Локально сохраняется только тип выхода. Доступны системный маршрут, разговорный динамик iPhone, громкая связь и подключённая гарнитура Bluetooth HFP. Проверьте на iPhone входящий вызов CallKit, исходящий звонок, отключение гарнитуры и повторный звонок. CallAudioTests проверяет распознавание выходов.

Version 2026.12.5 adds the Inner Circle rings to the Home Screen icon. After signing, install over the existing app with the same Apple account and bundle identifier. Verify the icon, launch the app and confirm that previous chats are still readable. Keep a second trusted device connected throughout the update.

Xcode generates app and notification icons from the opaque 1024 × 1024 AppIcon in InnerCircle/Assets.xcassets. The device build checks the compiled asset catalog and primary icon before packaging.

Connect an iPhone or iPad to a self-hosted Inner Circle HTTPS server. The SwiftUI client uses the server's v1 password sign-in API and opens the first-party messenger in WKWebView. Choose Auto, English or Russian before connecting. Use **Other sign-in options** for the server's sign-in page.

## Build

Use Xcode 16 or newer on macOS, install XcodeGen with `brew install xcodegen`, then run `xcodegen generate` and open `InnerCircle.xcodeproj`. Choose the InnerCircle scheme and an iOS 17+ simulator. For hardware, choose a signing team and a bundle ID registered to your team. GitHub Actions runs the simulator tests and produces two separate artifacts.

## Test on iPhone from Windows

1. Download the unsigned `.ipa` and its `.sha256` file from [Releases](https://github.com/dk-1983/inner-circle-ios/releases). For an unreleased build, extract the **InnerCircle-iOS-Unsigned** artifact from a successful Actions run. **InnerCircle-iOS-Simulator** is for macOS simulators only.
2. Run `Get-FileHash .\InnerCircle-iOS-2026.12.5-unsigned.ipa -Algorithm SHA256` in PowerShell, adjusting the filename for the version. Compare the result with the checksum before signing.
3. Use [Sideloadly for Windows](https://sideloadly.io/) or AltStore Classic to sign and install the IPA with your own Apple account on an iPhone running iOS 17 or later. Follow the tool's device setup instructions. Opening the unsigned file directly on iPhone does not install it. No Apple signing credentials are used by CI.
4. Keep a trusted device linked during testing. Reuse the same signing account and application identifier for updates to preserve local storage.

Releases use year.month.release (2026.12.1). CI uses its workflow run number for the build number.

## Device checks

2026.12.4 supports production App Attest in the main frame of the selected HTTPS server. Enable App Attest for the explicit App ID, provision the production entitlement, sign with that identity, and configure the full App ID on Inner. Unsigned simulator and ad-hoc re-signed builds are only suitable for linked-device or transition tests. Preserve your existing app container and a second copy of the chat key when changing signing identities. Test first enrollment, a fresh assertion on repeat login and rejection of an assertion replay.

- Choose **First sign-in with invitation**, paste a registration code or the complete invitation from the selected HTTPS server and set a password. Check the confirmation next to the password field, then sign in with the retained username.
- On an updated server, **Remember me for 30 days** saves the expiring session in the device Keychain. Relaunch to check restoration. Closing the messenger via the back button clears the saved login. Sign out in the messenger to invalidate the server session. On the next launch the app checks the session before opening chats.
- Open Devices and use a QR code or pairing link from a trusted device. Verify existing encrypted chats and exchange a new message with another account. Never share device links publicly.
- Test incoming and outgoing calls while open, approve camera and microphone access, record voice and video messages and check playback on another device. Test cancelling a prompt and denying access.
- Check that changing servers never opens the previous server's chats.

The server supplies the conversation UI, encryption, key storage, QR scanner, recording and WebRTC implementation. Hardware media, passkeys, file downloads, background notifications and lock-screen calls are not validated by the simulator tests.

## Password recovery

Choose **Forgot password?** after checking the server address. The selected server opens its recovery form inside the app. Request a link by verified email, enter a code from a verified phone, or paste a recovery link from the administrator. After saving, sign in again. This requires a server with the recovery interface (2026.12.5 or later). To test, cancel once, then complete a reset on a test account and verify that the password field is empty and the new password works.

## 2026.12.6 · Notifications and incoming calls

Use an Apple Developer team and profiles for store.v4rs.innercircle with Push Notifications. Debug uses APNs sandbox and distributed Release uses production. Enable VoIP and audio background modes. Unsigned simulator builds and personal re-signing without the matching capabilities cannot validate delivery. Use an Inner server with APNs enabled and the matching environment. Choose Remember for 30 days when signing in through the native form. Enable notifications in Settings and grant microphone access before locking the phone.

APNs receives generic alert text via a localization key, opaque identifiers, and call type and expiry. The server holds the APNs provider key. The extension and Apple never receive chat keys. The system call surface uses a generic handle. Media still requires the encrypted offer in a live, trusted web session. Keychain access remains limited to unlocked devices. Cold start while locked, a suspended web process, or an expired session can require unlocking and reopening Inner.

On a provisioned phone test a background message tap, a locked audio answer and decline, a remote hangup, a video call, expired offers, a changed account, and disabling notifications. Confirm only the intended chat opens. Run RingTests for binding and deadline checks.

### Share sheet

Provision the app and store.v4rs.innercircle.Share with the same team and App Group group.store.v4rs.innercircle.shared. Preserve the embedded extension during signing. Share one screenshot, file up to 32 MiB, web URL or plain text up to 4000 UTF-16 units. Save the draft, open Inner, choose the right server and chat, tap Insert and review before sending. Drafts are local to the installation and available across sign-ins. Discard unwanted items before changing accounts. Files use complete protection and backup exclusion. Expired drafts are rejected and cleaned on the next inbox scan after 24 hours. Import uses 256 KiB chunks and does not send automatically.

Test Photos, Files, Safari and text selection. Check cancellation, missing group access, changing chats during insertion, existing composer content and progress on a large file. The server web client must support innerIOSDraft.

Incoming calls check the existing push/check endpoint for a remote cancellation. After answering, an already authorized microphone can be used once by the active main frame for up to six seconds. Camera permission remains separate. Denying microphone access leaves message notifications enabled. Test a remote cancellation while locked and confirm an old offer cannot start capture after unlock.

## Проверка непрерывности звука

После захвата микрофона WebKit запросы start и status только читают состояние. Повторный выбор активного выхода не переключает маршрут. CallKit по-прежнему готовит звук до ответа. На iPhone проверьте по минуте разговора в обе стороны с ответом на заблокированном экране и с исходящим вызовом. Начните без Bluetooth, переключите динамик, затем подключите гарнитуру. Проверьте звук обоих абонентов, в том числе при переходе в чат и обратно.

## Микрофон CallKit

После ответа с экрана блокировки выключите и включите микрофон через CallKit. Проверьте у собеседника тишину и возврат звука, затем состояние кнопки в приложении. Выбор выхода на экране блокировки остаётся системным. Без поддержки mute/unmute веб-клиентом действие CallKit не подтверждается.

## Видео поверх других приложений

При включённом в iOS автоматическом режиме «Картинка в картинке» примите видеозвонок и откройте другое приложение. Проверьте, что AVKit показывает движущееся видео собеседника без переписки и собственной камеры, звук продолжается и возврат не создаёт новый звонок. Повторите из чата, с исходящим звонком и при отключённом автоматическом PiP. Для проверки отключите камеру собеседника и завершите вызов. Старый кадр не должен оставаться видимым. Для этой функции нужен веб-клиент с поддержкой innerPipFrame.

## Фоновые подтверждения

При получении APNs приложение забирает зашифрованные сообщения порциями по 16 в пределах фонового времени. Проверьте очередь из 17 сообщений в нескольких чатах. Подтверждение delivered не означает прочтение. При смене сессии запросы прекращаются. Для ошибок регистрации Apple поддерживаются коды Inner-Feedback и прежние статусы HTTP.

При включённой двухэтапной проверке после пароля введите код приложения-аутентификатора или одноразовый резервный код. Для отмены нажмите «Отмена». Код не сохраняется в Keychain.
