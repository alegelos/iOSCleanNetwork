# Changelog

## 1.0.5 — 2026-12-28

- Define a fixed consumer layout, DTO names and XCTest pattern in the iOS
  skill and guide, including migration and fixture bundle rules.
- Replace the User example with a single source target, composition, nested
  DTOs, JSON fixtures and two spies. The example still accepts SDK 1.0.4.
- The Swift runtime and public API are unchanged from 1.0.4.

## 1.0.4 — 2026-11-10

- Add an installable `ioscleannetwork` Agent Skill with one integration guide,
  a complete fictional User example, JSON fixtures and deterministic tests.
- Document skill installation and activation in Codex, Claude Code and GitHub
  Copilot, including installation in the application that consumes the SDK.
- Add a safe skill installer and portable bundle checks.
- Clarify SDK protocol and testing documentation without changing runtime
  behavior or public signatures.

The release includes `ioscleannetwork-skill-1.0.4.zip` and its SHA-256 checksum.
Install the SDK through SwiftPM using tag `1.0.4`; install the skill separately
as described in [README_AI.md](README_AI.md).
