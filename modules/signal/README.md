> **AI-improved fork.** This is `ayoprismatic/signal`, a fork of [Signal](https://github.com/Sleitnick/RbxUtil/tree/main/modules/signal) by Stephen Leitnick (sleitnick), which is based on GoodSignal by stravant.
> Its changes were made with AI assistance (Claude and Codex) and checked against the upstream test suite and an extra contract/fuzz suite (`test/spec.luau`).
> It is not affiliated with or endorsed by the upstream author. For the original package, use `sleitnick/signal` on Wally.
>
> ```toml
> Signal = "ayoprismatic/signal@^1.0.2"
> ```

# Signal

Typed signal class for Roblox Luau. The public API is the same as `sleitnick/signal@2.0.3`:
see the [upstream documentation](https://sleitnick.github.io/RbxUtil/api/Signal).
Every change is listed in [CHANGELOG.md](CHANGELOG.md).

Tests: `lune run test/spec` from this folder. Results by test id are in `test/tests.json`.
