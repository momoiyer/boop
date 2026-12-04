# Boop product and implementation plan

## Goal

Build a polished, cozy iPhone app that gives the household one place to find, organize, and control supported devices. Each family member should eventually be able to join the same home and recover its rooms, device names, and moods on a new phone. Vendor apps may still be needed by one household admin for initial setup, updates, or features Boop cannot access.

Start with direct control from the iPhone over the local network or Bluetooth where supported. Shared household data and device control are separate concerns. The shared home stores names, rooms, moods, and permissions. Connected devices report their own state. Revisit a hub or vendor service only if a required feature needs one, such as remote access or an automation that runs while every phone is away.

## Experience

- **Home** groups devices by floor and room. Use native SwiftUI controls, warm cream and terracotta, and layouts that support Dynamic Type and VoiceOver.
- **Find Devices** discovers candidates using supported local protocols. Show whether a device is discovered, identified, or verified for control. One physical device may advertise over multiple protocols.
- **Identify** lets a person label a candidate as a light, pet feeder, litter box, camera, or other device and assign a name, floor, and room. Blink a light only when its control connection is verified and the user taps Identify.
- **Moods** apply settings across selected lights in one or more rooms. Start with on/off and brightness, then add color and warmth where supported. Report which devices did not apply a mood.
- **Shared home** lets family members join once and restore the home on another iPhone. Verify whether each device's authorization can be restored or needs a one-time setup step.

## Device order

| Priority | Devices | Approach |
| --- | --- | --- |
| First | Smart Life lights outside the basement | Discover available Tuya-platform candidates, identify one light, and verify authorized local state reads and on/off control. Leave the previously investigated desk lamp aside for now. |
| Next | Other Smart Life and SmartThings lights | Confirm supported features one model at a time and test room controls across multiple lights. |
| Later | Hello Fairy outdoor lights and the remote-controlled Christmas tree | Check whether Hello Fairy works over Bluetooth. Identify the tree remote's protocol and check how the tree behaves when power is restored. |
| Later | Smart Life or Tuya pet feeder and litter box, Owltron CCTV, and Camtro doorbell | Verify each device's capabilities individually. Treat feeder controls, live video, recordings, and doorbell events as separate features. |
| Last for lighting | Basement Govee lights | Use Govee LAN discovery and verify control when the earlier lighting work is complete. |
| Deferred | Alexa, Google Home, Bluetooth speakers, Apple TV, and Fire Stick | Consider voice and media integrations after the core home experience works. |

## Current checkpoint

- The `feat/boop-inventory` branch contains a SwiftUI prototype and an XcodeGen specification targeting iOS 17. The app saves a manual inventory and brightness mood definitions locally. Find Devices now listens for possible Smart Life announcements and lets you classify a result in the inventory. The recorded network address is a discovery snapshot and may change. Hardware control and household sync are pending.
- Swift type-checking with warnings treated as errors passed on macOS. An iPhone build and Simulator review require full Xcode.
- An earlier Mac scan heard six Tuya-format discovery senders. Each accepted a connection on the local control port. Device categories, authentication, and actual control are unverified. No control commands were sent.
- A prior scan discovered six Govee H6008 bulbs and one Matter advertisement of unknown identity. The Matter advertisement may overlap with another result.

## Milestones

1. **Build and review on iPhone.** After the macOS update and Xcode installation, generate the project with XcodeGen, build it, and check adding and editing an inventory device and saving a mood. Review small-screen layout, dark mode, and accessibility.
2. **Find and label devices.** Verify the discovery screen and inventory import on a physical iPhone. The app includes the Local Network usage description. Apple’s multicast networking entitlement and matching signing configuration are needed for iOS broadcast reception.
3. **Control the first Smart Life light.** Use supported pairing or authorized device credentials. Confirm an authenticated state read, on/off control, and state readback. Then let the user identify and assign the light to a room.
4. **Apply a mood across lights.** Add more supported lights, apply a saved mood, and verify that reachable lights update and failures are visible.
5. **Share the home.** Have two family members control supported lights and see the same room assignments. Test restoring the home from a fresh installation without repeating vendor setup where the device allows it.

Keep device keys, account credentials, private network identifiers, and household activity out of source control and logs.
