# AuraTV

Native tvOS media client built with Swift and SwiftUI.

> **Development preview:** AuraTV is the working project name. The original project code is available under the MIT License; third-party materials have separate terms. Binary distribution clearance is still pending. No supported public binary release is available.

AuraTV focuses on native remote navigation, accessible Apple platform controls, personal media organization, artwork management and playback of content from user-configured, authorized sources.

## Features

- Movie and series browsing, collections, search, watchlist and playback history.
- Native tvOS focus and control foundations; Apple TV Top Shelf integration.
- Role-aware artwork decoding and caching using Apple frameworks.
- AVPlayer and AetherEngine playback integrations.
- User-configured Stremio-compatible add-on interfaces.
- Subtitle styling, synchronization and Arabic/RTL rendering.
- Keychain-backed API credential storage and credential-redacted backups.

Compatibility varies by media format, service, add-on and hardware. The project is independently maintained and is not affiliated with Apple, TMDB, Stremio or other third-party providers.

## Engineering status

The certified development checkpoint is [`208c09b`](https://github.com/bandrx/b/commit/208c09ba63a40ac37cb6df65d4378b779efe9984). [CI run #220](https://github.com/bandrx/b/actions/runs/49197983349) completed all six jobs successfully, including 100 passing unit tests (8 security regression tests). These results establish simulator/build evidence, not a guarantee of physical-device performance or security.

The remaining work includes native artwork-card focus, typography, player controls, screen-by-screen visual integration and physical Apple TV validation.

## Getting started

- [Build and test](docs/BUILD.md)
- [Contribution guidelines](CONTRIBUTING.md)
- [Security reporting](SECURITY.md)
- [Roadmap](docs/ROADMAP.md)
- [Third-party licensing status](docs/THIRD_PARTY.md)

## Distribution and lawful use

Use media and services only when you have authorization. AuraTV is a client, not a content provider; it does not grant access rights to third-party media or services. No credentials or unauthorized media links should be submitted in issues or patches.

GitHub is the intended distribution channel. CI artifacts are development outputs, not supported releases. Device installation requires suitable signing and provisioning. The local QR configuration flow currently excludes credential transfers; configure secrets directly on Apple TV. Do not transfer sensitive personal information over an untrusted network.

## License status

The [MIT License](LICENSE) applies to original project code for which the maintainer holds licensing rights. Third-party code, fonts, artwork, trademarks and other separately licensed materials are not relicensed by this notice; see [third-party licensing status](docs/THIRD_PARTY.md). Binary redistribution requires separate verification of linked libraries and assets. This license does not retroactively authorize redistribution of third-party material in earlier commits.
