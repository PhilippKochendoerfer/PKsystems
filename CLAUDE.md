# PKsystems

Graphical surfaces (desktop, mobile, terminal) and apps for
OpenComputers 1.8.8 on Minecraft 1.12.2, built on OpenOS.

## Read first
- `docs/decisions.md` — what currently applies. Do not contradict it;
  if something should change, propose it instead.
- Ideas and open questions are GitHub issues labeled `idea` or
  `question`, grouped under one parent issue per building block.

## Rules
- All repository content is in English.
- One folder per package, each with its own version and description file.
- Tested states get git tags named `<package>-v<version>`.
- Never commit Ocelot save states.
- Never change OpenOS files; hook into OpenOS only at runtime (D11).
- Nothing is recorded as a decision unless the user decided it.
- When stating facts about OpenComputers or OpenOS, say how they are
  known: read in source (which version), tested in Ocelot, or tested
  in game.
