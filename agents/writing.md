# Writing docs, tasks, and prose

Writing docs follows `.claude/skills/google-style/SKILL.md`, and the rules below.

- `README.md` is for people who use the package: what it provides, a status table, a
  quick start, concepts, benchmark highlights, and links. Layout, pins, process, tasks,
  and rules for agents go in `docs/`, or in `AGENTS.md` and `agents/` (2026-10-15).
- Keep task references, agent instructions and history out of user guides.
  Record open work and unverified explanations in tasks.
- Keep each fact in one place and link to it elsewhere. `CHANGELOG.md` names the Goose
  compiler each tag was built with.
- Describe limitations plainly.
- Keep `docs/decisions.md` short and organized by topic. Edit the current choice
  and reason in place. Move superseded rationale worth retaining to
  `docs/decision-history.md` with its date. Keep plans in tasks and release
  chronology in the changelog. Update affected architecture and API docs together.
