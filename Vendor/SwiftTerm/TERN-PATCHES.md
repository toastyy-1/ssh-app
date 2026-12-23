# Changes to SwiftTerm

Upstream: https://github.com/migueldeicaza/SwiftTerm, release 1.99.6, commit `2ac12e98beadedc67cd56e622285a38f369075b8`.
Only `Sources/SwiftTerm`, `Sources/SwiftTermBuildInfoGenerator`, `Plugins`, `swifterm-terminfo` and `LICENSE` are copied. Each change has a `TERN PATCH` comment.

1. **Package manifest:** only the library, without dependencies.
2. **Limit for one character cluster:** at most 16 Unicode scalars in one cell (`CellArena.maximumClusterLength`). Upstream has no limit, and some kilobytes of combining marks from a server use gigabytes of memory.

`Packages/TernKit/Tests/TernTermTests` tests the limit. `App/Tern/Terminal/README.md` lists what else a server can try. Read it again before each update.
