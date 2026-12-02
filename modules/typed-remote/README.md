> **AI-improved fork.** This is `ayoprismatic/typed-remote`, a fork of [TypedRemote](https://github.com/Sleitnick/RbxUtil/tree/main/modules/typed-remote) by Stephen Leitnick (sleitnick).
> Its changes were made with AI assistance (Claude) and checked against a spec (`test/spec.luau`).
> It is not affiliated with or endorsed by the upstream author. For the original package, use `sleitnick/typed-remote` on Wally.
>
> ```toml
> TypedRemote = "ayoprismatic/typed-remote@^1.0.0"
> ```
>
> Every change is listed in [CHANGELOG.md](CHANGELOG.md).

# TypedRemote

Simple networking package that helps create typed RemoteEvents, UnreliableRemoteEvents and RemoteFunctions.
See the [upstream documentation](https://sleitnick.github.io/RbxUtil/api/TypedRemote), with two corrections: a remote
without a parent goes into the TypedRemote module itself, and client event handlers get no `player` argument.
