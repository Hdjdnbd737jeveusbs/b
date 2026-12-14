# Build and test

## Requirements

A Mac with Xcode 27.2, tvOS 27.2 SDK and installed simulator runtime; Git and network access for Swift Package Manager. A physical Apple TV requires compatible tvOS and appropriate signing/provisioning. The current development scheme is AuraTV, with a Top Shelf extension.

## Certified source reference

```sh
git clone https://github.com/bandrx/b.git
cd b
git checkout --detach 208c09ba63a40ac37cb6df65d4378b779efe9984
xcodebuild -version
xcodebuild -list -project AuraTV.xcodeproj
```

This is a development checkout, not an authorized public binary release.

```sh
xcodebuild -resolvePackageDependencies -project AuraTV.xcodeproj -scheme AuraTV -destination 'generic/platform=tvOS' -onlyUsePackageVersionsFromResolvedFile
xcodebuild build -project AuraTV.xcodeproj -scheme AuraTV -configuration Release -destination 'generic/platform=tvOS' -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO
```

For simulator tests, list available devices with `xcrun simctl list devices available` and supply the installed tvOS simulator UDID:

```sh
xcodebuild test -project AuraTV.xcodeproj -scheme AuraTV -destination 'platform=tvOS Simulator,id=YOUR_SIMULATOR_UDID' -onlyUsePackageVersionsFromResolvedFile
```

These command examples are derived from the existing CI configuration, not independently executed on a Mac for this documentation. The [certified workflow](https://github.com/bandrx/b/blob/208c09ba63a40ac37cb6df65d4378b779efe9984/.github/workflows/tvos-build.yml) is authoritative for build flags and test partitioning.

## Apple TV installation

Configure signing for the app and Top Shelf extension using an appropriate Apple developer team. App Groups and other entitlements must be supported by that team. An unsigned CI IPA is not directly installable. Free signing is not guaranteed to support every capability. Do not publish signing certificates, provisioning profiles or credentials.

Use your own authorized service keys in settings and use licensed or synthetic test media. Never commit secrets. No App Store release is planned.
