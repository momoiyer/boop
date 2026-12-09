# Boop product and implementation plan

## Goal

Build a polished, cozy iPhone app that gives the household one place to find, organize, and control supported devices. Each family member should eventually be able to join the same home and recover its rooms, device names, and moods on a new phone. Vendor apps may still be needed by one household admin for initial setup, updates, or features Boop cannot access.

Start with direct control from the iPhone over the local network or Bluetooth where supported. Shared household data and device control are separate concerns. The shared home stores names, rooms, moods, and permissions. Connected devices report their own state. Revisit a hub or vendor service only if a required feature needs one, such as remote access or an automation that runs while every phone is away.

## Current experience

- **Devices** lists paired lights. Tapping a light opens its controls and room assignment. The plus menu opens Bluetooth pairing, Matter setup, and Wi-Fi discovery.
- **Layout** manages floors, rooms, and light assignments. Floor rows show assigned rooms and room rows show assigned paired lights. Assignments are saved on the iPhone.
- **Settings** contains the existing mood editor. It saves brightness definitions locally. It does not apply them to hardware.
- **Discovery** can find candidates over Bluetooth for pairing or over Wi-Fi for inventory. Device control requires compatible, authorized hardware.

## Progress

| Area | Status |
| --- | --- |
| iPhone build | XcodeGen and CocoaPods build and install Boop on a physical iPhone. |
| Tuya Wi-Fi lights | Bluetooth-assisted onboarding and on/off and color control verified on a physical bulb. Bluetooth sends setup details, the bulb registers with Tuya, and Boop sends supported control commands over the local network. |
| Layout | Floor and room management, assignment from either screen, and assignment persistence are implemented. |
| Matter | A development pairing and control path exists. Hardware commissioning still needs verification. |
| Shared home | Family access, sync, and recovery on a new phone are pending. |

## Proposed Modes tab

A mode is a named lighting preset with one or more **areas**. An area can be a room, a floor, several rooms or floors, or the whole house. Pick a default area for each mode that should apply in one tap. The mode can offer other areas at run time. Room membership comes from Layout.

| Mode | Example behavior |
| --- | --- |
| Movie | Tap to apply in the default movie room or floor. Choose a different area when watching elsewhere. Save different light settings for different movie areas. |
| Reading | Choose the room where you are reading. Apply the area's reading settings to its lights. |
| Party Night | Select several floors or the whole house. Apply it in one tap. |

The editor should let the user choose the area, set on/off and brightness per light, and add color or warmth only for lights that support those settings. Leave lights with no applicable settings alone. When scopes overlap, send one command sequence per light. A manual apply should report which lights changed and which were unreachable, with a way to retry failed lights.

## Next milestones

1. **Verify the lighting commands needed for Modes.** Read supported features from each paired light. Verify brightness and supported warmth commands on real hardware.
2. **Ship a first Modes workflow.** Create and edit a preset, choose a room or floor, and apply it from the Modes tab. Reuse existing saved brightness presets where practical. Verify partial failures with one light offline.
3. **Expand to area variants and multi-floor presets.** Add per-area settings, defaults, and whole-home selection. Test reassignment, overlapping areas, and deleted rooms or lights.
4. **Add family sharing and recovery.** Verify two phones can control the same lights and restore the shared layout and modes after reinstalling.

Keep testing the existing Smart Life lights first. SmartThings, outdoor Hello Fairy lights and the remote Christmas tree, and pet devices and cameras remain later work. Keep basement Govee last for lighting. Alexa, Google Home, speakers, Apple TV, and Fire Stick remain deferred.

Keep device keys, account credentials, private network identifiers, and household activity out of source control and logs.

## Matter development build

Boop and its Matter setup extension share fabric credentials in the device Keychain. The development build uses a Matter test vendor ID. It bundles a snapshot of the 74 approved root certificates from the CSA mainnet Distributed Compliance Ledger on 2026-12-04. The commissioning flow checks attestation against these roots. Refresh the trust bundle before a distribution build and verify signing on both targets.

## Tuya Wi-Fi light development build

For a fresh checkout, install CocoaPods and XcodeGen. Extract the
`ios_core_sdk.tar.gz` archive from Boop's Tuya iOS SDK download into the
ignored `.tuya-sdk/` directory, so `ThingSmartCryption.podspec` is at its
root. Run `xcodegen generate`, then `pod install`, and open
`Boop.xcworkspace`. Repeat `pod install` after regenerating the project.

In Boop, use Devices → + → Pair via Bluetooth. Enter Boop's iOS SDK values
from Tuya's Get Key tab on the iPhone. Boop saves them in the device
Keychain and uses a separate SDK session. Keep the iPhone on home Wi-Fi
while Bluetooth sends the Wi-Fi details to the bulb. Hotspot setup is
available for compatible bulbs.

The iOS SDK download contains the app-specific SDK binary. Keep it and
credentials out of source control.
