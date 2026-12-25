AUX Feed 1.0.0.0
Farming Simulator 25 single-player mod

INSTALL
Copy FS25_AuxFeed.zip into your FarmingSimulator2025/mods folder and enable
AUX Feed for your save. Leave the ZIP intact.

BUY OR RETROFIT
Open a compatible base-game tipper in the shop or workshop. On convertible
trailers such as the Farmtech EDK 650 and Salek ANS 1900, choose a bulk tipper
body first. Set AUX Feed to Installed. The option appears with every body
preset, but the daily tip side only works on a bulk tipper body.
The upgrade costs 500 plus 5% of the base catalog price, rounded to the
nearest 250 in game money. The workshop remembers purchased configurations.

USE
1. Load a material accepted by the intended building.
2. Position the outlet you want to use over the normal unload trigger.
3. Cycle the existing tip-side control to AUX Feed (Daily), then unhitch.
4. Check the one-time arming message. Reposition if it reports no valid tip point.
5. At 06:00 the trailer tops up that receiver if it has at least 10 L of room.
   If sleep skips 06:00, the check occurs when play resumes past that time.

When you unhitch, AUX Feed checks outlets in the trailer's normal tip-side
order and uses the first one that reaches a compatible trigger. Side outlets
work too. On the Lode King Distinction Triple Hopper, the order is front,
middle, then rear. To use the middle or rear hopper, keep the earlier outlets
clear of the trigger. At refill time, AUX Feed checks the same outlet, even
if the hopper runs empty. Hitch up and park again to choose another outlet.
If no outlet was found when you unhitched, AUX Feed looks again at refill time.

AUX Feed uses the normal rear outlet while hitched, for manual unloading and
AutoDrive. Unhitching with AUX Feed selected arms daily feeding.

A full receiver is quiet. A misplaced trailer contributes to one warning per
farm per morning, for up to five mornings per unresolved trailer. Its status
stays visible in vehicle info. Hitching pauses feeding and warnings. To move
the feeder to another unload point, hitch it and unhitch at the new location.

AUX Feed supports compatible base-game bulk tippers and standard unload
triggers in single-player.

DEVELOPMENT
From the source repository root, run luajit tests/daily_feeder.lua.
The unit tests use simulated game callbacks and need no FS25 installation.
