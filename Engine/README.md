[← vizi.OG](../README.md) · [Model compatibility](../Guide/Compatibility.md)

# Local data and the SmartCast helper

## What stays on this Mac

A fresh installation starts unpaired. The public app keeps its own files in `~/Library/Application Support/local.vizioclassic.mac/`. Reinstalling the app can reuse these files.

- `Device.json` holds the local address, device identity and pairing token. The token is stored in plain text. The app creates the directory with mode 0700 and saves files with mode 0600. Keep these files private.
- `Presets.json` contains your saved mixes. The five built-in presets ship with the app. Edits to your saved library persist even in offline preview.
- Wi-Fi setup sends the password directly to the paired soundbar. vizi.OG does not save the password.
- **Library → Import browser profiles** reads compatible mixes from `~/.vizio-control/profiles/` only when you ask. It never imports old credentials.

## How commands work

The Mac app starts one helper process per command. The helper reads a JSON object from standard input through EOF, writes one JSON reply to standard output, then exits. It never opens a listening port, writes configuration, or logs requests. Pairing replies contain the new credential, so keep them in the app’s private pipe.

## Build and test

Run these in the Engine directory. Cargo also supports `--offline` when the dependencies are cached.

```sh
cargo build --release --locked
cargo test --release --locked
cargo clippy --release --locked --all-targets -- -D warnings
```

Tests use in-memory SmartCast responses. They exercise the sequence of GET and PUT requests, partial failures, physical pairing, identity checks, and losing contact during Wi-Fi setup. They never change a real soundbar.

## Commands

Every request takes `op`, `ip` and optionally a previously saved `identifier`. Send `auth` on read, write, Bluetooth, scan and join commands. Every success returns `ok: true`, `model`, `name` and `identifier`.

| op | Extra request fields | Additional result fields |
|---|---|---|
| probe | | |
| read | | values, inputs |
| write | values containing only requested changes, plus the last confirmed volume in `volumeFrom` for a volume move | values, inputs after readback, optional `volumeProgress` |
| bluetooth | | |
| pairStart | | token, challenge |
| pairConfirm | token, challenge from pairStart | auth |
| scan | | networks |
| join | ssid, password | pending, address if confirmed |

On failure the reply contains `ok: false`, `code`, `error` and `partial`. A partial result means at least one setting change was attempted. Read the device again before making further edits. The helper never automatically retries a write.

## Device behavior

The helper connects directly to the bar over HTTPS on port 9000. Only private or link-local IPv4 addresses are accepted. HTTP redirects and proxies are disabled. The first connection trusts the soundbar certificate observed on that network. Start on a trusted local network. Every command checks the device model and pins the TLS certificate for all requests within the command. Sending the saved identifier on subsequent commands also checks the certificate and hardware serial before sending credentials. If the serial is unavailable during initial pairing, a `tls-` identifier checks just the certificate. A saved full identifier always requires both.

The SB3851-D0 static audio menu advertises Movie and Music EQ, AV delay 0–8 and channel adjustments −12 to +12. Its advertised master volume range conflicts with observed readings above 12. Both clients use 0–31 based on [reports for related soundbars](https://github.com/raman325/vizaio/blob/main/docs/protocol-notes.md#33-soundbar-ignores-the-menu_native-volume-write). The actual maximum on this model has not been verified.

The controller collects rapid steps into one target. For each volume request, the engine checks the current volume and mute state, sends at most four [remote keypresses](https://github.com/exiva/Vizio_SmartCast_API#send-remote-control-button-press) and checks for the expected change. Only a confirmed intermediate level returns `volumeProgress: true`. A newer target can replace the previous one between groups. Stale readings and mute stop the move. Never resend a failed batch without checking the actual level.

Other settings use the current menu’s HASHVAL just before the PUT. Modes and EQ are applied before trims. A change is confirmed only when a fresh read matches all requested values. Wi-Fi setup selects the access point before submitting the password. Losing contact after sending the password returns a pending result so the Mac can reconnect and verify the device.
