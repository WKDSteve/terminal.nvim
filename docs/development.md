# Development

The checks a change has to pass, and the tools behind them. All run from the repository root.

| Check | Command | Needs |
|---|---|---|
| Format | `stylua --check .` | [StyLua](https://github.com/JohnnyMorganz/StyLua) |
| Lint | `luacheck .` | [luacheck](https://github.com/lunarmodules/luacheck) |
| Specs | `scripts/test.sh` (`--file <part of a name>`, `--filter <text>`) | [testing.nvim](https://github.com/WKDSteve/testing.nvim), [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| Types | `scripts/luals-check.sh` | `lua-language-server`, lib.nvim, testing.nvim |
| Module map and layer rules | `nvim --headless -l scripts/gen_map.lua` | [docmap.nvim](https://github.com/WKDSteve/docmap.nvim) (dev dependency), lib.nvim |

lib.nvim, testing.nvim and docmap.nvim are found through `$LIB_NVIM_DIR`, `$TESTING_NVIM_DIR`,
`$DOCMAP_NVIM_DIR`, then `.deps/<name>`, then a sibling checkout. CI checks them out into `.deps/`.

## Types

`scripts/luals-check.sh` runs the language server over `lua/` and `TESTS/` and fails on any finding at
Warning level. The target is **zero**, and CI holds it there (step `luals` of the ubuntu leg, a pinned
`lua-language-server` release). Without the binary the script says that nothing was checked and exits
77 (the pipeline step counts as skipped), in GitHub Actions it exits 1. The library paths (Neovim's runtime,
lib.nvim, testing.nvim) differ per machine, so the script writes a throw-away config instead of
`.luarc.json` carrying them: `vim` is typed by Neovim's runtime library, `.luarc.json` declares no
globals. The specs' own globals (`describe`, `it`, the hooks) are
declared in `TESTS/support/busted_meta.lua`, which is never loaded.

## Module map

`scripts/gen_map.lua` is docmap.nvim's script with this repository's options at the bottom;
`.docmap.json` holds the facts about the tree. It writes `docs/map/` (ignored by git, derived output)
and exits non-zero on an error-level finding. CI does not run it: the **layer rules** in
`.docmap.json` are checked by running the script by hand. `terminal.core` does not reach into
`backends`, `bindings` or `status`, a backend does not know `bindings`, and `status` does not reach
into `backends`. Use `--check` only where a committed map exists; here there is none.

`doc-references-missing` is set to `info` on purpose: the autocommand groups in `docs/BINDINGS.md`
(`terminal.native`, `terminal.usrcmds`, ...) are names, not modules, and read as module references.
