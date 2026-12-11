# Changelog

All notable changes to the viva skills are recorded here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Each section is the date the change merged (YYYY-MM-DD, Europe/London). Skill versions are in each `SKILL.md` (`metadata.version`).

## 2026-12-11

### Changed

- `viva` 0.7.3 expands the optional before-you-post step. It now prompts for a concise high-level map in the author's own words: Summary (why + what), Key parts (bullets), Decisions (including the least-sure one), and Look here (targeted spots that need focused understanding or review). It still assembles only what the user wrote (fitting any repo template), adds the AI disclosure trailer, and never posts unless asked. Trigger phrases now include `/viva prep`. The log format is unchanged. Why: line-by-line review does not scale with AI-generated diffs; a short author-owned map gives reviewers a practical entry point and forces the author to align their understanding before posting ([#58](https://github.com/adamsuk/viva-skills/pull/58)).

## 2026-12-09

### Changed

- The README Versioning section now says every `v*` tag has an immutable GitHub Release and shows how to check it with `gh release verify v0.7.2`. Docs only ([#45](https://github.com/adamsuk/viva-skills/issues/45), piece 3 of #37).
