# Changelog

## ayoprismatic/typed-remote 1.0.0

Fork of `sleitnick/typed-remote@1.0.0` (31f9120f). Same code and public API.

- The documentation of `func`, `event` and `unreliableEvent` says where a remote without a parent goes: into the
  TypedRemote module itself, not its parent.
- Documentation: client handlers get no `player`, `parent()` returns three functions and caches nothing.
- Removed an unused private type.
- Added a spec (`test/spec.luau`, run with Lune).
- Nothing to speed up: each call creates or finds one remote, which is engine work.

### Not changed

- Calling a creator twice with the same name and parent on the server makes two remotes, and clients find only the
  first.
