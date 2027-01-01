# Security Policy

## Scope

`matlab-drilling-diagnostics` is an offline, synthetic-data MATLAB research prototype with no network listeners, authentication services, external telemetry connectors, or third-party runtime dependencies.

## Supported Versions

| Version | Supported |
|---------|-----------|
| `0.2.x` | Yes |
| `< 0.2.0` / legacy `1.0.0` demonstrator | No |

## Reporting a Vulnerability

If you discover a security issue (for example, unsafe file-path handling, CI workflow misconfiguration, or code-execution hazards when parsing inputs):

1. **Do not** open a public issue with exploit details.
2. Report it privately using GitHub's **Security Advisories** ("Report a vulnerability") feature on `AFatyanov/matlab-drilling-diagnostics`, or contact the repository maintainer directly via GitHub.
3. Include a clear description of the issue, reproduction steps, and the affected file(s) or commit SHA.

Reports will be acknowledged and triaged on a best-effort basis, and fixes will be released in a subsequent patch or minor version.
