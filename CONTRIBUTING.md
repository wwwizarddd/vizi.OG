[← vizi.OG](README.md) · [Model research](Guide/Compatibility.md)

# Help another soundbar owner

If you’ve ever changed routers and lost a perfectly good soundbar in the process, you know why this project exists. A brief note about your model or a confusing step in setup can help someone else get connected.

## Share a model report

1. Look for the model number on the back or underside of your soundbar. Type the full model, including its suffix. Keep the serial number and any photo of the label private.
2. Search **Issues** for your model. Add to an existing report or choose **Issues → New issue → Soundbar model report**.
3. Tell us which features you’ve actually used, which app you tried and whether you’d like to help test in the future. Firmware is useful if you already know it.

**Own a different model?** vizi.OG currently stops at the model check. You can report your model without installing anything. Please keep your working pairing and Wi-Fi setup intact.

**Own an SB3851-D0?** A report that something worked helps too. For example, “The Mac found the bar on Ethernet, the physical button confirmed pairing and the input name matched my TV.” Only share steps you tried yourself.

## Report a problem

Choose **Issues → New issue → Bug report**. Include the app version, macOS or iOS version, what you did, what you expected and what happened. For connection problems, the last screen you reached is especially helpful. Try [the setup guide](Guide/Connection.md) first.

**GitHub issues are public.** Leave out IP and MAC addresses, Wi-Fi names, passwords, serial numbers, account details and pairing tokens. Never attach `Device.json`, `Presets.json`, raw device responses, full logs or photos of a device label. Describe what you saw in your own words.

## Contribute code or documentation

You can improve the [connection guide](Guide/Connection.md), clarify a setting in the [listening guide](Guide/Listening.md) or add a test that reproduces a bug. For a new model, start with [the compatibility notes](Guide/Compatibility.md#what-it-takes-to-add-a-model) and discuss the evidence in a model report.

- Read [the build instructions](README.md#install). Run `./test.sh` from the root on a Mac. For iPhone changes, follow the [iPhone test instructions](iOS/README.md#verification). The tests use isolated storage and simulated responses. A physical soundbar is optional.
- Keep test data fictional. Use small, hand-written examples in [the Rust simulations](Engine/src/simulations.rs) or [the Swift tests](Tests/). Keep captured network traffic private.
- The Mac and iPhone build from separate Swift and Rust sources. When changing the protocol, check both `Engine/` and `iOS/Engine/`. Keep Apple signing identities, local Xcode projects and provisioning files private.
- Preserve device identity checks, volume confirmation and the ability to preview offline. Document which features each model supports and avoid sending settings for channels it doesn’t have.
- Open a focused pull request. Describe the change, what you tested in simulation, what you tried on hardware and what still needs confirmation. For visual changes, use offline preview with an empty preset library.
