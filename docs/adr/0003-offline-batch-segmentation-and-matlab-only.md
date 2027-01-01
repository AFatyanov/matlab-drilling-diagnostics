---
status: accepted
---

# Offline Batch Segmentation and MATLAB-Only Support

We standardize Level 1–3 detectors on offline/batch contiguous-segment extraction over boolean condition masks (removing single-event `break` statements and ad-hoc `±30` lookahead loops), and explicitly scope the project to standard MATLAB (R2020a+, zero toolboxes) without claiming GNU Octave compatibility.

## Considered Options

- **Real-time streaming state machine**: Needed for live WITSML rig feeds, but out of scope for a 15-minute synthetic research prototype.
- **GNU Octave compatibility**: Requires rewriting `table`, `datetime`, `NaT`, `yyaxis`, `categorical`, and `jsonencode` calls across the entire codebase for no practical benefit.
- **Offline batch segmentation + MATLAB-only (chosen)**: Keeps the code compact, deterministic, and testable via `matlab.unittest` and GitHub Actions (`matlab-actions`).

## Consequences

- Documentation must state clearly that detection runs in offline/batch mode on synthetic data and requires MATLAB (not GNU Octave).
- All detector thresholds and aggregation weights are read from `get_default_config.m` rather than hard-coded.
