# iPhone release checklist

**Development status**

Build 2 is available here as source. It has no App Store or TestFlight download. The clean project intentionally leaves the Apple development team unset.

## On a real iPhone

Use the actual SB3851-D0 and keep the volume low. Have the hardware remote ready. Check each item before describing the phone version as tested on hardware.

- [ ] Run a signed build. Start offline preview without Local Network access. Verify Cinema, room controls, saved mixes and explanations.
- [ ] On home Wi-Fi, allow Local Network access and discover the bar. Try denying permission and restoring it in Settings. Check manual address entry if discovery is unavailable. Apple describes the physical-device behavior in [TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).
- [ ] Pair the phone using the physical Volume Up button. Verify that the existing Mac still works after pairing the phone.
- [ ] Quit the Mac app. Test mute, a one-step volume change, source selection, speaker trims, EQ, modes, presets and undo. Verify actual playback and readback, including changes from the original remote.
- [ ] Relaunch the iPhone app, lock and unlock, change the IP lease and confirm the correct bar reconnects. Verify that a different model or changed identity never receives the token.
- [ ] Only on a test network where changing the bar’s Wi-Fi is intended, test setup from its temporary network. Cover blank scan results, a wrong password, switching to Settings, a terminated app, resuming, discarding, and reconnecting to the home network. Never reset a working bar just to try this.
- [ ] Forget the pairing. Confirm the phone keeps presets and stops issuing commands. Check VoiceOver, larger text and a small screen.

## Before distribution

1. Confirm a unique bundle identifier and choose the intended Apple Developer team. Review what developer name will be public. Build a signed release archive and validate it in Xcode. The unsigned build is a compile check only.
2. Confirm rights to the name, app icon, room artwork and third-party notices. Describe only the verified model and disclose the project’s independence from VIZIO. Check [Apple’s App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) for current hardware access and review requirements.
3. Publish reviewed [privacy](Privacy.md) and support pages with working contact details and add their URLs in App Store Connect. Review the app privacy responses, required-reason APIs and Xcode privacy report against the final archive and linked libraries. See [Apple’s API reason documentation](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype).
4. Complete [Apple’s encryption questions](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) for the bundled Rust TLS implementation. No encryption exemption has been declared in the project.
5. Take screenshots in the requested device sizes and record an actual pairing and tuning session with personal information hidden. Invite a small TestFlight group first. Use [App Store Connect](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview) to track builds, feedback and review requirements. Address hardware issues before public release.

## Draft listing

**vizi.OG**

Local soundbar remote

Tune your VIZIO SB3851-D0 from your iPhone. Tap a speaker in the room to adjust its level. Start with a listening preset, bring voices forward, or soften the bass for a late movie. Save your mixes and switch back with a tap.

Already connected? Find the soundbar on your home Wi-Fi. Changed routers? Follow the setup steps right on your phone. No account or companion computer required.

Requires a VIZIO SB3851-D0 for live controls. Offline preview is available without hardware. This independent project is unaffiliated with VIZIO.

## Draft reviewer notes

On first launch, tap **Preview offline** to use the remote with simulated data. No login or network permission is needed for preview. Choose **Cinema**, tap the subwoofer, move the slider, then use the bookmark to save or update a preset. Open the library to compare the mix. Tap the status at the top to open Connection.

Actual sound, discovery, physical pairing, Bluetooth and joining Wi-Fi require the supported soundbar. The preview does not simulate successful pairing or change network settings. Provide the hardware demonstration and any equipment or resources requested by App Review separately.
