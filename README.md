# Telegram iOS Source Code Compilation Guide

We welcome all developers to use our API and source code to create applications on our platform.
There are several things we require from **all developers** for the moment.

# Creating your Telegram Application

1. [**Obtain your own api_id**](https://core.telegram.org/api/obtaining_api_id) for your application.
2. Please **do not** use the name Telegram for your app — or make sure your users understand that it is unofficial.
3. Kindly **do not** use our standard logo (white paper plane in a blue circle) as your app's logo.
3. Please study our [**security guidelines**](https://core.telegram.org/mtproto/security_guidelines) and take good care of your users' data and privacy.
4. Please remember to publish **your** code too in order to comply with the licences.

## ISOGRAM client modifications

The ISOGRAM settings screen controls lowercase display, message timestamp precision, read-receipt and typing suppression,
local message snapshots, animated-media safety limits, and optional AI/emergency actions. Lowercasing is
presentation-only; the stored message text is unchanged. Message timestamps can optionally show seconds or
milliseconds. Telegram supplies message times to whole-second precision, so the millisecond display uses `.000`
when no local high-precision timestamp exists.

Ghost mode skips the client's read-history and typing API calls when enabled. Telegram can still infer online presence
from other network activity; this client cannot guarantee a server-side invisible state. Deleted and edited text is
snapshotted locally before Postbox mutations in an app-protected Application Support file, capped at 5,000 messages.
Retained deleted messages stay in the local chat timeline with a `deleted` marker; the long-press menu opens their
edit/deletion history. The ISOGRAM settings page also includes an inspector, and records are available through
`IsogramMessageVault.records()`. Local chat hiding is keyed by peer id through
`IsogramMessageVault.setLocallyHidden(peerId:hidden:)`; incoming text and media are replaced locally without changing
server history.

Animated sticker rendering rejects unknown or over-limit file sizes and dimensions before downloading/decoding in the
chat animated-sticker node. The safe fallback is the existing local placeholder. Emergency wipe and AI operations are
available as explicit APIs: the app must connect the wipe callback to its account logout flow, and AI requests transmit
the selected text to the configured HTTPS API endpoint only after an explicit action. API keys and emergency-code
hashes are stored in the iOS Keychain.

The integration boundaries are `SyncCoreReadStateExecutors.swift` (read-history requests),
`ManagedLocalInputActivities.swift` (typing/upload activity), `Postbox.swift` (retained deletion markers and snapshots),
`ChatMessageItemImpl.swift` (local chat hiding, including media-only messages), and
`ChatMessageAnimatedStickerItemNode.swift` (animated media checks before fetch/decode). Lowercase display covers
generated interface strings, message bodies/captions, peer titles, usernames, bios, replies, and message status/time text.
A chat action can call `IsogramMessageVault.shared.setLocallyHidden(peerId:hidden:)` to hide or restore a peer locally.
The long-press menu exposes explicit summarize, translate, and draft-reply AI actions; configure the user's API key with
`setAPIKey(_:)`. Configure the emergency code with `IsogramEmergencyWipe.setCode(_:)`;
`wipeLocalData(enteredCode:invalidateSession:)` clears the ISOGRAM vault/settings and awaits the app-provided account
logout callback.

Lowercase is presentation-only and does not rewrite server data. System-provided notification surfaces and some media
labels rendered outside these app components are not guaranteed to be normalized.

For sideloaded builds without the `group.<bundle-id>` App Group entitlement, the main app falls back to private
Application Support storage and its own Keychain group. This allows standalone builds without extensions to finish
startup; they do not share data with the official Telegram app or app extensions.

An iOS IPA cannot be compiled on Windows: this project requires macOS, Xcode, and Apple's iOS build tools. Windows can
be used to transfer and sideload an already-built, correctly signed IPA; use a Mac (local or hosted) for the build.

# Quick Compilation Guide

## Get the Code

```
git clone --recursive -j8 https://github.com/TelegramMessenger/Telegram-iOS.git
```

## Setup Xcode

Install Xcode (directly from https://developer.apple.com/download/applications or using the App Store).

## Adjust Configuration

1. Generate a random identifier:
```
openssl rand -hex 8
```
2. Create a new Xcode project. Use `Telegram` as the Product Name. Use `org.{identifier from step 1}` as the Organization Identifier.
3. Open `Keychain Access` and navigate to `Certificates`. Locate `Apple Development: your@email.address (XXXXXXXXXX)` and double tap the certificate. Under `Details`, locate `Organizational Unit`. This is the Team ID.
4. Edit `build-system/template_minimal_development_configuration.json`. Use data from the previous steps.

## Generate an Xcode project

```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=build-system/template_minimal_development_configuration.json \
    --xcodeManagedCodesigning
```

# Advanced Compilation Guide

## Xcode

1. Copy and edit `build-system/appstore-configuration.json`.
2. Copy `build-system/fake-codesigning`. Create and download provisioning profiles, using the `profiles` folder as a reference for the entitlements.
3. Generate an Xcode project:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=configuration_from_step_1.json \
    --codesigningInformationPath=directory_from_step_2
```

## IPA

1. Repeat the steps from the previous section. Use distribution provisioning profiles.
2. Run:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    build \
    --configurationPath=...see previous section... \
    --codesigningInformationPath=...see previous section... \
    --buildNumber=100001 \
    --configuration=release_arm64
```

# FAQ

## Xcode is stuck at "build-request.json not updated yet"

Occasionally, you might observe the following message in your build log:
```
"/Users/xxx/Library/Developer/Xcode/DerivedData/Telegram-xxx/Build/Intermediates.noindex/XCBuildData/xxx.xcbuilddata/build-request.json" not updated yet, waiting...
```

Should this occur, simply cancel the ongoing build and initiate a new one.

## Telegram_xcodeproj: no such package 

Following a system restart, the auto-generated Xcode project might encounter a build failure accompanied by this error:
```
ERROR: Skipping '@rules_xcodeproj_generated//generator/Telegram/Telegram_xcodeproj:Telegram_xcodeproj': no such package '@rules_xcodeproj_generated//generator/Telegram/Telegram_xcodeproj': BUILD file not found in directory 'generator/Telegram/Telegram_xcodeproj' of external repository @rules_xcodeproj_generated. Add a BUILD file to a directory to mark it as a package.
```

If you encounter this issue, re-run the project generation steps in the README.


# Tips

## Codesigning is not required for simulator-only builds

Add `--disableProvisioningProfiles`:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=path-to-configuration.json \
    --codesigningInformationPath=path-to-provisioning-data \
    --disableProvisioningProfiles
```

## Versions

Each release is built using a specific Xcode version (see `versions.json`). The helper script checks the versions of the installed software and reports an error if they don't match the ones specified in `versions.json`. It is possible to bypass these checks:

```
python3 build-system/Make/Make.py --overrideXcodeVersion build ... # Don't check the version of Xcode
```
