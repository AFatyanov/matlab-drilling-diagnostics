# Contributing to MATLAB Drilling Diagnostics

Thank you for your interest in contributing to `matlab-drilling-diagnostics`.

## Project Scope & Constraints

Before opening an issue or pull request, please review the domain vocabulary and accepted architectural decisions:

- [GLOSSARY.md](GLOSSARY.md) — Use canonical terms (`Complication`, `Scenario Perturbation`, `Control Scenario`, `Connection`, `Detection`, `Diagnostic Event`, `Risk Score`, `Evaluation Metric`) in code, tests, and documentation.
- [ADR-0001](docs/adr/0001-single-pass-pipeline-and-ground-truth-isolation.md) — Maintain strict ground-truth isolation: diagnostic modules (`calculate_diagnostic_features`, `detect_events_level1..3`, `aggregate_detections`) must never access simulator `complications`.
- [ADR-0002](docs/adr/0002-scenario-perturbations-over-symptom-injection.md) — Drive complications through physical **Scenario Perturbations** rather than fixed-window symptom hacks.
- [ADR-0003](docs/adr/0003-offline-batch-segmentation-and-matlab-only.md) — Keep core MATLAB compatibility (**R2020a+**, zero external toolboxes); GNU Octave support is out of scope.

## Local Development & Verification

1. Fork the repository and create a focused feature or bug-fix branch.
2. Write all source code, comments, console messages, tests, and documentation in English.
3. Keep all thresholds and configurable parameters in `matlab_diagnostics/get_default_config.m` rather than hard-coding magic constants.
4. Add or update `matlab.unittest` tests in `tests/` covering your changes.
5. Run the full test suite and verify **zero failures and zero warnings**:

```bash
matlab -batch "addpath('matlab_diagnostics'); lastwarn(''); res = runtests('tests'); [w, ~] = lastwarn; disp(table(res)); assertSuccess(res); assert(isempty(w), ['Unexpected warning: ' w]);"
```

6. Do not commit generated artifacts under `output/`. Only regenerate `docs/images/*.png` when intentionally updating documented figures via a reproducible default-seed run (`random_seed = 42`).

## Pull Requests

- Keep pull requests focused on a single topic or issue.
- Include a brief summary of behavior changes and confirmation that all MATLAB unit tests pass without warnings.
- Every pull request is validated automatically by GitHub Actions (`.github/workflows/matlab-ci.yml`).
