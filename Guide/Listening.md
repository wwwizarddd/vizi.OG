# Listening with vizi.OG

[Back to vizi.OG](../README.md) · [Starter presets](#starter-presets) · [Personal presets](#personal-presets) · [Shortcuts](#shortcuts)

Sit where you usually listen and play a scene you know well. Start at a comfortable volume. If dialogue gets buried under the soundtrack, try **Clear voice**. Replay the same scene and adjust **Center** one step at a time. Press **⌘Z** to hear the previous setting again.

To explore without changing the soundbar, click the gear and choose **Preview offline**. You can try the controls and watch the room change. **Leave preview** discards the temporary settings. Any presets you save, update or delete during preview stay changed on this Mac.

## Tune the room

Click **Center**, **Subwoofer**, **Rear L** or **Rear R** in the room to open that speaker’s controls. The rings illustrate your settings. They don’t measure the sound in your room. Click the eye to hide or show the controls.

Drag a slider to preview its value on screen. Release it to send one adjustment to the bar. Double-click a setting’s name under **Sound controls** to return it to zero. The first six controls run from −12 to +12 in soundbar steps.

| Control | What to listen for |
| --- | --- |
| Bass | Raise it for warmer low notes. Lower it if voices sound boomy. |
| Treble | Raise it for more detail in speech and strings. Lower it if “s” sounds feel sharp. |
| Center | Raise it to help dialogue stand out. |
| Subwoofer | Lower it if deep rumbles overpower the scene. |
| Rear level | Adjust both rear speakers together. Try a scene with rain or crowd noise. |
| Rear balance | Move toward the quieter side. Click **Center** below the balance slider in either rear speaker’s controls to even them out again. |
| AV delay | Watch a close-up of someone talking. If you hear words first, increase the delay. If you see lips move first, decrease it. The range is 0–8, with no added delay at zero. |

### EQ and sound modes

**EQ** means equalization. Choose **Movie** for films or **Music** for songs. **Surround sound** turns the rear speakers on or off. With Music EQ and surround off, the bar plays stereo through the left and right channels plus the subwoofer. The center and rear speakers go quiet.

**TruVolume** smooths loudness changes between scenes, shows and ads. **Night mode** reduces low bass. Try both together if action scenes wake someone nearby.

Click ⓘ beside a mode or AV delay for tips, or the question mark beside **Sound controls** for the complete list. VIZIO describes these modes in the [SB3851-D0 Quick Start Guide, page 25](https://cdn.vizio.com/documents/sb3851d0/qsg-sb3851d0.pdf#page=25).

## Volume and input

Use **−** or **+** below the room to change volume one step at a time. Click the speaker icon to mute or unmute. Both apps use a working scale of 0–31. Unmute before changing volume. Check the target before confirming a large increase.

Fast taps change the target immediately. The app sends up to four volume button presses at a time, then checks the level before continuing. If the bar reports a different level, check the room before trying again. The [hardware reports behind this approach](https://github.com/raman325/vizaio/blob/main/docs/protocol-notes.md#33-soundbar-ignores-the-menu_native-volume-write) cover related models. The physical maximum on the SB3851-D0 remains unverified.

Click the current input to switch sources. The menu lists available inputs from the bar, which can include AUX, Digital, Optical, HDMI, HDMI-ARC, Bluetooth, USB and CAST. To connect a new player, choose **Pair Bluetooth device…**, confirm **Start pairing**, then select the bar in the player’s Bluetooth settings. Pairing can interrupt playback.

## Starter presets

**Click a tile to apply it immediately.** To compare first, right-click a tile and choose **Compare with current sound…**, or open **Library**. Orange values show what will change. **Keep** means the current setting stays in place. Click **Apply preset** when you’re ready.

All five starters preserve volume, mute, input, rear balance and AV delay. The table shows each speaker adjustment in soundbar steps. Modes omitted from the last column are off.

| Preset | EQ | Bass | Treble | Center | Sub | Rear | Modes on |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Balanced | Movie | 0 | 0 | 0 | 0 | 0 | Surround |
| Cinema | Movie | +1 | +1 | +2 | +2 | +3 | Surround |
| Clear voice | Movie | −2 | +2 | +4 | −2 | −2 | Surround, TruVolume |
| Music | Music | +2 | +1 | 0 | +1 | 0 | None |
| Late night | Movie | −3 | 0 | +3 | −5 | −3 | Surround, TruVolume, Night mode |

**Reset** applies Balanced and sets rear balance and AV delay to zero. It preserves your volume, mute, input, pairing, Wi-Fi and saved presets.

**Undo** restores the previous sound adjustment, including changes from a preset or Reset. It leaves master volume, mute and input alone. It can’t recover a deleted or overwritten preset.

## Personal presets

1. **Save a mix.** Click **Save current**, give it a name and choose **Save**. Your mix includes levels, rear balance, AV delay, EQ and modes. **Include volume** is optional. Mute and input always stay independent.
2. **Use it again.** Choose the name in **My presets**. If the saved volume differs, choose **Keep current volume** or confirm the saved level. In **Library**, restoring volume requires checking **Set volume to** before applying.
3. **Fine-tune it.** Adjust the sound, then click **Update preset**. Check the preset name, compare **Saved** with **Current**, and review **Include current volume**. Click **Update preset** again to replace the local copy. This sends no changes to the bar. To keep both versions, choose **Save current** with a new name.

In **Library**, select a personal preset and choose **Update…**, the pencil to rename it, or the trash button to delete it. Starter presets stay unchanged. If you used the original browser controller on this Mac, **Import browser profiles** adds compatible profiles with new names and skips duplicates.

## Shortcuts

| Keys | Action |
| --- | --- |
| ← or → | Move a focused slider one step |
| ⌘↑ or ⌘↓ | Raise or lower master volume one step |
| ⇧⌘M | Mute or unmute |
| ⌘Z | Undo a sound adjustment |
| ⌘S | Save the current mix |
| ⌘R | Read the latest settings from the soundbar |
| ⌘, | Open Connection and Wi-Fi setup |

For quick access while watching a movie, minimize the window and click the two-speaker icon in the Mac menu bar. The remote has volume, mute and presets. Choose **View → Show menu bar remote** to show or hide it. Closing the main window quits vizi.OG.
