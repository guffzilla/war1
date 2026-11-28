# Archived README before the 2026-11-05 audit

Historical notes retained as a record of earlier work. Several claims below
were superseded. Use [PROJECT_STATUS.md](../../PROJECT_STATUS.md) and
[AUDIT.md](../../AUDIT.md) for the current assessment. Original mixed-encoding
punctuation was normalized to UTF-8; historical claims were not rewritten.

---

# Warcraft Arena


## Warcraft Arena entry screen

Build `./build-arena.ps1` and open `Warcraft Arena.exe` for the shared
Warcraft I / Warcraft II selection screen. Both game engines are linked into one application.
Selecting a game enters it in the same process and returns to Arena when it exits. See
[arena/README.md](../../arena/README.md) for configuration and deployment paths.



An Odin and SDL3 multiplayer recreation prototype. The repository contains the Odin source and build instructions. It excludes standalone original game-content files, reverse-engineering databases and SDL runtime binaries. The source does contain recovered executable tables and reconstructed behavior; see [source provenance](../../SOURCE-PROVENANCE.md) for the unresolved public-release review.



## Authentication and authoritative backend



Build the game, server services and desktop network helper with `./build-servers.ps1`. See [server/README.md](../../server/README.md) for hosting, account setup and the API. The Multiplayer menu offers **Server**, **Direct Connect**, and **Local LAN**, all connected to the authoritative Odin simulation.



## Build on Windows



Install the Odin compiler and the SDL3 runtime libraries used by this build. The local development setup currently uses `C:\odin\odin.exe` and SDL3 DLLs beside the source. Run:



```powershell

./build.ps1

```



The script writes `war1arena.exe` beside the source. That executable and DLLs are local build/deployment artifacts and are ignored by Git.



To create a Windows deployment folder and ZIP, run:



```powershell

./package.ps1

```



The package script stages the SDL runtime DLLs and their third-party license notices from the Odin installation. It does not package game data. Give users the ZIP together with instructions to supply their own installed game data as described below.



## Run



The client requires a separately installed copy of **Warcraft I Remastered**. On first graphical startup, it scans registered installs and common game folders, then shows the detected path for confirmation or lets you choose another folder. If needed, the native setup dialog offers **Scan**, **Browse**, and **Exit**. Browse accepts the installation's main folder, `x86` folder, or `x86/data` folder. Nothing needs to be copied into the deployment folder. The location is saved per user under SDL's `wcarena/War1Arena/installation.json` application-data directory, not in the game installation or repository.



Required files are checked on every launch against the embedded `remastered-content-v3` compatibility profile. Simulation data is checked with SHA-256 fingerprints; presentation files are checked for presence/readability. Generated `skins/rebuild_campaign` files are not required. This recognizes compatible content, **not purchase ownership or entitlement**. Classic-only installations are unsupported; no Remastered assets are supplied to Classic owners. A changed/modified installation may require an updated profile. See [content compatibility](../../content/README.md).



To change the saved installation, use **Options > Default Game Installation > Change Installation Folder**. The folder is validated before saving and applies after restarting. Alternatively:



```powershell

./war1arena.exe --select-install

```



Explicit paths override saved settings and accept the installation root or data folder:



```powershell

./war1arena.exe --data-dir "D:\Games\Warcraft I Remastered"

$env:WAR1ARENA_DATA = "D:\Games\Warcraft I Remastered\x86\data"

./war1arena.exe

```



Command-line paths take priority over the environment and saved settings. Explicit paths do not replace the saved selection. Headless workers/check commands never open setup dialogs or use a user's saved selection; pass a path or use `WAR1ARENA_DATA`. The old relative development path is retained only as a headless fallback.



A noninteractive compatibility command is available:



```powershell

./war1arena.exe --check-install --data-dir "D:\Games\Warcraft I Remastered"

```



It returns a nonzero exit status for incompatible/missing data. It does not verify ownership. Multiplayer protocol 2 also requires matching client/server content profiles and simulation fingerprints. The server validates its worker before accepting players. Update the client, helper, gateway and worker together; these declarations do not prove ownership.



**Public-release clearance has not been established.** The source contains recovered executable tables and reverse-engineered implementations. See [source provenance and launch review](../../SOURCE-PROVENANCE.md). The engine-only package excludes standalone original content and local secrets; that does not certify the engine's code provenance or permission to operate public multiplayer. Package outputs contain an explicit file/hash manifest and the compatibility profile.



The startup logo, opening story and campaign briefings use movies from the selected installation. The packaged decoder automatically prepares each movie on first use and stores it in the per-user `wcarena/War1Arena/campaign-media-v1` cache. Short animations show elapsed preparation time and can be skipped with Escape/click; later playback reuses the cache. The long opening story streams directly instead of waiting for a full video conversion. Game files are not modified, and deployed players do not need Python.

For source builds, `build-servers.ps1` stages a local FFmpeg binary if one is not already present. Install `media/requirements.txt` or use `python media/install_decoder.py --ffmpeg <path-to-ffmpeg.exe>`. Binary build provenance and notices are in `media/ffmpeg-notices`; review those when changing the decoder.

## Multiplayer



Open **Multiplayer** from the main menu (or press **M**), then choose:



- **Server**: choose **Continue with Google** or **Continue with Discord** and finish sign-in in your default browser. New players choose a game name, then join **US East**. Planned defaults are `https://auth.wcarena.com` and `https://us-east.wcarena.com`; these services still need deployment and provider configuration. See [OAuth setup](../../server/README.md#google-and-discord-setup).

- **Direct Connect**: enter an HTTP(S) server address and player name. Account-protected servers require the Server option.

- **Local LAN**: discover nearby games, click one to join, or choose **Host LAN Game**. Hosting starts an authoritative gateway and Odin worker locally; no account is required.



All modes share an eight-player lobby with map, speed, resource, army and seed settings, factions, teams, readiness, and Everyone/Allies chat. The lobby host controls settings and Start; the Odin worker controls the simulation. All participants must mark Ready, with at least two opposing teams. Each player controls only their own economy and units; optional allied vision combines sight.



Starting resources are 500 gold/250 lumber, 1,000/500, or 2,500/1,500. Small/Medium/Large armies provide 3/5/7 workers, 0/2/4 infantry, a Town Hall and 1/2/3 farms. The server validates deterministic start placement on one of 21 named custom terrains. These are new multiplayer rules and do not establish original startup parity.



In game, **Enter** opens/sends chat, **Tab** switches Everyone/Allies, and **Escape** cancels typing. Escape/F10 opens the local menu while the server continues running. Leaving an active match or a player timing out stops that match. Once everyone leaves, the server resets its lobby. Reconnection and concurrent match allocation are not implemented.



The client submits orders and displays visibility-filtered snapshots, including personal resources, food, upgrades, production, research, units, buildings, terrain, fog and projectiles. It interpolates unit movement and does not advance the gameplay simulation. Account and match tokens remain in the network helper's memory; provider passwords and tokens never enter the Odin client. The original 200 shared entity-slot limit still applies across all eight players.



Build with `./build-servers.ps1`; `./package.ps1` includes the required `war1-network.exe`. Server hosting instructions are in [server/README.md](../../server/README.md). No original game assets or server credentials are packaged.



**Status:** the Odin client/worker and Go services/helper compile. No live authentication, discovery or multi-client match tests were run for this change. Full presentation/audio parity and end-to-end multiplayer behavior remain unverified. The older native comparison results below precede this authoritative extension. No public server has been deployed.



With locally generated native fixtures, `./war1arena.exe --native-interaction-parity-check` replays the dispatcher matrix; `--native-effect-pool-parity-check` selects its effect-pool cases. `--native-training-capacity-check` compares food registration and sequential multiplayer training requests. `--native-food-lifecycle-check` replays the local construction/death subset. `--native-shared-resources-check` replays the local shared-worker subset. `--native-combined-battle-check` replays the local combined-combat subset. `--native-concurrent-spell-check` replays the local shared-target spell and corpse subset. `--native-group-order-check` replays the local repeated-group-command subset. Fixtures and native tracing tools remain local and are not deployment dependencies.



## Controls



- Custom Game: choose a map, both races, and seven starting troop settings. Each troop setting offers Off or 0–6. Save and load Custom Games through the pause menu; R retries after the outcome screen.

- Arrow keys or numeric keypad 8/2/4/6: pan. Click or drag the minimap to move the view; hold a mouse button at a command-map edge to scroll.

- Left click: select a friendly unit/building. Drag to select up to twelve units. Shift-click or shift-drag adds units to the current group, up to twelve.

- Right click: move, attack, mine, harvest, or repair with a worker.

- Options > Edit Hotkeys maps unit orders, buildings, production, research and spells in both games. Rebind keys and modifier combinations, unbind actions, or choose Original Defaults / QWERTY Grid. See [HOTKEYS.md](../../HOTKEYS.md).

- Original defaults use M for Move, A for Attack and S for Stop. Workers use H for Harvest and R for Repair; Warcraft I uses T to return cargo and Warcraft II uses G. P trains a Peasant/Peon at a selected Town Hall.

- Escape cancels the active order/placement or opens the pause menu. F10 toggles the pause menu.

- Fresh installations default to HD graphics and Remastered music. Options preserves any later Classic selection.
- Warcraft I: F5 toggles Classic/HD graphics; F8 mutes music. Pause-menu S/L: save/load. Use the Objectives page to review mission goals; Quit opens restart/menu/desktop choices. PageUp/PageDown: game speed. Plus/minus: volume.

- Warcraft II: F5 quick-saves; F8 toggles unit markers; F9 toggles Classic/HD graphics. Plus/minus changes game speed. Open F10 > Options: Edit Hotkeys to edit bindings during a match.



## Project status



Multiplayer-relevant remaining work is tracked in [MULTIPLAYER_PARITY.md](../../MULTIPLAYER_PARITY.md).



Current parity evidence, 2026-10-22 (dispatcher rerun; other comparison totals retained from October 21): full parity is not established. These results describe specific compared behavior, not a completion percentage.



| Area | Evidence | Remaining scope |

| --- | --- | --- |

| Route planning | 250/250 native fixtures match, including availability and all twenty direction bytes. The checker now initializes the terrain words consumed by the current planner. | Crowded multi-unit orders and target changes through complete gameplay sequences. |

| Walking scripts | 4,560/4,560 recorded native animation frames match. | Interaction with the other entity callbacks and global scheduling. |

| Movement integration | 7/7 cases and 2,130 ticks match combined native animation, planning and movement routines against Odin's live simulation update. Compared fields include pixel/logical position, cursor, facing, script PC/wait/frame, order, occupancy bits and pointer counts. Cases cover straight/diagonal motion, detours, empty/carrying workers, upgraded mounted movement beyond twenty steps, and cached-route obstruction/removal. | Larger crowds and repeated command sequences. Native fog and audio output are stubbed in these fixtures; this is not a running-game comparison. |

| Entity dispatcher and resource cycles | 216 original dispatcher scenarios pass in 321 case/player-view runs, with 391,330 matching replay ticks (258,620 recorded original ticks). The 105 two-human-control scenarios run from both local-player perspectives. Comparisons include gameplay RNG and wind. Cases cover arrivals, shared/crossing orders, human/orc gold and lumber delivery, forest boundary targeting, exhausted resources, contained workers in destroyed mines/depots, and Stop/replacement commands during walking, chopping, combat and healing. Combat cases compare health, mana, primary/secondary targets and AI flags. Resource cases compare cargo, containment, reserve, deliveries, score and a 3x3 forest tile sample. A 1,400-tick training case covers purchase through footman creation; two cancellation cases compare progress, refunds and same-visit idle entry. Nine research cases compare human first/second-tier equipment and elemental research, pending/active cancellation, and AI weapon/ranged research and cancellation; owner upgrade bytes, busy bits, prices/refunds and AI timers match every tick. | Larger combined scenarios, repeated interruption patterns, other production/research kinds, pool exhaustion, concurrent jobs and spell/effect timelines. Fog, UI output and the training completion notification are stubbed. These are synthetic maps, not a running-original comparison. |

| Production failures and rebuild reservation | Included in the dispatcher total: blocked human and free AI training (1,400 ticks each), human producer destruction before/during training and during research (500 each), and AI producer destruction through slot reservation and retry expiry (2,200). Three more 2,200-tick cases follow a carrying AI worker selecting and rebuilding a reserved smith, orc barracks and Town Hall through completion and exit. Comparisons include refunds, discarded jobs, research busy-bit cleanup, death scripts, footprint ownership/flags and rubble tiles. The AI case also compares attack focus, retained owner and reservation timer: reservation at tick 1,633, timer zero at 1,888. Rebuild cases also compare construction counters, contained-worker count, slot reuse, building/worker scripts and completion deposits. Five more cases cover blocked smith/Hall rebuilding, insufficient gold, a blocked site becoming available, and competing workers through waiting-worker exit and completion. Retry timing, failed-placement refunds and the in-range assist checkpoint match. Four further cases cover insufficient lumber (700 ticks), trapped smith/Town Hall builders at completion and a trapped waiting worker (2,200 ticks each). They compare hidden death scripts, retained site pointers, construction progress and Hall deposits before failed exit. Six further cases cover outer-ring exits at smith/Hall/rectangular stables, a reopened exit occupied by the first worker, a trapped miner and an obstructed depot exit followed by resumed mining (10,800 ticks). Mine route planning now marks the original full footprint perimeter. The resource cases additionally compare health and current primary target. Three blocked-approach cases cover depot delivery (1,500 ticks), rebuilding through completion (2,500) and a damaged smith repaired from 600 to 800 HP (1,000). Repair/build/depot targets now pass their full footprint to the planner; repair approach uses the native projected destination, and work completion preserves the displayed frame on idle entry. Five repair interruption/failure cases compare exhausted gold/lumber, pending Stop, replacement Move and target destruction (1,850 ticks). Pending repair Stop retains its site reference until the checkpoint; shortage checks stop without an extra repair or resource debit. Four combined cases cover two repairers, competition for the last gold, repeated pending commands and a repairing worker escaping a melee threat (2,700 ticks). Work retaliation now initializes its replacement movement script at the original checkpoint, preserving the displayed frame. | Other producer/terrain kinds, full entity-pool exhaustion, map-edge exit variants, wider worker counts and simultaneous jobs. Failed-creation message output is bypassed; purchase and refund logic remain native. |

| Spells and maintenance | Included in the dispatcher total: caster attacks/low-mana retreat; hero/ogre and daemon combat; human/AI healing, approach and interruption; dead spell targets and lost affordability; invisibility/protection timers through expiry; full-mana freeze/resumption; and poison-cloud combat outcomes. Human spider, scorpion, daemon and elemental summons and AI elemental summoning compare allocated slots, positions, scripts, orders, HP/mana, lifetime counters and RNG through startup/idle. Two wounded-creature cases cover lifetime death callbacks. Full-mana/full-health scorpion and daemon cases run 12,200 and 14,500 ticks through natural decay death. Further cases match the active zero-HP interval, a Move during that interval, zero/positive incoming hits, daemon healing to zero and elemental healing back above zero. An 850-tick case runs native AI focus scheduling before the dispatcher and compares focus anchor, sector/attack timers and quotas. Mana/status/decay maintenance now follows effects/construction in native order. | Complete lifetimes/death release for the other creature kinds, combined combat/status/healing timelines, crowded/failed summon allocation; further spells, moving/structure spell targets, effects' complete pool records and wider AI strategies. AI focus scheduling is enabled only in the explicitly described cases. |

| Occupancy | Native registration/overlap/removal snapshots and spawn/summon predicates match; the older-save occupancy projection is checked. Unit registration now writes terrain bit 0x100 as well as the identity grid. | Full save/load sessions, containment and death under simultaneous actions. |

| Presentation and audio | Original assets and many recovered layout/audio rules are implemented. Three dispatcher cases additionally match audio request IDs/timing and seeded CRT sound RNG across 3,000 ticks of chopping, melee and ranged combat. | The audio output sink is stubbed: mixer channels, spatial behavior and mixed waveforms remain unverified. Screenshot, input and briefing timing comparisons remain open. |

| Combat, AI and campaigns | Individual routines have native traces and ports; the dispatcher cases above cover selected human/computer melee, ranged, caster and special-unit timelines. Projectile spread/flight consume the shared gameplay RNG, and moving-target shots use sprite positions. | Remaining special units/spells, other production/research variants and failures, broader AI strategy scheduling, mission outcomes and end-to-end campaign comparison. |

| Two-human gameplay | Six-unit bottleneck/crossing and mixed melee/ranged/caster cases; concurrent healing/protection and Rain of Fire/Poison Cloud; committed attacks after target death, including pending Stop. Full/partial shared-pool cases cover elemental/scorpion summon failure, two-slot partial summoning and full-pool training. Eight additional effect-pool scenarios compare Rain with 0/1/2/4/98 free slots, catapult impacts after exhaustion/release, and simultaneous Rain/Poison with successful and failed Poison allocation. Active slot identity, kinds, callback stages, positions, animation state and spell counters match alongside combat and RNG. Impact children now allocate immediately and follow the original ascending slot scan; explosions use the hidden intro flag. These are included in the dispatcher counts above. Seven more scenarios compare two producers, both owners, last-slot competition in both owner orders, full-pool refunds, natural summon expiry/slot reuse and cancellation. | Larger crowds, other combined effects/targets and effect sources, more producers/kinds and full match outcomes. |

| Two-player fog | 896 original fog-dispatch cases replay as 5,376 local-player views, comparing both full fog fields and markers; fresh-field command-owner visibility is checked per cell. Four Far Seeing cases match eight player views, including mana and sparkle allocation. Fixed cross-player exploration leakage, moving-unit 5x5 reveal/marker behavior and owner-specific Far Seeing. | Building/mine sources, overlaps, lifecycle/full-dispatch timing, exploration history versus targeting/rendering and live screenshots. |

| Shared worker resources | Eight original scenarios pass in 16 player views / 42,000 ticks, included in the dispatcher total. Two/four-worker mines and forests, both-owner competition, last-load/last-tree contention and retargeting compare each worker plus owner deliveries/resources, gameplay RNG/wind and affected forest tiles/flags. Exhaustion clears contained miners' targets; invalid-mine arrival retains the original cursor; tree replacement and empty-forest Stop retain the displayed frame and original callback timing. | Larger populations, other layouts, worker loss and interruptions during shared depletion, original input scheduling and live sessions. |

| Player group commands | Eighteen scenarios pass in 36 player-view runs / 39,000 ticks. Includes mixed Move/Attack/Stop, worker Harvest/Repair/Return, and five forest scenarios spanning explicit versus contextual harvesting, wide groups, map edges and both owners. Worker commands preserve dispatch delay, immediate range consumption, committed-cell range and mine coordinates used for depot exits. Worker packets pass actual grouped encoding/decoding, validation/application and owner-1 host authorization. Explicit forest commands carry clicked-tree and resolved-destination coordinates separately; ordinary right-click retains the clicked coordinate. | Delayed/depleted-target admission, UI selection/hit testing, rejected entry/contained orders, other command classes, original packet scheduling and live sessions. |

| Training food and admission | 102 original registrations (kinds 0–50, both owners) replay in 204 player views; 18 three-request purchase cases replay as 108 actual multiplayer training requests. All match. Town Halls/castles now provide one food, kinds 19–31 consume none, and pending training does not reserve food. Cases include no food, Hall/castle/farm combinations, below/at/over-cap populations, exempt creatures and busy-producer rejection. Original population/resource guards remain active; only error localization/message output is isolated. | Other command prerequisites and full packet scheduling; selected lifecycle timing is covered below. |

| Lifecycle food and score | 18 original scenarios pass in 36 player views / 50,400 ticks, included in the dispatcher total. Farms/Halls for both factions gain food at completion; farms/Halls/castles lose it at death start. Unit deaths and occupied unfinished-site destruction are also compared. Four cases additionally compare per-tick score/pool/loss counters. Construction credit now occurs at completion, unit loss at death start, and killed contained workers retain their primary site pointer. | Other score interactions, cancellations, simultaneous transitions and exact correction of historical scores in older recreation saves. |

| Seeded custom startup | 192 original cases and 9,504 visible active entity records match placement, kind, owner, facing, mine gold, availability mask and final gameplay RNG. Covers 21 maps, both faction choices and two army settings at seed one, plus seed zero/0xffffffff on one map per biome. The loader accepts an explicit seed. | Runtime slot identity/counters, unisolated loader callbacks, all settings/seeds, two-human startup overrides and live match-start verification. |

| Multiplayer | Protocol v9 implements a direct-connect 2–8 human lobby, map/settings, factions/teams/readiness, chat, team relations/vision/victory, loading barrier and setup fingerprint. Build passes. | Live multi-client verification, ongoing desync detection, discovery, dedicated server, reconnect, state snapshots and resynchronization. |



Local comparison commands, after building:



```powershell

./war1arena.exe --native-navigation-check

./war1arena.exe --native-motion-check

./war1arena.exe --native-movement-parity-check

./war1arena.exe --native-interaction-parity-check

./war1arena.exe --multiplayer-visibility-parity-check

./war1arena.exe --custom-startup-parity-check

```



These commands require local fixtures in the ignored `analysis/` directory. The local `tools/trace_native_movement_parity.py` and `tools/trace_native_interaction_parity.py` generators execute the installed executable's routines in Unicorn and record executable/script SHA-256 hashes. Run `tools/extend_interaction_cases.py` after the interaction generator to add the resource, interruption, combat and audio cases. The CRT random helper uses its matching arithmetic with explicit seeded state instead of Windows TLS. Their checkers write `analysis/odin_movement_parity_report.json` and `analysis/odin_interaction_parity_report.json`, including the first divergent tick for each failing case. Oracle tools and generated data are excluded from deployment packages. The visibility generator is `tools/trace_multiplayer_visibility_parity.py`, followed by `tools/extend_visibility_spells.py` for Far Seeing. Startup fixtures are generated by `tools/trace_custom_startup.py --matrix --seed 1`, followed by `tools/extend_custom_startup_seeds.py`. These additional checks also require the local original installation and ignored analysis files.



### Implementation history



The entries below record successive changes. Later entries supersede earlier open items; use the evidence table above for current verification status.



Repair uses worker animation checkpoints for healing and frame changes and stops when the building is repaired or resources run out. Its callback does not arm a sound. Summons and production use the recovered perimeter search. New training orders permit one active unit per building; failed spawning refunds full cost. Death/corpse decay follows original scripts, and Raise Dead checks eligible corpses after the death transition. Fog uses the original per-kind stencils and 11x11 composition table, with separate saved atlas state for both players and the original fog frames. Visibility now models the traced owner-control branches: human-controlled entities reveal their owner field, the multiplayer order table can reveal the opposite field in a 5x5 area, and AI or neutral combat can reveal player 0's 5x5 area. The multiplayer handshake enables the opposite-field gate after connection. Unit markers are saved and reset on movement-order dispatch; static structures store their one-shot owner callback marker. Exact native animation-checkpoint timing, attack-capable structure target state, and live original/Odin visual comparison remain open. Spell sparkle effects are present. Training and research now advance their integer counters at original building animation checkpoints; construction advances in ten-tick steps and shows its three progress frames. Newly placed buildings use the recovered initial HP, and rectangular buildings use their actual footprint height. Construction workers now enter the site and are released at completion/cancellation; destruction kills contained workers. Lumber gathering follows its 50-callback worker animation counter and four axe sound variants. Mine and Town Hall workers enter containment, transfer resources on entry, and exit at the recovered animation checkpoint after an 80-tick initial wait. Gold loads retain the original 100-value cargo flag, including the final partially depleted load. Forest depletion uses the installed transition tables and recovered 3�3 template instead of replacing one cell. Destroyed buildings and exhausted mines now release their footprint and entity capacity at the native death checkpoint, applying footprint-specific rubbish tiles. Exhausted mines shorten contained workers' exit wait; building destruction plays its boom animation and one of three explosion samples. Sparkle effects now finish their main animation after the introductory checkpoint. Save version 65 currently preserves the expanded simulation state and accepts older recreation saves through versioned migrations. These changes still need gameplay comparison against the original. The perimeter search now includes reference-dependent starting corners and ring expansion. Stormwind/Blackrock castle destruction creates thirty type-7 effects with recovered RNG consumption, placement, and byte delays; ordinary Town Halls retain the single boom effect. Projectile intro phases stay hidden until their first checkpoint. Deliveries and carrying-worker exits now use the original per-player depot pointer and remembered anchor, replacing nearest-depot selection. Damaged buildings use the two shared light/heavy flame animations at recovered integer health thresholds; these occupy two effect slots. Road/wall graphics use installed connection tables, and wall damage advances installed variants using the tile durability bits, including vertical damage propagation. New walls start with the native pending variant, use the selected Town Hall/castle production actor, and cancel at checkpoints with a three-quarter refund; older recreation saves retain worker-owned wall jobs. Completed walls and roads retain native player ownership flags; placement now uses the original per-team fog-state masks and terrain masks, cardinal road ownership bits, and clipped 9x9 owned structure or mine scan for walls. Old saves migrate previous wall HP approximately. Scenario header control types now distinguish human/computer/neutral players for mana, caster projectile costs, economy activation and the recovered five-point computer mine decrement while the mine footprint is unexplored. Worker entry now follows the original two checkpoints: clear ground occupancy, walk inward, then hide at the site anchor. Additional construction workers enter an 80-tick waiting state and exit without accelerating construction. Arrival uses the recovered footprint projection and range-one comparison, preventing distant entry when the perimeter search fails. Replacement commands are ignored during entry, following the native order-12 guard. Carrying workers now select the installed gold/lumber sprite sets. Repair and harvesting also use the recovered arrival predicate to prevent distant action when no perimeter is available. Depleted forests now use the original ordered 3/5/7/9-cell ring search; returning workers keep their remembered harvest destination. Replacement orders preserve a committed walking step and its reservation through the completing checkpoint, preventing mid-cell cancellation from rounding the next path backward. Continuous walking now waits for script checkpoints before its next step or action. Logical ground ownership commits to the destination before the sprite arrives; navigation, ground hits, spawning and attack range use that cell. Attack/repair facing uses native logical anchors. Maintenance counters keep ticking during movement and containment. Attack scripts now finish through their checkpoint when targets leave range; Stop retains a pending strike, while replacement commands suppress old damage and sound until the checkpoint. Attack sounds are armed per callback and consumed once, including newly chosen melee variants. Entry interruption recovery still uses reconstructed placement; original AI strategies, entity slot reuse, and direct original/Odin fog visual comparison remain incomplete.



This remains an incomplete recreation. The experimental multiplayer host/client path now includes a eight-player lobby and the commands listed above; full multiplayer parity and a dedicated server are not established. Live multi-client verification, reconnects, state snapshots and resynchronization remain open. The public repository intentionally contains source and build configuration only; local assets and analysis material remain outside Git. Collision retries now use the original 40-tick delay, 15th-failure Stop threshold, and relation-table yield rule, including the occupant's zero-collision-nibble gate. The relation table is a constant; forest fallback uses the traced native search order, committed tile origin, remembered harvest state, and no-match idle path. Collision yielding now accounts for selected workers while command targeting is active. Path invalidation resets the cursor to native sentinel `0x14`. Enemy wall masks and kind-specific approach radii now follow `00708824` and `00708688`; the `+0x36` invisibility timer is now mapped to the existing invisibility state.





Computer production now follows recovered idle-animation checkpoints and map-header timers, with the original free AI production callbacks, weighted troop choices, worker targets, and equipment research. Research order 16 uses the idle script (state 2); training uses state 5. Research cancellation recomputes the original price and refunds 75%, including free AI research. Computer noncaster acquisition uses the installed target-priority table and guard radius; idle worker allocation uses repair/mining quotas and the native forest search. Save version 68 stores AI routes, production and rebuild reservations, shared entity slots, counters, and anchors. Recovered route selection, staging/recruitment, waypoint advancement and waiting-recruit death cleanup are connected for computer catapults. Attack-focus sector selection, no-target movement and computer structure-loss redirects follow the recovered callbacks. Ordinary troops now select map strategies at runtime when no matching reserved unit exists. Depot-defense acquisition uses the native scan around the receiving building. Computer conjurer, warlock, cleric and necrolyte spells now use queued approach and casting animations, with effects at script events and casting progress retained in saves. Stop/replacement commands preserve casting animations through their checkpoint, with the recovered effect-suppression rule. Units, buildings and mines now share first-free slot allocation; targeting, recruitment and troop updates use those slots, including reuse. Buildings, troops and mines dispatch in shared slot order; AI training started by an idle callback begins advancing on a later tick.



Eligible destroyed computer buildings now retain their slots as rebuild requests, including the original 255-tick reservation/retry timer. Workers select rebuilds and repairs using the separate native priorities, first-slot ties and low-resource Hall restriction. Rebuilds use original resource costs and placement rules; Halls skip purchase, and failed Hall placement follows the original refund behavior. Worker role bits retain mining/repair quotas, and assignment is reconsidered on empty-cargo resource exits and secondary aggressor responses. Isolated original-executable traces support reservation and selection rules. The dispatcher suite now compares one destroyed AI producer through slot reservation and retry expiry; three further cases compare carrying workers selecting and reconstructing smith, barracks and Town Hall requests through completion and exit. Additional cases cover blocked/poor rebuilds and one competing-worker entry race; other resource/placement/worker combinations remain unverified. Death now retains slots through the separate order-0 release script; animation opcode 2 preserves its original 256-tick wait. Corpse conversion changes ownership to neutral. Eligible unit requests retain their slots, and new computer troops consume the first matching request and inherit its anchor, with the original structure-loss selection bias. Current save version 68 also retains contained builder scripts and the corrected construction initialization. Older active research retains its counters but resumes at the correct script entry; its previous checkpoint phase cannot be reconstructed. Older active builders without a saved script resume with an initialized contained callback; their lost script phase cannot be recovered. Startup delays are retained from the constructor RNG draw and gate the initial entity update. Combat, decay, cancellation and trapped-worker deaths initialize immediately when the native callback requests death; contained workers die during the destruction call. Native decay from exactly 5 HP and daemon healing can leave a creature active at zero HP; that interval now retains orders, targeting, occupancy, vision and rendering until death is explicitly dispatched. Repair/chopping interruptions retain their current animation through the checkpoint, preserving Stop sound and suppressing replacement sound. Special hero casting, remaining pending-order/callback transitions, full maintenance ordering and runtime/visual comparison remain incomplete. Older saves cannot recover previously discarded rebuild requests.



Human spell commands now queue the recovered spell orders instead of applying effects immediately. Targeted spells approach using native square ranges, cast through state-4 animation events, and use the existing Stop/replacement suppression rules. Far Seeing uses order 18 without approach; Rain of Fire selects a target and repeats, while summons queue directly from their buttons. Human training/research requests retain the building idle script through its checkpoint before production begins. Save version 40 accepts queued Far Seeing and stores these animation states. Original-only spell traces confirm command mana thresholds, diagonal range boundaries, delayed Far Seeing spending and Heal's daemon damage. The build succeeds; no Odin runtime comparison was performed. Initial idle-order transitions, hero spells, fog representation and broader runtime parity remain open.



Training/research cancellation now sets a pending flag and refunds at the production animation checkpoint in both local and multiplayer command handling. A cancellation issued before production entry survives the idle-to-production transition; repeated requests do not refund twice. Canceled training creates no unit and canceled research grants no upgrade. Failed computer training now follows the original unconditional full-price refund, even when production was started free. Save version 41 retains cancellation requests. Isolated original-executable traces support these behaviors; gameplay comparison remains outstanding.



Human idle acquisition now follows native animation checkpoints, per-kind square attack ranges, priority-minus-distance-squared scoring and row-major occupancy ties. It includes visible enemy buildings under construction and excludes invisible targets; catapults have the recovered minimum distance of three. Workers and kinds 16..18 do not independently scan for idle attacks. Ordinary human melee retaliation now records order 3/suborder 8, as recovered from 004ec540. Idle animations render their script frames and pending commands retain the idle script through its checkpoint. Isolated original traces support the selection rules; full attack retarget/chase callbacks, owner-specific multiplayer visibility flags and live Odin comparison remain incomplete.



Attack checkpoints now apply the recovered catapult safety checks: minimum target distance three, a clipped five-by-five occupancy scan, rejection at the first friendly cell for human control or the third for computer control. Multi-cell buildings contribute each occupied cell, including dying structures until occupancy release. Basic caster attacks stop below five mana for human control or one for computer control; with a live aggressor, the caster queues the original facing-biased randomized retreat and clears that aggressor. Human ranged idle-acquired attacks without an aggressor stop when the target leaves range. Save validation now accepts recorded idle and supported spell callback orders. Original callback traces support these branches; shared retarget selection, complete pursuit behavior and live gameplay comparison remain open.



Attack retargeting now considers the current target, then its aggressor, then row-major occupancy, retaining equal scores. The search rectangle expands by one tile for human control or two for computer control when no selected candidate is in range. Out-of-range replacements cannot be farther than the current best; computer selection penalizes protected units. The recovered building-to-aggressor override is connected. Attack checkpoints dispatch a changed target on a later visit, and ranged attacks with an aggressor use the recovered one-cell pursuit/blocked-cell stop branch. Nonworker movement suborders other than six clear the aggressor at their callback boundary. Fourteen isolated original traces support these decisions; exact movement callback timing, visibility/ownership masks and live Odin comparison remain outstanding.



Movement targeting now dispatches the recovered 004db550 branches after committed walking steps. Computer nonworker attack movement (suborder six) scans by priority even with no current target or aggressor; it retains the aggressor rather than always replacing the chosen target with it. Ordinary movement clears the aggressor, moving computer casters use their separate aggressor branch, and computer workers do not retaliate from this callback. Human kinds 17/18 use the recovered retreat while kind 16 ignores that branch. Fourteen isolated original movement traces support the decisions; original callback delays, ownership flags and live comparison remain open.



Collision retries now gate callbacks through the recovered animation wait: 40 ticks normally and one tick for enemy walls. Occupied next steps retain their unconsumed path direction and use collision handling; static path failure takes the idle branch after the forest fallback. Friendly attack pursuit can qualify for yielding, ordinary retry 15 queues Stop, and enemy-wall redirection replaces an existing target. Wall approach arrival now enters wall attack order 7. Save version 42 preserves pending collision waits. Seventeen isolated original traces support collision branches; the build succeeds. Complete arrival/pending-order dispatch, wall-specific retaliation, ownership flags and live Odin comparison remain outstanding.



Local and network movement commands now use the original backwards integer-line destination clipping, including its boundary-cell and fully-blocked-line behavior. Primary targets and Far Seeing bypass clipping; human coordinate spell orders use it. Arrival and completed Stop initialize idle order 2 for the next animation visit, and attack arrival preserves order 6's full pursuit instead of converting every attack to order 8. Twenty-five original-only destination, arrival and attack callback traces support these branches. The build succeeds; no Odin gameplay comparison was run. Native pending/status bytes, AI/worker command initialization, group dispatch, ownership masks and wall retaliation remain incomplete.



Wall attacks now dispatch retaliation at animation checkpoints before checking wall existence, range or mana. Dead/neutral aggressors clear, invisible retaliation targets pass through command rejection, workers and kinds 17/18 retreat, and kind 16 retains its aggressor. Missing-wall and low-mana decisions follow retaliation; surviving out-of-range walls return to suborder-seven approach. Wall commands keep the wall coordinate and arm sound at the callback. Twenty-four original-only callback traces support these branches, including wall attacks bypassing catapult entity-target safety checks. Build succeeds; Odin gameplay comparison, computer-worker integration, pending/status flags and broader combat parity remain outstanding.



Entity attack sound now starts cleared and arms at the original animation callback. Idle retaliation runs at checkpoints before target acquisition/allocation; active attacks retain priority-scan behavior instead of a generic per-frame aggressor override. Dead/contained targets remain until attack callback validation. AI idle visits preserve their animation and defer newly assigned actions to the next visit. Eight original attack-entry timelines and twelve original idle/attack decision traces support these branches. Build succeeds; working-worker callbacks, pending/status flags, special kind-14 behavior, ownership masks and live Odin comparison remain incomplete.





Working workers now handle attackers at harvest/repair animation checkpoints before advancing work; mine and depot arrival checks the same response before entry. Committed work animations defer site validation until their callbacks, and work attack events clear invisibility. Repair no longer plays an unarmed worker sound, including retained Stop animations. Fifteen isolated original callback traces support these branches. Build succeeds; original repair-credit accounting, construction-site entry, complete worker order dispatch and live Odin comparison remain outstanding. Full parity is not established.





Repair now follows the signed construction/repair counter for resource charging and hands an empty unfinished site to worker entry before healing. Local and network repair commands share that callback path. Save version 43 stores signed completed-building counters and accepts older saves. Twenty-five original-only worker cases cover callback precedence, accounting and entry-order queuing; negative/overflow counters are synthetic inputs with unestablished gameplay reachability. Build succeeds; construction initialization, worker movement/return dispatch and live Odin comparison remain outstanding. Full parity is not established.





Mine/depot arrival now initializes a saved worker callback animation before entering on a later visit. Harvest and repair also defer their first callback after script initialization. Stop/replacement retains arrival animation through its checkpoint; AI unfinished-site assignments follow repair callbacks. Save version 44 preserves arrival state and accepts older saves. Eight original-only worker timing traces support these changes; pending/status flags, full worker command initialization and live Odin comparison remain outstanding. Build succeeds. Full parity is not established.





Worker harvest initialization now clears cargo/progress and is shared by local, network and computer assignments. Context clicks onto the same resource type restart harvest; opposite-resource clicks and receiving-depot clicks return the existing load. Return commands now replace the current action through its retained checkpoint and preserve remembered work coordinates. Nine original selector traces and twelve pending-setter traces support these branches, with eligibility/path output isolated. Build succeeds; full pending/status dispatch and live Odin comparison remain outstanding. Full parity is not established.





Worker containment exit now uses explicit remembered harvest coordinates/mine identity. Cargo queues delivery; empty computer workers try allocation first; other empty workers resume only when harvest memory is present. Exhausted mine loads clear that memory. Forest completion retains the native counter value 51 until harvest initialization. Save version 45 preserves this state and approximately migrates older saves. Eleven original exit decisions and five cargo-memory traces support these branches, with placement/output isolated. Build succeeds; captured approach targets and live Odin comparison remain outstanding. Full parity is not established.





Worker return commands now capture depot identity and coordinates when issued. New depot registration does not redirect an existing delivery. Dead captured depots and exhausted mine approaches validate through the next initialized worker callback; null-depot return commands retain coordinate approach. Forest completion keeps its separate immediate Stop when no depot exists. Save version 46 preserves delivery state and approximately migrates older saves. Six original registration/command/validation traces support these changes, with path initialization isolated. Build succeeds; primary-slot reuse, complete pending/status dispatch and live Odin comparison remain outstanding. Full parity is not established.





Worker entry now validates its target at animation checkpoints. Failed entry after vacancy finishes at the stepped coordinate and remains detached from ground ownership, matching the traced original; the old recovery relocation was removed. Normal movement or successful site exit registers ground ownership again. Save version 47 preserves detachment and entry/containment/construction callback classes. Eight original entry timelines support these changes, with visibility/cargo output isolated. Build succeeds; full occupancy masks, mid-entry building completion and live Odin comparison remain outstanding. Full parity is not established.





Workers now finish entry when their construction target completes, then use the original contained wait. Completion releases the active builder while extra waiting workers keep their animation and later run shared exit routing. Save version 48 accepts completed-site waits and older saves. Sixteen original entry timelines cover the added branches, with visibility/cargo output isolated. Build succeeds; full order/occupancy, AI/timing, presentation/audio and integrated gameplay comparison remain outstanding. Full parity is not established.





Pathfinding uses VCM terrain flags, with structure and mine registration writing the native owner mask and 0x200 footprint bit and unit registration writing 0x100. The installed `FUN_004ee3c0` trace defines occupant passability: status mask 0x207 passes kinds 0–31; otherwise only orders 3/12 with a zero collision retry nibble and status bit 0x1000 clear pass. All 32 combinations of the five status bits read by the predicate were traced across kind 31/32, order 2/3/12, and every retry nibble (3,072 native calls, zero formula mismatches). Odin stores the raw worker status bits, advances pending/active/release states at animation checkpoints, and reads the native active bit for collision passability; dead, contained and detached units are absent from its ground occupancy. `004ee670` starts click-to-target mode and calls `004ec370`; `004ee5d0`/`004ee910` end that mode through `004ec3c0`. Placement mode uses `00507180`/`00507110` for the same entry/release pair. Odin synchronizes selected workers only for the source-backed targeted-spell and placement cursors; ordinary attack, move, harvest, and repair modes do not arm this status overlay. Save version 64 stores the transient status fields; load clears them. Suborder-6 movers with no secondary target use their owner's recovered relation row. The tagged cell pointer is shared by units, buildings and mines: each registration overwrites it; unit removal clears 0x100 and only clears a pointer it owns, while structure death clears the whole footprint and its owner mask at the native animation checkpoint. Collision yielding reads only this recorded occupant pointer instead of searching all units. Movement-step validation now applies the same traced occupant passability and team-relation rules as route planning. Direct collision checks skip yield behavior for reserved units and use the full native 0x3cc terrain mask. Scenario header offset 0xd6 supplies the native terrain resource key, including the dungeon-only 0x3c0 mask branch. The installed PE values at 00708824, 00708240 and 00708830 match the wall/relation tables. `FUN_004f2ee0` group movement now uses the native floor-divided centroid from committed logical tile positions, four-tile per-axis threshold, clicked-unit exclusion, and 0–63 clamp when the click has no entity pointer; entity clicks use the pointed-to entity coordinate through `FUN_0050a630`. The 2x2 overlap trace confirms the pointer and flag transitions for registration, unit removal and structure cleanup. The installed `FUN_005078a0` and `FUN_004edf10` traces confirm the 3/5/7/9 ring order, worker kind/suborder gate, target coordinate, and no-match return. Full crowded movement behavior and live campaign movement comparison remain open; full parity is not established.



Fog dispatch now excludes dead and reserved unit/building records for the native `+0x10 & 0x207` callback gate using Odin's represented death and reservation state. Other raw status combinations and integrated original/Odin visibility comparison remain open.

