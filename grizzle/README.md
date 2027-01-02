# Grizzle Addon

Client-side addon for AzerothCore custom features.

## Features

### Bright Campfire Tooltip Override
Corrects the cast time and cooldown displayed in the tooltip for the Bright Campfire spell (ID: 25085) to match the server-side values:
- Cast time: 5 seconds (instead of 10 seconds)
- Cooldown: 15 minutes (instead of 5 minutes)

### Biting Cold Warning Tooltip
Overrides the tooltip for the Biting Cold warning spell (ID: 38639) to clearly convey that:
- You are growing cold
- If you don't find warmth soon, you will suffer from Penetrating Cold
- Penetrating Cold slows attack speed, casting speed, and cooldown recovery

This helps players understand that the warning is building up to a more severe debuff with actual gameplay consequences.

### Quieter combat log
Drenched, Snowbound and Sandblasted come and go on every mob in rain, snow or sandstorms. The
combat log only reports them on players.

### No town tracking
The minimap tracking menu only lists tracking spells the character knows (Find Herbs, Find
Minerals, Hunter tracks). Banker, mailbox, trainers, flight master and the other town entries are
removed and switched off at login: find them in the world or ask a guard. The button is hidden
while a character knows no tracking spell.

### No minimap, no map arrows, a compass (travel.lua)
The minimap and the zone map (Shift-M) are gone, and the world map shows no arrow (or opening ping) for you or your
party: you find your way by looking at the world. The day/night and calendar button, the clock,
the mail indicator and the PvP queue button move to the top right corner. A small compass at the
top of the screen shows which way you face, and a faint glow on it points toward the other half of
your Twinned Bindstone (GRZ_BIND from the server). While you have Lost Bearings (90067, after lightning strikes you)
it shows only static, as it does for 3 s when an enemy's lightning spell hits you. The Dungeon Finder button is hidden (it's off on the
server).

### Hidden creature levels (levels.lua)
Creatures' level numbers are gone from the target and focus frames, tooltips and nameplates. Their danger color
stays: a thin ring round the target's portrait, a dot on nameplates, and the tooltip's level line in that color.
Creatures 10 or more levels above you (or bosses) keep the skull, on the frame, nameplate and tooltip. Players
and their pets keep their numbers.

### The wagon driver's map (wagon.lua)
Hiring a wagon opens a map in place of the driver's gossip list: point at a town to see the way, its price and the time,
click to hire. It also gives the camera a sensible distance for a character's first ride on a vehicle.

## Installation

1. Copy the `grizzle` folder (containing `grizzle.toc` and `grizzle.lua`) to your World of Warcraft `Interface/AddOns/` directory.

   Example path:
   ```
   World of Warcraft/Interface/AddOns/grizzle/grizzle.toc
   World of Warcraft/Interface/AddOns/grizzle/grizzle.lua
   ```

2. Restart World of Warcraft or type `/reload` in-game.

3. The addon will automatically load and override tooltips when you hover over the affected spells.

## Configuration

To change the displayed values, edit `grizzle.lua` and modify these constants at the top:

```lua
-- Spell IDs (update if you change them in worldserver.conf)
local CAMPFIRE_SPELL_ID = 25085;
local WARNING_SPELL_ID = 38639;
local COLD_SPELL_ID = 68510;
local WARMTH_SPELL_ID = 7358;

-- Campfire values
local CAMPFIRE_CAST_TIME = 5;     -- Cast time in seconds
local CAMPFIRE_COOLDOWN = 15;      -- Cooldown in minutes
```

Make sure these values match your server configuration in `worldserver.conf`:
- `ColdSystem.CampfireSpellId`
- `ColdSystem.WarningSpellId`
- `ColdSystem.CampfireCastTime` (in milliseconds, divide by 1000 for seconds)
- `ColdSystem.CampfireCooldown` (in milliseconds, divide by 60000 for minutes)

## Customizing Tooltip Text

To change the Biting Cold warning message, edit the `ModifyWarningTooltip()` function in `grizzle.lua`:

```lua
leftText:SetText("Your custom warning message here.");
```

## Notes

- This addon only modifies the **display** of tooltips. The actual server-side behavior is controlled by the AzerothCore configuration.
- The tooltip override works for:
  - Spell tooltips (hovering over spells)
  - Spell links in chat
  - Spellbook entries
  - Action bar tooltips
- If you change spell IDs in `worldserver.conf`, remember to update them in `grizzle.lua` as well.


### Vendetta bar (knacks.lua)
While a Warrior draws Vendetta (doc/grizzle/warrior.md), a cast-bar-style bar fills over the draw, with a gold
band where the strike peaks.

### Shrink's and Arcane Raven's camera (shrink.lua)
While the Mage's Shrink (doc/grizzle/mage.md) is on you, the camera sits 5 yards closer; while you steer an Arcane Raven
(doc/grizzle/arcane-raven.md), 3.5 yards.

### Crafting Material tag (reagents.lua)
Items that a profession recipe uses get a light blue "Crafting Material" line in their tooltip, as in later
expansions, except things made for using: potions, bandages, and finished food and drink. The list is generated by
apps/grizzle/reagents.py when the client patch is built.
