[← vizi.OG](../README.md) · [Share a model report](../CONTRIBUTING.md#share-a-model-report)

# Which soundbars work?

**The Mac and iPhone apps only connect to the SB3851-D0.** Each checks the model reported by the soundbar before asking for pairing or sending credentials. Preview offline works without a soundbar.

## What we know about the SB3851-D0

| Feature | Evidence so far |
| --- | --- |
| Find the soundbar and read its settings | Tested with a physical SB3851-D0 |
| Fresh start, offline preview, personal presets and Undo | Tested locally with isolated storage |
| Pairing, audio changes and moving to new Wi-Fi | Covered by simulated responses. Independent hardware reports welcome. |
| Master volume | Tested with simulated slow and incomplete responses. The 0–31 scale and four-key groups need verification on a physical SB3851-D0. |
| iPhone support | iOS 17 and later. Build 2 has passed simulator tests. Source and [Xcode instructions](../iOS/README.md) are available. |
| Mac support | Apple silicon build tested on macOS 26. The deployment target is macOS 14. Intel is untested. |

## Models worth investigating

These leads come from other SmartCast projects. **All models in this table are currently unsupported.** If you own one, a model report is useful even if you haven’t tried any software.

| Model | Why it’s interesting | What needs checking |
| --- | --- | --- |
| **SB3651-E6** | An [owner used pyvizio](https://github.com/raman325/pyvizio/issues/127) with this [5.1 system](https://www.vizio.com/en/news/2018/sep/vizio-smartcast-36-51-channel-sound-bar-system). | The [manual](https://cdn.vizio.com/documents/sb3651e6/qsg-sb3651e6.pdf#page=19) includes Direct EQ. Our presets currently expect Movie or Music. Check EQ options, level ranges and pairing first. |
| **SB4551-D5** | An owner reporting “SB4551D” shared an [audio menu](https://github.com/raman325/pyvizio/issues/62#issuecomment-581546614) containing all 13 audio settings our app reads. | The report omits the suffix. Confirm the exact [5.1 model](https://www.vizio.com/en/news/2016/oct/vizio-sb4551-d5-51-channel-soundbar-system-reviewed), firmware and available values. |
| **SB3831-D0** | A [hardware report](https://github.com/home-assistant/core/issues/193490) describes working input selection and limits on direct volume changes. | A [3.1 system](https://cdn.vizio.com/documents/sb3831d0/qsg-sb3831d0.pdf) needs a room view and presets without rear speakers. |
| **SB3821-D6** | An [owner describes pairing](https://github.com/raman325/pyvizio/issues/160) on the bar’s temporary network. | The [speaker layout](https://cdn.vizio.com/misc/QuickStartGuides/kb/sb3821d6qsg.pdf#page=40) lacks a separate center channel and rear speakers. Moving to home Wi-Fi needs its own test. |

## What it takes to add a model

A soundbar can respond to discovery and still use different commands for volume or Wi-Fi setup. A useful first milestone is reading the model and its available controls without changing the sound.

1. **Discover and identify.** [Mac discovery](../Sources/Discovery.swift) filters Bonjour names for SB3851 and port 9000. [iPhone discovery](../iOS/App/Discovery.swift) also considers renamed services. The [Rust helper](../Engine/src/main.rs) independently checks the exact name, device type and settings root. Keep identity checks in place when adding a model.
2. **Map the controls.** Compare readable settings and allowed values against [the current audio menu](../Engine/src/controls.rs). Both [the Swift snapshot](../Sources/Engine.swift) and the Rust reader expect a complete mix. An absent channel should disappear from the room, controls and presets.
3. **Verify changes separately.** Check one small, reversible adjustment with an owner and confirm the new value on readback. Some bars [reject direct volume changes above a threshold](https://github.com/home-assistant/core/issues/193490). Never test by turning volume up to its maximum.
4. **Track setup separately.** Confirm pairing, reconnection and Wi-Fi provisioning independently. Owners should be able to contribute without disturbing a working network or resetting their soundbar.

## Related work

[pyvizio’s speaker settings](https://github.com/raman325/pyvizio/blob/57b99211ee51d78e8dde8e04db58e4a88c9c392e/pyvizio/const.py#L130-L164) use familiar SmartCast paths and different volume assumptions. Its maintainers point new development to [vizaio](https://github.com/raman325/vizaio).

[ConnorTroy/smartcast](https://github.com/ConnorTroy/smartcast) shows how a Rust client can [read the settings root](https://github.com/ConnorTroy/smartcast/blob/bba19c3dc0c31dd4d30f595e4b40d2fc344f1035/src/device/mod.rs#L128-L136) and [look up slider limits](https://github.com/ConnorTroy/smartcast/blob/bba19c3dc0c31dd4d30f595e4b40d2fc344f1035/src/device/settings.rs#L471-L480). Its [soundbar test uses a simulator](https://github.com/ConnorTroy/smartcast/blob/bba19c3dc0c31dd4d30f595e4b40d2fc344f1035/tests/dev_types.rs#L17-L28). vizi.OG ships its own Rust helper.
