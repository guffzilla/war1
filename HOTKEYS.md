# Command hotkeys

Both games expose **Options → Edit Hotkeys**. During a Warcraft II match,
use **F10 → Options: Edit Hotkeys**. In Warcraft I, use **F10 → Options**.

Click an action and press a key, optionally with Ctrl, Alt or Shift. Backspace
or Delete unbinds it; Escape cancels capture. Scroll or use Page Up / Page Down
to browse. Apply saves; Cancel restores the bindings from when the editor opened.

Original Defaults restores each game's command defaults. QWERTY Grid places
command slots on Q/W/E, A/S/D and (Warcraft II) Z/X/C. Warcraft II caster spells
use the lower six grid keys, keeping Q/W/E for Move, Stop and Attack. Keys follow
physical keyboard positions. Both presets can be edited before applying.

Bindings cover Warcraft I's extracted command records and Warcraft II's
production/research descriptors, both worker building pages, worker orders,
mobile Move/Stop/Attack commands, all 17 implemented spells, and cancellation.
They retain ownership, scenario, construction, research and resource checks.
Online Warcraft II sends the corresponding intentions to the authoritative server.

The editor rejects conflicting keys for actions that can coexist on one command
card. Different cards and exclusive variants can share a key. Menu, camera,
speed and control group keys are reserved. Warcraft I uses F8 for music;
Warcraft II uses F5 for graphics (F9 remains an alias), F8 for markers, F11 for saving and F12 for loading. Escape remains available
to cancel targeting and F10 opens the game menu.

In Warcraft II, F11 saves directly during play. Inside the game menu, Save opens
the named-save browser. F12 opens the shared Load browser. File lists accept
Up/Down, Page Up/Down, Home/End and double-click Load; Save name entry accepts
Ctrl+A and Backspace. Overwrite/Delete confirmations accept Enter or Escape.

Warcraft II's **End Scenario** menu uses R for Restart/Return to Lobby, S for
Surrender, Q for Quit to Menu and X for Exit Program. These open confirmations;
Enter confirms and Escape cancels. Surrender is unavailable to observers,
replays and completed online matches.

Warcraft II **Options > Preferences > Mouse Interface** selects contextual
right-click orders (Warcraft II Style) or camera recentering (Warcraft I Style).
Right-click still cancels active targeting/placement. Mouse Size previews the
15–100% hardware cursor scale; Cancel restores the committed size.

Each game saves its bindings separately in the SDL Warcraft Arena user-data
folder as `war1-hotkeys.json` or `war2-hotkeys.json`. These files are personal
preferences and are not distributed with the client. Existing files merge by
stable action ID, so newly added commands receive defaults automatically.

This maps the implemented actions. It does not add gameplay orders whose
simulation behavior is still absent, such as Warcraft II patrol/hold-position.
