# Changelog

## Unreleased

- Type database v71 support: 19-bit indices, 12-byte methods, functions stored as distances
- Lua runtime working inside the game: calls, fields, hooks, drawing and frame stages
- Hooks through a pointer, so they no longer need free space next to the code
- Build check that reads data only, before anything is written
- `re4lua`, a self test that puts everything back and detaches
