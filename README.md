<div align="center">
  <img src="Guide/AppIcon.png" width="88" alt="">
  <h1>vizi.OG</h1>
  <p><strong>Your soundbar still works. Your software should too.</strong><br>
  Native remotes for Mac and iPhone.<br>Built for the <strong>SB3851-D0</strong>. No account, cloud service or browser required.</p>
  <p><a href="#install">Download for Mac</a> &nbsp; · &nbsp; <a href="#iphone">Build for iPhone</a> &nbsp; · &nbsp; <a href="#install-with-ai">Install with AI</a> &nbsp; · &nbsp; <a href="Guide/Connection.md">Wi-Fi setup</a> &nbsp; · &nbsp; <a href="Guide/Listening.md">Sound guide</a> &nbsp; · &nbsp; <a href="#other-models">Other models</a></p>
</div>

![vizi.OG in offline preview. Cinema is selected, with live levels above the center channel, subwoofer and rear speakers.](Guide/vizi.OG.png)

I built this after bouncing between my soundbar’s temporary Wi-Fi and my home network just to get it connected again. The bar still sounded great. I wanted the next person to be able to keep the instructions open, finish setup offline and get back to the movie.

## Install

**[Download vizi.OG 1.2.1 for Mac](https://github.com/wwwizarddd/vizi.OG/releases/download/v1.2.1-beta.1/vizi.OG-1.2.1-macOS-arm64-test.zip)** · [Prerelease notes and checksums](https://github.com/wwwizarddd/vizi.OG/releases/tag/v1.2.1-beta.1)

**What changed**

Fast volume taps now add up to a single target. For bigger changes the app checks the level on the bar before sending the next group of button presses. This behavior has been tested in simulation. [Independent hardware reports are welcome.](CONTRIBUTING.md#report-a-problem)

The test build requires **Apple silicon** and **macOS 14 or later**. Check the model label on your bar for **SB3851-D0** before pairing. [Have a different model?](#other-models)

Unzip the download and move **vizi.OG.app** to **Applications**. The app is locally signed and has no Apple notarization. macOS may block it. Follow [Apple’s guidance for opening Mac apps safely](https://support.apple.com/en-us/102445) or build from source below. Keep your system protections on.

### Build on your Mac

Install a recent Xcode with Swift 6 and [Rust with Cargo](https://www.rust-lang.org/tools/install). Open Xcode once to finish setup. Choose **Code → Download ZIP** on GitHub, unzip it, and open Terminal in the folder containing `build.sh`. The first build may need internet access to fetch dependencies.

```sh
./test.sh
env -u VIZIOG_OUTPUT ./build.sh
open "vizi.OG.app"
```

To keep the app, quit it and drag **vizi.OG.app** into **Applications**. It runs on its own once built.

### Install with AI

Send the link to this repository and the prompt below to a coding assistant that can work on your Mac.

```text
Help me install vizi.OG from the GitHub link I shared.
Check my Mac, available tools and the README. Use a fresh folder.
Review build.sh and test.sh before running them. Ask me before
installing dependencies or replacing any files.

Run ./test.sh and then env -u VIZIOG_OUTPUT ./build.sh.
If both pass, verify the app and show me where to find it.
Walk me through Preview offline and the connection guide.
Leave permissions, pairing and Wi-Fi changes to me.
Keep macOS security on. Never request my password or pairing files.
```

## iPhone

<p align="center">
  <img src="iOS/Guide/Remote.png" width="29%" alt="Cinema preset selected on the iPhone remote">
  &nbsp;
  <img src="iOS/Guide/Tune.png" width="29%" alt="Compact speaker controls below the room">
  &nbsp;
  <img src="iOS/Guide/TuneFull.png" width="29%" alt="Expanded tuning controls with volume, EQ and listening modes">
</p>

**[Build the iPhone app](iOS/README.md#build-from-source)** · [Wi-Fi setup](iOS/README.md#connect) · [Privacy](iOS/Guide/Privacy.md)

The iPhone app is available as **source code for iOS 17 or later**. You’ll need a Mac with Xcode and Rust to build it. Once installed, it connects directly to your soundbar. You can put the Mac to sleep. Each device keeps its own pairing and presets.

Tap a speaker to adjust it. Swipe up on **Tune** to see the full set of controls, then swipe down from the top to bring the room back. The volume buttons stay within reach in both views.

## First listen

Choose **Preview offline** to try the controls before connecting. Pick **Cinema**, drag **Center** and watch the number above the soundbar. On a connected bar, releasing the slider sends one change. Press **⌘Z** to undo it.

| What you want to do | Where to start |
| --- | --- |
| Connect a bar already on your network | [Find my soundbar](Guide/Connection.md#already-on-wi-fi) |
| Set up Wi-Fi for the first time or after a router change | [Join the bar’s temporary network](Guide/Connection.md#new-router-or-first-setup) |
| Get past an empty search | [No soundbar found](Guide/Connection.md#no-soundbar-found) |
| Hear dialogue more clearly or watch late at night | [Compare the five presets](Guide/Listening.md#starter-presets) |
| Keep a mix you like | [Save and update personal presets](Guide/Listening.md#personal-presets) |

## Other models

**Only the SB3851-D0 is enabled in this build.** Discovery and reading settings have been checked on hardware. We’d love independent reports on pairing, Wi-Fi setup and sound adjustments.

Have an **SB3651-E6**, an **SB4551-D5** or another SmartCast soundbar? [Tell us which model you have](CONTRIBUTING.md#share-a-model-report). You can help without installing anything or resetting your bar. See [which models look promising and why](Guide/Compatibility.md).

## Privacy and development

Both apps talk directly to the soundbar over your local network. Neither saves your Wi-Fi password. The Mac keeps pairing data in its local application folder. The iPhone keeps it in the device Keychain. Keep pairing data, settings files and personal network details out of public issues.

[Mac data and protocol](Engine/README.md) · [iPhone privacy](iOS/Guide/Privacy.md) · [Contribute or report a problem](CONTRIBUTING.md) · [Keyboard shortcuts](Guide/Listening.md#shortcuts)

## Acknowledgments

vizi.OG has its own Rust client. Thanks to the people who shared what they learned about SmartCast.

- [exiva’s SmartCast API guide](https://github.com/exiva/Vizio_SmartCast_API#pairing) explained pairing, authentication, settings and [remote key codes](https://github.com/exiva/Vizio_SmartCast_API#send-remote-control-button-press).
- [raman325’s vizaio protocol notes](https://github.com/raman325/vizaio/blob/main/docs/protocol-notes.md#32-soundbar-wi-fi-provisioning-over-softap-issue-40) documented when to use `ACTION` and the sequence of commands for joining Wi-Fi. Their [soundbar volume tests](https://github.com/raman325/vizaio/blob/main/docs/protocol-notes.md#33-soundbar-ignores-the-menu_native-volume-write) also informed our approach to changing volume.
- [arthurlt](https://github.com/raman325/pyvizio/issues/4#issuecomment-377528342) and [ds8k](https://github.com/raman325/pyvizio/issues/4#issuecomment-382531227) shared a crucial pairing tip in **pyvizio**. When the tone starts, press **Volume Up** on the soundbar itself.
- [ConnorTroy’s smartcast](https://github.com/ConnorTroy/smartcast) helped us research how [other models](Guide/Compatibility.md) report their available controls and adjustment ranges.

<sub>vizi.OG is an independent community project. It is unaffiliated with VIZIO.</sub>
