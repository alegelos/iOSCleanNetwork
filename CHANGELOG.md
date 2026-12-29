# Changelog

## 1.1.1 — 2026-12-29

**Changed**

- Use one typed provider error per module in the skill, guide and User example.
  Map failures in a shared initializer and restrict spy failures to that type.
- Select `.httpFailure` through the module's Setup protocol. Test the HTTP 500
  status and body and cover all seven error mapping branches.
- Preserve the error type callers handle during migrations. Decode an existing
  model directly when the host already decodes the same response and every
  field maps one to one.

**Note**

- The SDK's `Sources/` are unchanged. The example still accepts SDK 1.1.0.

## 1.1.0 — 2026-12-29

**Added**

- Set `failureReporting` to `.httpFailure` on a Setup to receive `HttpFailure`
  with the exact status, body, response and matching `ApiErrors` value.
  Both SDK sessions refresh once on either form of unauthorized error when
  using the token refresh helper.
- Send DELETE requests with `HttpMethod.delete`.
- Plan responses with `MockedURLSession.enqueue` and inspect `receivedRequests`.
- Add SDK tests and CI for the default Xcode toolchain and Xcode 16.0.

**Changed**

- Expose feature spies through the example's service spy. Its XCTest assertion
  adds repeated counts and checks unlisted methods and providers for zero calls.
- Compare recorded requests in fixture tests and test a planned HTTP 500
  separately from a spy failure. Update the integration skill and guide.
- Lower the Swift tools requirement to 6.0 for the package and User example.
- Declare macOS 12 as the minimum for the SDK's async URLSession API when
  building on macOS. The iOS deployment target remains iOS 15.
- `MockedURLSession` now builds the request before responding and propagates
  request construction errors. Its default fixture response has status 200
  and the request URL. An absent URL or invalid response throws `.invalidUrl`.

**Note**

- Exhaustive switches over `HttpMethod` without a default must handle `.delete`.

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
