# AGENTS.md

KOReader user patches. Each patch is one Lua file that users copy into `koreader/patches/`.

## Patches

- Name a patch `2-<name>.lua` and put its settings in constants at the top of the file.
- Give each patch a row in the `README.md` table and a section of its own.
- Don't write code comments.
- Lint before committing:
  `nix shell nixpkgs#luajitPackages.luacheck -c luacheck --std luajit --globals G_reader_settings G_defaults --no-max-line-length <patch>.lua`

## Writing prose

Write plainly for a reader who knows KOReader but not the details. Say what is true now, not
what changed, and cut anything the code already says.

## Commits

Use Conventional Commits: `<type>(<scope>): <subject>`, with type `feat`, `fix`, `chore`,
`refactor`, `docs` or `test`. Use the patch name as the scope, for example
`fix(profiles-chapter-end): wait until the device is online`. Write the subject in the
imperative mood, lowercase and under 72 characters, and add a body when the reason is not
obvious. Keep one change per commit.
