# Changelog

## Unreleased

- Enabled strict checking and optimization level 2 in Signal and its owned test scripts. The public API is unchanged.
- Enabled native compilation for `Signal.new`, `Connect`, `Disconnect`, `GetConnections` and `DisconnectAll` after offline benchmarks. Event dispatch and handler scheduling stay in Luau bytecode.
- Added a regression for a deferred fire queued before `DisconnectAll` and a subsequent `Wait`. Set `SIGNAL_CODEGEN=1` to exercise native compilation in the Lune suite or the candidate side of the benchmark.

## 1.0.1

- `GetConnections()` builds snapshots faster for small listener lists by starting the array with up to two connections. The public API and listener order are unchanged.

## 1.0.0

Fork of `sleitnick/signal@2.0.3` (RbxUtil commit 54377767). Same public API.
Numbers are medians of 15 alternating runs on Lune 0.11.1 (Luau 0.740, -O2) with the
offline `task` stand-in from `test/harness.luau`, 20,000 operations unless noted. They
were not measured in Roblox Studio.

### Fixed
- Cancelling an idle runner thread (a handler kept `coroutine.running()`) made every later `Fire` of every signal throw. A dead runner is now replaced.
- A thread in `Wait` that something else resumed stayed registered: the next `Fire` resumed an unrelated yield, and `DisconnectAll` could cancel the shared runner.
- `Wait` in a context that cannot yield left a connection behind after its error.
- A runner kept the first handler it called, and that call's arguments, alive.
- A disconnected connection that is still referenced kept its handler, the signal and older connections alive.

### Faster
- `Fire` with 10 listeners: 200.3 -> 39.1 ms (-80%). Handlers share one runner until one yields or errors.
- Disconnecting 1,000 connections oldest first: 11.7 -> 0.095 ms (-99%). `Disconnect` is O(1).
- 100x `DisconnectAll` after 20,000 finished waits: 2.9 -> 0.04 ms (-98%).
- `Signal.new`: 1.50 -> 1.31 ms (-13%).
- Up to 16 spare runners are kept: nested fires -33% and five yielding listeners -27% against the previous commit (-4% and 0% against upstream, where the fixes above cost that time).

### Slower
- `Fire` with 1 listener: 21.2 -> 23.8 ms (+12%, about 0.13 us per call). Half is the dead-runner check, half the hand-off record for shared runners.
- `Connect` + `Disconnect`: +3%. `Once` + `Fire`: +3%. `Wait` + `Fire`: +3 to 5%.

### Tried and reverted (no gain)
- One shared function for `FireDeferred` (+2 to 5%), index counter in `GetConnections` (+5%), three rewrites of the single-listener path (within 1%).
