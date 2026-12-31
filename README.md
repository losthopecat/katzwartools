# KatzWarTools

Warrior trackers for OctoWoW and the 1.12 client, by losthopecat.

- **Swing timer:** main hand and off hand bars. Shows a queued Heroic Strike or Cleave, and handles extra attacks and parry haste. Works for both 2h and dw.
- **Time to live:** estimates when your target will die and when it will reach Execute range (20%).
- **Battle Shout:** time left on the buff, or a warning in combat when it is missing.
- **Sunder Armor:** stacks and time left on your target and on other mobs you or your group have sundered. Turned off in battlegrounds.

## Requirements

- [SuperWoW](https://github.com/balakethelock/SuperWoW)
- You need to be a warrior for it to work
- An English client, since some features read the combat log

## Install

1. Put this folder in `Interface\AddOns`. It must be named `katzwartools`. If you download zip, remove -main from foldername.
2. For the expiry sounds, the folder needs `shout.mp3` and `sunder.mp3`. Without them, those alerts are silent. Feel free to use your own sounds. 

## Use

Type `/wt` to open the options menu. To move the trackers, type `/wt unlock`, drag them, then `/wt lock`. While locked, they hide when not needed.

Settings are saved per character.

## Commands

Everything in the menu except the swing timer's Enabled checkbox also has a command. Type `/ttl`, `/bshout`, `/sunder` or `/wt help` to list them with their current values.

| Command | What it does |
| --- | --- |
| `/wt` | Open the options menu |
| `/wt lock`, `/wt unlock` | Lock or unlock all trackers |
| `/wt width 50-800`, `/wt height 6-60` | Swing bar size |
| `/wt extra on`, `off` | Extra attacks restart the main hand swing |
| `/wt parry on`, `off` | Parrying speeds up the next main hand swing |
| `/ttl on`, `off` | Time to live tracker |
| `/ttl alert 0-600` | Turn green at this many seconds left |
| `/bshout on`, `off` | Battle Shout tracker |
| `/bshout warn 0-120` | Turn red at this many seconds left |
| `/sunder on`, `off` | Sunder Armor tracker |
| `/sunder warn 0-30` | Turn red at this many seconds left |
| `/sunder group on`, `off` | Add mobs sundered by your group |
| `/sunder target on`, `off` | Only show your current target |
| `/bshout` or `/sunder` + `flash on`, `off` | Flash when about to expire |
| `/bshout` or `/sunder` + `sound on`, `off` | Play a sound when about to expire |

`/wt reset`, `/ttl reset`, `/bshout reset` and `/sunder reset` restore that tracker's defaults and position. "Reset all" in the menu resets everything.

![Main window](katzwartools.png)

AI assistance was used to create this.
