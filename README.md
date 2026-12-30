# Gearstead v1.0.0

Based on YunaGearOpt by Yunas - https://github.com/YunasXI/yunagearopt

Gearstead is a manual equipment picker for CatsEyeXI on VanaCore. Click a
role to equip a set once. Your gear stays on through attacks and spellcasts
until you change it.

![Compact job and set controls](docs/compact.png)

## Install

1. Download [Gearstead-1.0.0.zip](https://github.com/lord-daeloth/Gearstead/releases/download/v1.0.0/Gearstead-1.0.0.zip).
2. Extract it into `VanaCore/addons/vanacore/`. Check that the entry file is
   `VanaCore/addons/vanacore/gearstead/gearstead.lua`.
3. Run `/addon load gearstead` in game. Disable any active gear automation
   separately if it overrides your choices.

Use `/gsd` or `/gearstead` to toggle the addon windows. Add `gear` to either
command to toggle the equipment frame. Click the gear icon and then **?**
beside Done for in-game help.

## Quick controls

| Action | Result |
| --- | --- |
| Hover over a set button | See its role. The glow marks your default set. |
| Click the eye | Show or hide the equipment frame. |
| Click the top padlock | Toggle Main, Sub and Range together. |
| Click a frame slot | Search wearable items, then choose one to equip and lock. |
| **Ctrl+click** a slot | Toggle just that lock without changing equipment. |
| Hover over equipped gear | Read the stats and augments on that copy. |
| **Shift+hover** over equipped gear | Inspect its score, caps and priority in the last selected set. Select a set first. |

## Equipment frame

![Docked panel](docs/docked.png) ![Separate equipment frame](docs/frame.png)

Click the eye icon or use `/gsd gear` to toggle the live equipment window. Drag
the frame to move it. Hover over an equipped item to see its name, level,
stats and the augments on that specific copy.
Hold Shift while hovering to see the last set's score contribution, stat caps
and any priority rule for that piece.
Gearstead remembers whether the frame was open per character across reloads.
Enable Docked under Settings > Equipment frame to combine the job header,
equipment frame and set buttons in one movable window. The scale slider
resizes the entire panel. The eye icon hides the frame and returns to the
compact bar. Turn Docked off to move the frame and bar independently again.
Gearstead remembers the docked position separately.
Auto-hide top bar hides the docked header after three seconds away from the
panel. Hover over the panel to bring it back. Lock window positions prevents
dragging the main bar, the equipment frame and the docked panel. Settings
remains movable.
The frame updates when equipment changes, including changes outside Gearstead.
Each changed slot flashes once for 0.24 seconds.

Click a slot to browse and search wearable items from Inventory and Wardrobes.
Select a piece to equip it and lock that slot once the game confirms the item.
Selecting the current piece locks it immediately. A small padlock marks locked
slots. Use Settings to unlock them. Identical copies share a single entry
because the game's equip command selects by name.

In Settings, Background and Border each default to Auto. The background
follows your race and gender, and the border follows your main job. Choose
either override independently. Scale (%) sizes the frame and item icons
together from 25% to 200%, limited by the available screen space.
Under Appearance, choosing a palette sets Background tint to the palette's
secondary color. You can adjust all three colors independently afterward.
Gearstead saves those choices and each window's
position separately per character.

## Appearance

Drag the header to move the window. The main view shows your jobs and
all four set buttons.
Click the gear icon to open a separate Settings window with the craft
selector, slot locks and Appearance. Click Done or the gear icon to close
Settings. Choose a preset or mix two accents under Appearance. Gearstead
saves the palette and Settings window position per character.

Hover over a set button for its name. The first button has an accent glow
and the last selected set uses the highlighted artwork. The Crafting button
uses the saved craft from Settings.

Each set click scans Inventory and Wardrobes 1–8 and sends individual
`/equip` commands. The game can reject requests or choose a different copy
of an identically named item.
Slots without a selection keep their current equipment.

Gearstead echoes a single ++Equipped++ list of confirmed changes in chat.
It also reports when the selected set is already equipped or a swap fails.
Partial swaps list unconfirmed slots after the confirmation timeout.
Toggle Echo messages in Settings to control this feedback per character.

## Slot locks

Main, Sub and Range start locked to protect TP. The padlock beside Settings
toggles all three weapons, just like the weapon button in Settings. If any
of the three is unlocked, clicking the padlock locks all three.
Ctrl+click a slot on the frame to toggle its lock without opening the picker.
Click a slot's padlock or label in Settings to toggle any of the 16 slots individually,
including Ammo. A lock keeps the current piece or empty slot across every
button, including Crafting. Gearstead saves these choices per character.
Changing a lock sends no equip commands.

## Set selection

Equip Best uses the role shown in the tooltip. Melee jobs default to offense,
PLD and RUN to hybrid defense, and support and ranged jobs to a job-specific
role. The other buttons offer combat, defense or a specialty based on your
jobs. NIN gets Combat, Tank and Ninjutsu.

Choose your craft in the dropdown and click Crafting. The choice is saved
per character and defaults to Cooking. Fishing selects skill gear. Choose
your rod and bait separately.

The optimizer adapts YunaGearOpt 1.1.104's stat, augment, set bonus, cap and
preferred item rules. It checks job, level and race when choosing equipment.
Prioritize curated gear is enabled by default. Gearstead fills eligible,
unlocked slots with explicit preferences first, then curated Best in Slot
items. It scores the remaining slots normally. Turn this option off to
give curated items 3 points and explicit preferences 5 points instead.
A piece on both lists earns 5 points total. These bonuses apply once per
piece, after stat caps, and stronger alternatives can still win.
It uses the main job for eligibility and considers subjob traits and roles.
Combat and Tank score base damage and damage per second alongside gear
bonuses. Gearstead compares main-hand and offhand pairs, including shields,
grips and dual wield. Spell sets use the relevant bonuses. Combat can select
an unlocked ranged weapon or throwing item. Bows and guns respect equipped
ammunition. Ninja sets prefer shuriken in Ammo, with Yoru Shuriken first
when curated priority is on. Otherwise damage and delay help rank the choices.
Lock Ammo to keep a specific item. A weapon change can reset TP.
Gearstead sends a weapon request only when the set has a positive score for it.
For weapon pairs, Gearstead waits for the selected item to appear in Main
before requesting Sub. If Main is still unconfirmed after four seconds,
Gearstead skips Sub. A new selection, job change or zone change cancels
the pending request.

## Credits

Yunas developed YunaGearOpt's equipment optimizer and the gear data that
Gearstead uses. Gearstead includes five complete files from YunaGearOpt
1.1.104 (`augments.lua`, `bis.lua`, `data.lua`, `server_stats.lua` and
`stats.lua`). These files retain their original contributor and data credits.

Gearstead contributors adapted YunaGearOpt for manual equipment selection
on VanaCore. The latest changes to the adapted files are dated below.

- **2026-12-29** — `optimizer.lua` adapts inventory scanning, stat parsing,
  scoring and gear selection from `core.lua` for Gearstead's roles and locks.
- **2026-12-26** — `vanacore.lua` adapts the inventory, item and resource
  access code from `yunagearopt.lua` for VanaCore.

Gearstead's `theme.lua` adapts Daeloth's TravelPlanner ImGui skin.

Distributed under GPLv3 with the attribution term in NOTICE. See LICENSE.
