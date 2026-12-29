# iOSCleanNetwork

A small Swift networking SDK for applications that keep endpoint configuration,
transport models and domain models separate. Use the same provider with a real
session in production and JSON fixtures in tests.

Requires **Swift 6.0+** and **iOS 15+**. All examples use fictional users and
`example.com`; they do not call a working service.

## Start here

- **Integrating with an AI agent:** install the
  [CleanNetwork plugin](https://github.com/alegelos/CleanNetworkPlugin) for Codex
  or Claude Code, then use it in your consuming project.
  [Installation and first request](README_AI.md#install-the-plugin-recommended).
  Copilot users can [install the standalone skill](README_AI.md#install-the-standalone-skill-alternative).
- **Integrating by hand:** read the [integration guide](skills/ioscleannetwork/references/integration.md)
  and the [complete User example](skills/ioscleannetwork/assets/UserExample/).
- **Changing this SDK:** read [AGENTS.md](AGENTS.md).

The integration guide is the canonical technical reference for both workflows.
It ships inside the skill so its instructions and example remain available when
the skill is installed outside this repository.

## Installation

Add the package to your application's Swift package dependencies:

```swift
.package(url: "https://github.com/alegelos/iOSCleanNetwork", from: "1.1.0")
```

Add the runtime product to the target that implements your providers:

```swift
.product(name: "iOSCleanNetwork", package: "iOSCleanNetwork")
```

Add the test support product to your test target:

```swift
.product(name: "iOSCleanNetworkTesting", package: "iOSCleanNetwork")
```

In Xcode, use **File > Add Package Dependencies**, then select the appropriate
product for each target. Keep your existing dependency if the SDK is already
integrated. These examples use the API available in **1.1.0**; check the version
resolved by your app before adapting them.

## How an integration fits together

| Part | Responsibility | Example |
| --- | --- | --- |
| Domain model | Values used by the feature | `User`, `NewUser` |
| Domain protocol | Operations with domain inputs and outputs | `UserProviderProtocol` |
| Setup | URL, method, headers, query and encoded body | `UserAPISetup` |
| Request DTO | The API's request payload shape | `CreateUserRequestDTO` |
| Response DTO | The API's response payload shape and `.domain` mapping | `UserResponseDTO` |
| Provider | Convert input, execute with an injected session, decode and map | `UserAPIProvider` |
| Test session | Record requests and return fixtures or planned responses | `MockedURLSession` |

The SDK supplies the protocols, `URLSession` integration, HTTP validation,
optional unauthorized retry helper and test utilities. You implement the
feature-specific types above in your app. There is no automatic code generator
inside the Swift runtime.

The [User example provider](skills/ioscleannetwork/assets/UserExample/Sources/UserExample/Data/APIs/UserAPI/UserAPIProvider.swift)
demonstrates two operations on the same API:

```swift
// The feature works with Domain values.
let user = try await provider.getUser(id: 1)
let createdUser = try await provider.createUser(NewUser(name: "Sam"))
```

The example has one source target, `UserExample`. Domain imports only Foundation.
The provider converts `NewUser` to `UserAPISetup.CreateUserRequestDTO`. The Setup
encodes the POST body. Both operations use `session.data(for:)`, decode
`UserAPISetup.UserResponseDTO` and return `responseDTO.domain`. The GET has no
body.

Use the example's Domain, Data and Composition folders inside the owning target
and its test layout in the unit-test target. For migrations, place the new code
beside the current networking layer and check the
[migration rules](skills/ioscleannetwork/references/integration.md#migrating-an-endpoint-the-host-already-calls)
before connecting callers.

## JSON fixtures and tests

The test-only Setup extension selects a JSON file for each case. The example
processes `Data/Providers/UserAPI/Jsons` as SwiftPM test resources and overrides
the default `.main` bundle with `.module`.

[UserAPIProviderTests.swift](skills/ioscleannetwork/assets/UserExample/Tests/UserExampleTests/Data/Providers/UserAPI/UserAPIProviderTests.swift)
contains six XCTest cases. Two inspect `try setup.request` for the URL, method,
headers and body. Two run the real provider with `MockedURLSession()` and
compare the complete Domain value, the recorded request and the invocation
counts. The POST test also checks the body bytes. A planned HTTP 500 reaches
the caller as a typed error with the original status and body. An injected
spy error stops the call before it reaches the provider.
[ProviderFailureMappingTests.swift](skills/ioscleannetwork/assets/UserExample/Tests/UserExampleTests/Data/Providers/ProviderFailureMappingTests.swift)
adds seven error mapping tests for a total of thirteen.

`UserExampleServiceProviderSpy` exposes the feature spy as `service.user`.
Its strict XCTest assertion adds repeated expectations and checks every
method, expecting zero calls for omissions. Each provider has its own
`MockedURLSession` with `receivedRequests` and `enqueue` for planned responses.

See the [testing guidance](skills/ioscleannetwork/references/integration.md#tests)
for fixture bundles, request assertions and spies.

## Run the example

From this SDK checkout, on macOS 14+ with a Swift 6.0+ toolchain:

```sh
IOS_CLEAN_NETWORK_PATH="$PWD" swift test \
  --package-path skills/ioscleannetwork/assets/UserExample \
  --triple "$(uname -m)-apple-macosx14.0"
```

This runs the shared code on macOS. If Command Line Tools build a dependency
for an older macOS target despite the explicit triple, use full Xcode as
described below. Run the simulator separately for iOS validation.

For an iOS simulator, open the example's `Package.swift` in Xcode, select the
`UserExample` scheme and an available iOS simulator, then run the tests. Without
`IOS_CLEAN_NETWORK_PATH`, the example resolves the public package from 1.1.0.
Set that variable when validating changes in a local SDK checkout.

If a full Xcode installation is not your selected toolchain, prefix terminal
commands with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` (adjust
the path for your installation).

## Authentication and limits

Authentication is supplied by your application. For token-based APIs,
`dataWithUnauthorizedRefreshRetry(apiAccessProvider:buildEndpoint:)` can obtain
a token, rebuild the Setup after a forced refresh and retry once after
`ApiErrors.unauthorized` or an `HttpFailure` with status 401. This includes errors
from the initial token request. The helper does not implement token storage or
an OAuth flow.

By default, non-2xx HTTP responses throw the existing `ApiErrors` values.
Consumers that need the status code and the error body can set the Setup's
`failureReporting` to `.httpFailure`. Catch `HttpFailure` to read `statusCode`,
`body`, `response` (including headers) and the corresponding `apiError`.

The integration pattern uses a module protocol to select `.httpFailure` for
all its Setups. Providers expose a single typed error to callers.

The current `HttpMethod` cases are GET, POST, PUT, PATCH and DELETE. Inspect the installed
SDK before requesting other verbs. Decoder configuration, empty responses and
API-specific error bodies remain the consumer's responsibility. The
[integration guide](skills/ioscleannetwork/references/integration.md) describes
these boundaries and the exact contracts.

## AI-assisted integration

Installing the Swift package does **not** install instructions into an agent.
For Codex and Claude Code, install the
[CleanNetwork plugin](README_AI.md#install-the-plugin-recommended) to make the
integration guides, examples and testing workflow available to your agent.
One installation includes both the iOS and Android skills. Start a new session
in your consumer project and explicitly select the iOS skill for your first
request. The plugin is optional and the SDK dependency is installed separately.

For Copilot or a project-local setup, use the
[standalone skill](README_AI.md#install-the-standalone-skill-alternative).
The skill uses the open
[Agent Skills format](https://agentskills.io/specification); discovery and
invocation depend on the agent client. An instruction file improves context;
compilation, tests and review establish whether generated code is correct.
