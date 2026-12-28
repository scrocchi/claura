# Changelog

All notable changes to this project are documented here. Versioning follows
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.7.0] — 2026-12-27

Native macOS app and engine. **Apple Silicon, macOS 14+.**

### Added

- Native generative engine (`claura-engine`) with five element presets, an
  instrument and weather ensemble, and musical cues for finished turns,
  questions and permission requests.
- Claura.app Studio: shared mix, per-session mixes, scenes and seeds.
- Terminal detection for any app (Terminal, iTerm2, Ghostty, VS Code, Warp,
  tmux, SSH) from the kernel process table, with the foreground agent,
  project and git branch. `claura watch` / `claura connect terminals` follow
  them in the background; per-app rules: agents, any command or off.
- Per-session mute and solo, app-wide profiles, procedural nature loops
  (birds, rain, surf, fire, wind) with levels, and a live wave display.
- Battery saver: reactive mode on battery or in Low Power Mode.

### Changed

- Hooks that run inside a terminal reuse that terminal's identifier, so
  hooks and detection are one session.
- Closing the Studio pauses the sound; reopening it resumes.

## [0.1.0] — 2026-05-28

Initial release. **macOS-only.**

### Added

- Hook-driven ambient audio for Claude Code sessions, with CPU-refreshed
  aliveness detection that survives long model thinking and cuts within ~10s
  of Escape or idle.
- `/claura:menu` slash command (`status`, `on`, `off`, `mute`, `set volume N`,
  `set sound NAME`).
- Lazy bootstrap that detects the standalone-prototype install at
  `~/.claude/audio/` and stays inert until the user clears the legacy hooks
  manually (see `docs/MIGRATION.md`).
- Root-mismatch killswitch that respawns the player after `claude plugin
  update`.
- User-dropped sounds at `${CLAUDE_PLUGIN_DATA}/sounds/*.mp3`.

### Not bundled

- No audio file ships in 0.1.0: `audio/birds.mp3` was cut because its
  provenance/license could not be verified for this release. Drop your own
  `.mp3` into `${CLAUDE_PLUGIN_DATA}/sounds/` and `/claura:menu set sound
  NAME` (filename without extension).

### Platform

- macOS only. Linux/Windows are planned for 0.2.0+.
