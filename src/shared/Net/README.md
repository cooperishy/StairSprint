# Net

Defines the RemoteEvents/RemoteFunctions used between client and server (round state changes, RNG event triggers, shop purchases, leaderboard requests) and exposes them through a single ModuleScript.

Both client and server `require()` the same module to get a remote by name, instead of using string paths into `ReplicatedStorage` scattered across the codebase. Remotes should be created once here, not ad-hoc inside Services/Controllers.
