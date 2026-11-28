# Warcraft I verification record

The section below records the Warcraft I portion of the November 5, 2026 audit.
The full historical audit is available in the repository history at `4f0faa7`.

### Warcraft I command results

| Command | Observed result |
|---|---|
| `--native-navigation-check` | 250/250 recorded routes match. |
| `--native-movement-parity-check` | 7/7 cases, 2,130 matching ticks; occupancy/removal/migration assertions pass. |
| `--multiplayer-visibility-parity-check` | 5,376 views and eight Far Seeing views; zero reported failures. |
| `--custom-startup-parity-check` | 192/192 cases; 9,504 entity records compared. |
| `--native-training-capacity-check` | 204 registration views and 108 requests; zero mismatches. |
| `--native-shared-resources-check` | 16/16 views; 16,000 matching ticks. |
| `--native-combined-battle-check` | 24/24 views; 21,800 matching ticks. |
| `--native-concurrent-spell-check` | 22/22 views; 26,200 matching ticks. |
| `--native-group-order-check` | 36/36 views; 39,000 matching ticks. |
| `--native-sound-check` | 32/32 table entries; variants/carrying aliases checked. |
| `--native-motion-check` | 4,560/4,560 frames match. |
| `--native-combat-check` | 3,600 attack frames, 750 damage cases, 600 target/range cases and 3,200 mana frames match. |
| `--native-projectile-check` | 40 constructors, 5,600 projectile frames and 768 wall-damage cases pass. |
| `--native-interaction-parity-check` | Stopped at the 90-second per-command limit. Fixture is 706,602,544 bytes. No complete current result. |
| `--selfcheck` | Exit 1 after loading all 24 initial campaign states: `FAIL food cap was ignored`. Later self-check stages were not reached. |

These checks replay previously captured native results against Odin. The original
game was not freshly traced or played alongside Arena during this audit. Fixtures
can stub fog, audio, rendering and scheduling; a matching scalar field or frame
does not establish a matching full session.
