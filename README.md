# Werkbank for iPhone and iPad

Keep an eye on the [Claude Code](https://code.claude.com) sessions on your computers while you are out, answer them and use their
terminals. The app is a remote control for [Werkbank](https://github.com/ittrail/werkbank) on your PC or the
[service without a window](https://github.com/ittrail/werkbank-headless). Claude does not run on the iPhone itself.
The app also shows how much of your Claude plan is used and lets you schedule tasks.

It needs iOS or iPadOS 18 and is in English and German. Connections are encrypted from device to device.

This is an independent project. It is not affiliated with or endorsed by Anthropic.

**Website:** <https://werkbank.ittrail.at> · **Deutsch:** [README.de.md](README.de.md) ·
[Security](SECURITY.md) · [Contributing](CONTRIBUTING.md) · [Changelog](CHANGELOG.md)

## What it looks like

<p>
  <img src="docs/bilder/board-en.webp" alt="The board: two sessions that need you, below them the ones that are working" width="24%">
  <img src="docs/bilder/history-en.webp" alt="The history of a session with a table, and a task being written" width="24%">
  <img src="docs/bilder/approval-en.webp" alt="The terminal of a session that waits for approval, with large keys for the answers" width="24%">
  <img src="docs/bilder/project-en.webp" alt="The files of a project: pictures and documents" width="24%">
</p>

All names, projects and texts in the pictures are made up. They come from the example inside the app, which runs without any connection.

## Connecting

1. In Werkbank on the PC, open "Connections" and click "Invite". On a computer without a screen, run `werkbank pair`.
2. In the app, tap "Connect a PC" and scan the QR code.
3. Compare the six digits and confirm on both sides.

On the PC you choose which projects the iPhone sees and whether it may only view or also work. **"Work" means full power:** whoever holds the
iPhone can do everything through agents and terminals that your account on the PC can. That is why the app locks itself with Face ID, Touch ID
or the device passcode as soon as a connection allows "Work". You can turn this off in the settings.

**The public proxy.** The default is the public proxy run by IT-Trail GmbH (`werkbank-proxy.ittrail.cloud`). It stays online until further
notice but can go offline at any time. There is no service guarantee. If you want to be independent, run your own with
[werkbank-proxy](https://github.com/ittrail/werkbank-proxy); the app gets its address with the invitation. The app brings the access code of the
public proxy along. The code belongs to this proxy and is not a secret.

**What iOS does not allow.** When you leave the app, the connection only stays for a short time. The app connects again when you open it. Without
a server of its own it can only notify you when iOS wakes it up, and that can take long. The app says so too.

## Building from source

You need a Mac with Xcode 27, XcodeGen (`brew install xcodegen`), Node.js 22.12 or newer and [Rust](https://rustup.rs) 1.95 or newer. The
repository `werkbank-client-kern` has to be next to this one: connection, texts and design come from there.

```sh
git clone https://github.com/ittrail/werkbank-client-kern.git
git clone https://github.com/ittrail/werkbank-ios.git
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
(cd werkbank-client-kern && bau/ios.sh)      # builds the core, only needed after changes there
cd werkbank-ios
SIM="iPhone 17e" bau/bauen.sh sim            # simulator; SIM names one that exists on your Mac
bau/bauen.sh geraet                          # for devices, unsigned
```

`Werkbank.xcodeproj`, the `Info.plist` files and `Rahmen/` are generated and not in the repository.

**To put the app on your own iPhone,** replace the identifier with one of your own, name your team and build once. Then open
`Werkbank.xcodeproj` in Xcode and start it on the device.

```sh
grep -rl 'at\.ittrail\.werkbank' project.yml App Shared ShareExtension | xargs sed -i '' 's/at\.ittrail\.werkbank/<your identifier>/g'
export WERKBANK_TEAM=<your team ID>
bau/bauen.sh sim
```

**The example** can be chosen at launch, for pictures and tests:

```sh
xcrun simctl launch "iPhone 17e" at.ittrail.werkbank -demo voll -lang en -open session:demo-3
```

| Command | What it does |
|---|---|
| `bau/bauen.sh pruefen -only-testing:WerkbankTests` | Units |
| `bau/bauen.sh pruefen -only-testing:WerkbankUITests` | Ways through the app, accessibility and speed, with the example |
| `bau/echt.sh` | Pairing and working with a real proxy and a real Werkbank on this Mac |
| `TLS=1 bau/echt.sh` | The same behind TLS, with good, expired, wrong and foreign certificates |

| Folder | Content |
|---|---|
| `App/Core` | State, navigation, settings, history, bridge to the terminal, transfers |
| `App/Screens` | All views; `RootView` decides by the width of the window |
| `App/Device` | Identity in the Secure Enclave, app lock, network, background |
| `Shared` | Building blocks of the design and what app and share extension both need |
| `ShareExtension` | What appears when you share something with Werkbank from another app |
| `Terminal` | The terminal, a Swift package of its own |
| `texte` | Sentences that only this app needs |

Comments in the code are in German.

## The repositories

| Repository | What it is |
|---|---|
| [werkbank](https://github.com/ittrail/werkbank) | The program with a window that the app connects to |
| [werkbank-headless](https://github.com/ittrail/werkbank-headless) | The service without a window for Windows, macOS and Linux |
| [werkbank-proxy](https://github.com/ittrail/werkbank-proxy) | The relay through which the devices find each other |
| [werkbank-client-kern](https://github.com/ittrail/werkbank-client-kern) | The shared Rust core of the two apps, with design and interface |
| **werkbank-ios** (this one) | The app for iPhone and iPad |
| [werkbank-android](https://github.com/ittrail/werkbank-android) | The app for Android |

## Licence

[MIT](LICENSE). Libraries and fonts by others have their own licences: [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). The app shows all
texts under "Licences".
