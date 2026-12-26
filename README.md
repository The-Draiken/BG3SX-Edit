# BG3SX (modified version)

An unofficial, modified version of **BG3SX 2.0.2**, the Baldur's Gate 3 sex framework by **Lune, Skiz and Satan**.

It keeps everything the original does and adds an optional cum effect after scenes, 51 extra penis options, and fixes for scenes that start misaligned or get stuck. This page lists every difference from the original.

> **Adults only.** This mod contains explicit sexual content.

## At a glance

| | Original 2.0.2 | This version |
|---|---|---|
| Cum effect after scenes | No | Optional, with two looks |
| "Huge Erect" penis options | No | 51, across four races |
| Lining characters up at scene start | Placed once | Placed, checked, and corrected if they're off |
| A scene that fails to start | Its characters can stay stuck "in a scene" | The scene is discarded and its characters are released |
| Talking during scenes | Dialogue and voice lines blocked | Not blocked |
| Animations, sounds, scene controls | – | Unchanged |

## New features

### Cum effect after scenes (experimental)

When a sex scene involving a penis ends, every partner without one is left covered in cum. **It's off by default.** Turn it on in Mod Configuration Menu → BG3SX → Settings → Cum Effect.

- **Two looks:** Normal or Drenched.
- **One character at a time:** it's designed to change only the covered character, so everyone else keeps their normal dirt, sweat and blood.
- **Three ways to clean up:**
  - Use the reusable **Cum Towel**, which is added to your inventory the first time someone gets covered.
  - Click **Clean** next to a character's name in the settings.
  - Click **Clean Everyone**.

While a character is covered, their own skin dirt and sweat take on the cum look, and dirt on their hair and clothes is hidden. Cleaning them also removes any dirt and sweat they already had.

**Known limit:** photo mode may not show the effect correctly.

### 51 extra penis options

The models from *Huge Erect Penises (New Variant Penis)* are built in. That mod replaces the game's own models. Here they're separate choices that sit next to the original ones in the genital list, so nothing is overwritten.

| Race | Female | Strong female | Male | Strong male |
|---|---|---|---|---|
| Human | 5 | 4 | 5 | 5 |
| Tiefling | 5 | 4 | 4 | 5 |
| Half-Orc | 4 | – | 4 | – |
| Githyanki | 4 | – | 2 | – |

They come in two shapes (B and C) with regular, bushy or no pubic hair. Not every combination exists for every body. Other races keep the original options.

## Fixes

- **Characters line up more reliably.** The original places everyone once, shortly after the scene starts, and they stay offset if that doesn't take. This version checks that they arrived and tries up to four times. It stops as soon as you move or rotate the scene, so it won't undo your changes.
- **Failed scenes no longer block new ones.** In the original, an error while a scene is starting can leave its characters marked as "in a scene", so they can't start another. Here the scene is removed, the characters are released, and the error is written to the Script Extender console.
- **Characters can talk during scenes.** The dialogue and voice-line blocks are gone from the scene status, and any leftover ones are cleared when a scene ends.
- **Props face the right way** by using the same direction as the characters.
- **Fewer script errors:**
  - Genitals with missing data are skipped when lists are built.
  - A character with no matching genital gets a default one.
  - Changing a scene while its control panel isn't open no longer causes an error.

## What hasn't changed

The animations, sounds, spells, whitelist and scene controls are the same as in 2.0.2. The mod ID, existing functions and mod events are also the same, so addons made for BG3SX 2.0.2 should keep working.

## Requirements

Same as the original:

- [Script Extender](https://github.com/Norbyte/bg3se), version 29 or newer
- BG3AF
- Mod Configuration Menu

## Installing

This **replaces** the original BG3SX. Both use the same mod ID, so don't install them together.

1. Remove the original BG3SX from your mod manager.
2. Install this version in the same place in your load order.
3. Turn off the standalone *CumFace*, *CumFace Drenched* and *Huge Erect Penises* mods if you use them. They change the game's own files for everyone.

This repository contains the unpacked mod files. To use them in the game, pack this folder into a `.pak` with a tool such as BG3 Modder's Multitool.

**Going back to the original?** First clean any covered characters and switch anyone using a "Huge Erect" option to a different one. The original doesn't have those, so save the game before you swap.

## Reporting problems

Please report problems with this version here. The BG3SX team doesn't support modified versions, so don't send them bugs you found in this one.

## Credits

- **BG3SX by Skiz, Satan and Lune.** The framework and nearly all of the code are their work.
- **CumFace and CumFace Drenched by Sindae.** The cum textures, and the method the effect is based on.
- **Huge Erect Penises (New Variant Penis)**, Nexus Mods #14217. The extra penis models.

## License

BG3SX is copyright © 2024-2026 BG3SX Development Team, all rights reserved. See [LICENSE.md](LICENSE.md) for the full terms. The official version is on Nexus Mods.
