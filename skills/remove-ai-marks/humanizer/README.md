# humanizer-ru (vendored)

Vendored, unmodified rule set and linter from
[smixs/humanizer-ru](https://github.com/smixs/humanizer-ru) (v1.7, commit ff990df), MIT License,
Copyright (c) 2026 Serge Shima. See `LICENSE` in this folder.

| File | What it is |
| --- | --- |
| `RULES.md` | The upstream `SKILL.md` (process: audit, edit, check; hard bans; voice; output format) |
| `references/patterns.md` | 38 patterns of AI-style Russian prose with markers and fixes |
| `knowledge/corrections.md` | Upstream feedback log (rules that override defaults, never hard bans) |
| `scripts/lint.py` | Deterministic linter, stdlib only. `py -3 scripts\lint.py <file>`; exit 1 = ERROR found |

Upstream says its skill is not for writing text from scratch; here it is used as the editing
step of this fork's Write and Rework flows (see `../SKILL.md`).
