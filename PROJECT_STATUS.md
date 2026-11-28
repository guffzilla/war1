# Warcraft Arena project status

The current source tree builds the Warcraft I client, editor and authoritative
worker. The launcher also provides shared chat and profiles, War1 ranked queues,
standings, match history and tournaments. Multiplayer offers Server, Direct
Connect and Local LAN. Custom maps use `.wcamap`, and recorded replays use `.wca1`.

The Windows development package includes Arena, its network helper, the SDL
runtime and FFmpeg. The client requires compatible installed Warcraft I Remastered
data.

Source checks exercise Odin, Go and the Python fixture reader. Installed-content
comparisons are separate. See the [verification record](AUDIT.md) for the scope
of the earlier Warcraft I audit, and [maintenance tooling](maintenance/README.md)
for commands. Public service deployment and live OAuth verification are pending.
