# vizi.OG for iPhone

Control a VIZIO SB3851-D0 over local Wi-Fi. The SwiftUI interface and Rust soundbar client run on the iPhone. The [Mac app](../README.md) can be closed. Each device keeps a separate pairing and preset library.

**Version 1.0 · Build 2 · iPhone · iOS 17 or later**

This is a source release. It includes the Xcode project and an offline preview. The current build has passed simulator tests. Physical pairing, Wi-Fi setup and playback still need testing on a real iPhone and SB3851-D0. Other models are blocked by the client.

<p>
<img src="Guide/Remote.png" width="245" alt="Cinema in the iPhone remote with a live speaker map">
<img src="Guide/Tune.png" width="245" alt="Center, subwoofer, rear and balance controls">
<img src="Guide/TuneFull.png" width="245" alt="Full-screen Tune panel with volume buttons and all listening modes">
</p>

## Try it without hardware

On the first screen, tap **Preview offline**. Pick Cinema, tap the subwoofer and drag its slider. Try changing rear balance or comparing Clear voice with Late night. Swipe up over **Tune** to fill the screen. Swipe down at the top or use the chevron beside **Tune** to bring the room back. Tap a setting’s info button for listening tips. Tap the status at the top to open Connection and leave preview.

Preview changes stay off the soundbar. In a normal app launch, any presets you explicitly save in preview remain available when you connect. The Mac shortcut **Preview iPhone.command** starts a fresh, isolated demo in Simulator instead.

## Connect

1. Turn the bar on and join its home Wi-Fi on the iPhone. Tap **Connect a soundbar → Find my soundbar**. Allow Local Network access if prompted. If several devices answer, check the bar’s address in your router.
2. Stand within reach of the buttons on the bar. Choose **Start pairing**. At the beep, press **Volume Up** once on the bar itself and immediately confirm on the phone.
3. Start with a low volume. Try a single change while listening and check the result on the bar. To connect again, tap the status in the upper right.

**Changed routers or starting from scratch?** Choose **Set up Wi-Fi**. Follow the steps on screen to join the bar’s temporary network in iPhone Settings. Stay connected even if iOS reports no internet. Return to vizi.OG to pair, select or type the home Wi-Fi name, then confirm the change. Switch the iPhone back to home Wi-Fi and let the app verify the bar. If interrupted, reopen Connection and choose **Resume setup**. The app will never resend a Wi-Fi password automatically.

**No bar found?** Check power, Local Network access and whether the router isolates guest devices. Enter the bar’s local IPv4 address if discovery fails. A setup router address is only for the temporary network. Never post your address, passwords, serial number or pairing data in a public issue.

## Controls

- Tap a speaker in the room to jump to its controls. The glow follows your finger. Releasing the slider commits the change. Use plus and minus for precise steps.
- The volume slider has its own **−** and **+** buttons. Tap quickly to change several levels. Unmute the bar first.
- Tap the source in the room to change input. The eye hides speaker labels. Tap the speaker icon by the volume slider to mute.
- Built-in presets preserve volume, input, mute, rear balance and AV delay. The bookmark saves a new mix or updates a personal preset. Master volume is optional.
- The library compares presets with your current settings. Undo restores the previous tuning change while leaving master volume, input and mute alone.
- In **Connection → About & privacy**, read how the app handles local data and view acknowledgments. See the [privacy statement](Guide/Privacy.md).

### How volume works

The app uses 0–31 as its working scale based on [vizaio’s soundbar research](https://github.com/raman325/vizaio/blob/main/docs/protocol-notes.md#33-soundbar-ignores-the-menu_native-volume-write). Some soundbars ignore absolute settings changes. The app combines quick taps, then sends up to four [volume button presses](https://github.com/exiva/Vizio_SmartCast_API#send-remote-control-button-press) at a time. A larger move continues only after the bar reports the expected level. If the bar is muted or the reading differs, check the bar before trying again. The scale and behavior still need verification on the SB3851-D0.

## Build from source

Download the repository and open the `iOS` folder. Use a Mac with Xcode and the iOS platform installed. Tested with Xcode 26.2 and the iOS 26.2 simulator. Install stable Rust via [rustup](https://rustup.rs/) and add the targets for your Mac and phone. On Apple silicon, run the following from this folder.

~~~sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
open vizi.OG.xcodeproj
~~~

On Intel, use the x86_64-apple-ios simulator target. Select the **vizi.OG** scheme and press Run. The first build downloads the pinned Cargo dependencies. The project includes a pre-build step that links the Rust engine directly into the app. XcodeGen is only needed to regenerate the project after changing the source list or project.yml.

For a private phone test, select a development team under Signing & Capabilities. Choose a unique bundle ID if necessary. Use your iPhone as the run destination. See [Apple’s instructions for running on a device](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device). The project contains no signing identity, provisioning profile, team ID or saved pairing.

## Verification

Run the engine simulations and the Xcode test suite on an installed iOS simulator. Adjust the destination name if needed.

~~~sh
cargo test --locked --lib --manifest-path Engine/Cargo.toml
xcodebuild test -project vizi.OG.xcodeproj -scheme vizi.OG   -destination 'platform=iOS Simulator,name=iPhone 17' -parallel-testing-enabled NO
~~~

The tests isolate Keychain and preset data, simulate unavailable discovery and exercise the remote without operating a real bar. The simulator tests use Debug builds. Review [the device and release checklist](Guide/Release.md) before distributing. Regenerate bundled dependency notices with python3 Tools/notices.py after dependency changes.

## Acknowledgments

vizi.OG has its own Rust client. Thanks to the people who shared what they learned about SmartCast.

- [exiva’s SmartCast API guide](https://github.com/exiva/Vizio_SmartCast_API#pairing) explained pairing, authentication and how to change settings.
- [raman325’s vizaio protocol notes](https://github.com/raman325/vizaio/blob/main/docs/protocol-notes.md#32-soundbar-wi-fi-provisioning-over-softap-issue-40) documented when to use `ACTION` and the sequence of commands for joining Wi-Fi.
- [arthurlt](https://github.com/raman325/pyvizio/issues/4#issuecomment-377528342) and [ds8k](https://github.com/raman325/pyvizio/issues/4#issuecomment-382531227) shared a crucial pairing tip in **pyvizio**. When the tone starts, press **Volume Up** on the soundbar itself.
- [ConnorTroy’s smartcast](https://github.com/ConnorTroy/smartcast) helped us research how [other models](../Guide/Compatibility.md) report their available controls and adjustment ranges.

<sub>vizi.OG is an independent community project. It is unaffiliated with VIZIO.</sub>
