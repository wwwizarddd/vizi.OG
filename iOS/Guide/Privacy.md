# Privacy in vizi.OG for iPhone

vizi.OG is an independent local remote for the VIZIO SB3851-D0. It works without an account. The developer operates no relay server and receives no analytics, advertising identifiers, listening history, network details or settings from the app.

**Finding and using the bar.** The iPhone uses local discovery and direct connections to the soundbar. It checks the model and device identity. The app uses a random local pairing identifier. At first pairing, make sure you are on a trusted network and confirm only the physical bar you intend to control.

**Joining home Wi-Fi.** After you confirm a network change, the app sends the Wi-Fi name and password directly to the paired bar. The app does not save that name or password. The soundbar must remember the network to reconnect. Removing a pairing in this app leaves the soundbar’s own Wi-Fi configuration intact.

**What stays on your phone.** The app stores the connection address, device identifier and pairing token in a device-only Keychain item. If setup is interrupted, it keeps a separate Keychain item with the information needed to resume. You can discard unfinished setup or forget the paired bar in Connection. The random client ID is stored in a protected file excluded from backup. Personal presets live in the app’s protected storage, may be included in device backups and can be deleted from the preset library. Offline preview does not send changes to a soundbar.

**Your choices.** You can withdraw Local Network permission in Settings. Preview remains available. If you contact the project through [GitHub Issues](https://github.com/wwwizarddd/vizi.OG/issues), your post may be public. Never share network names, passwords, IP addresses, serial numbers, pairing tokens or private logs.
