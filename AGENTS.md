# Sminthos

Sminthos configures onboard ASUS mouse settings on Apple Silicon (macOS 15+, Swift 6). `Sminthos/` owns the SwiftUI app and `MouseController` manages its state on the main actor. Keep protocol and model logic in pure-Swift `MouseCore`. `MouseHID` owns IOKit transport and discovery, and `mouse-probe` reuses `MouseHardware`.

## Device and data contracts

- Keep `MouseSession.readState()` non-mutating. Keep `--preview` read-only and gated by `#if DEBUG`.
- Before the first write packet, validate model capabilities, ranges, the active profile, Zone Mode and linked X/Y DPI axes as applicable. Reject stale compound edits.
- On firmware rejection (`FF AA`), stop without retrying or flushing. After successful mutations, flush once (`0x50 0x03`), then read back and verify the active profile and readable fields. Write-only and Speed Shift bindings use cached values.
- Run each IOKit HID open/exchange/close transaction synchronously on `MouseHardwareClient`'s serial queue, off the Swift concurrency executor. Keep borrowed input report buffers alive through `IOHIDDeviceClose`.
- Preserve HID wire compatibility and the byte-exact Windows G-Helper `.gmp1` layout. Never synthesize missing profile fields.
- During pre-release, keep internal data, preferences and caches at version `1`. Edit the current schema directly without migrations, legacy branches or compatibility aliases.

## Swift and localization

- Follow the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/). Document public APIs with `///`. Prefer optional binding and conditional casts. When a force unwrap or cast is necessary, document any non-obvious safety invariant.
- Route UI copy through `AppL10n` and `Sminthos/Resources/Localizable.xcstrings`. For `MouseCore` and `MouseHID` messages, use `SminthosLocalization` and each module's `Localizable.strings`. Match format placeholders across `en` and `zh-Hans`.

## Validation

For Swift changes, format and run strict lint from the repository root using `.swift-format`.

```bash
swift_sources=(Package.swift Sources Sminthos Tests)
xcrun swift-format format -ir "${swift_sources[@]}"
xcrun swift-format lint -sr "${swift_sources[@]}"
```

Run focused tests during development and `swift test` at the repository root at completion. For app, resource or project settings changes, also build and test the `Sminthos` scheme. Its tests run with `--preview`.

```sh
xcodebuild -project Sminthos.xcodeproj -scheme Sminthos -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/xcode build test
```

Docs-only changes may skip tests with a note. After further edits, failures or new evidence, rerun only affected checks. Fix regressions introduced by the change and report unrelated failures or remaining limitations.

## Workflow and Git

- Implement and validate without waiting for plan approval. Decide reversible details independently. Ask only when ambiguity materially affects acceptance or a decision about data loss, external protocol breaks or new dependencies lacks authorization. Continue independent work while waiting. Report authorized breaking changes.
- Commit or push only on explicit request. Give each commit one logical change and a Gitmoji title of the form `<emoji> <concise Chinese summary>`. Gitmoji is optional for PR titles.
- Prefer stacked PRs for dependent, independently reviewable changes. Keep the stack in one repository. Target trunk with the first PR and the preceding branch with each subsequent PR. Open separate PRs against the appropriate trunk for unrelated changes.
