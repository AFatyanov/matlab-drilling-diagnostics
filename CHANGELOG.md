# Changelog

All notable changes to `matlab-drilling-diagnostics` are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Note that the initial repository commit was labeled `v1.0.0` as an early synthetic demonstrator; `v0.2.0` resets release versioning to honest pre-1.0 research-prototype semantics after full physics, isolation, testing, and open-source stabilization.

## [0.2.1] - Unreleased

### Added

- Deterministic multi-seed benchmark helper (`run_benchmark_suite.m`) sweeping both the Perturbed Scenario and the **Control Scenario** quietly in memory (default `seeds = 1:20`) with per-seed records, micro-aggregated per-class and overall `Evaluation Metric` summaries, and total Control Scenario false positives (#10).
- Shared **Detection** table construction helper (`build_detection_table.m`) used across Level 1–3 detectors (#8) and shared verbosity helper (`is_verbose_logging.m`) across sub-modules (#9).
- Three new `matlab.unittest` suites: `ConfigExternalizationTest.m` (#8), `QuietModeAndDeadCodeTest.m` (#9), and `BenchmarkSuiteTest.m` (#10).
- Reproducible multi-seed synthetic benchmark summary (`seeds = 1:20`) in `README.md` (#10).

### Changed

- Externalized remaining Complication trigger, planned pipe **Connection**, and diagnostic plot thresholds into `get_default_config.m` (`config.triggers`, `config.connections`, `config.risk.thresholds`, `config.thresholds.packoff_index`) (#8).
- Enforced true quiet mode (`opts.verbose = false`) across `run_diagnostics_pipeline.m` and all sub-modules without mutating `results.config`, while preserving verbose defaults for standalone module calls (#9).

### Removed

- Removed unused configuration keys (`config.fluid.pv`, `config.fluid.yp`, `config.refs.HSI`, `config.thresholds.stuck_index`) and dead `drilling_data.complications_ground_truth` field (#9).

## [0.2.0] - Unreleased

### Added

- Domain terminology standard ([GLOSSARY.md](GLOSSARY.md)) and accepted Architecture Decision Records ([ADR-0001](docs/adr/0001-single-pass-pipeline-and-ground-truth-isolation.md), [ADR-0002](docs/adr/0002-scenario-perturbations-over-symptom-injection.md), [ADR-0003](docs/adr/0003-offline-batch-segmentation-and-matlab-only.md)).
- Callable, deterministic single-pass pipeline (`run_diagnostics_pipeline.m`) with explicit RNG seeding, in-memory mode, and custom output-directory export.
- Configurable physical **Scenario Perturbation** profiles (`overpressure_zone`, `weak_zone`, `poor_hole_cleaning`, `sticking_zone`) and nominal **Control Scenario** (`enable_perturbations = false`) for false-positive verification.
- Isolated post-diagnosis evaluation module (`evaluate_detections.m`) computing per-class and micro-averaged `TP`, `FP`, `FN`, `Precision`, `Recall`, and `F1` via 1-to-1 interval-overlap matching.
- Offline/batch contiguous-segment extractor (`extract_event_segments.m`) shared across Level 1–3 detectors.
- Seven `matlab.unittest` suites under `tests/` and GitHub Actions MATLAB CI (`.github/workflows/matlab-ci.yml`).
- Minimal open-source governance documentation (`LICENSE`, `CONTRIBUTING.md`, `SECURITY.md`, `CHANGELOG.md`).

### Changed

- Rewrote `calculate_mse.m`, `calculate_hydraulics.m`, and `calculate_hole_cleaning.m` to fix unit conversions (`MPa`, `g/cm^3`, `m^3`), separate MD friction from TVD hydrostatic ECD, and separate `Cuttings Capacity Threshold` from `Pack-off Index`.
- Repaired `trigger_complications.m` and `apply_sensor_response.m` for physically consistent directions (including SPP drop during gas influx and stationary sticking triggers) and safe datetime indexing.
- Enforced strict ground-truth isolation in `run_diagnostics_pipeline.m` and `aggregate_detections.m` (recomputing diagnostic physics from post-response observed data and estimating `Severity` solely from observable features).
- Refactored Level 1–3 detectors to read all thresholds from `get_default_config.m`, extract all disjoint segments without early `break` statements, and emit explicit numeric `level` columns.
- Translated all remaining MATLAB comments, console logs, reports, and plots to English using canonical `GLOSSARY.md` terms.
- Upgraded `plot_diagnostics.m` to shade **Connection** and **Diagnostic Event** intervals cleanly without `data1..data4` legend artifacts, and regenerated `docs/images/*.png`.
- Updated `generate_report.m` to accept optional post-diagnosis `evaluation` metrics and distinguish `Risk Score` from `Evaluation Metric`.
- Rewrote `README.md` with honest offline/batch MATLAB-only scope, accurate v0.2.0 architecture, freshly generated figures, and reproducible MATLAB R2025a benchmark metrics.
- Added a historical status banner to `docs/matlab_drilling_physics_upgrade_spec.md` referencing `GLOSSARY.md` and `docs/adr/0001..0003.md`.

### Fixed

- Fixed initial `Hookload` buoyancy calculation at `t = 0` (`MudWeight` computed prior to `Hookload`) and replaced drifting `PitVolume` random walk with stationary mean-reverting AR(1) baseline noise.
- Fixed NaN propagation in rolling feature windows (`calculate_diagnostic_features.m`) and sign leakage between kick and losses risk indices.

## [1.0.0] - 2026-06-12

### Added

- Initial synthetic drilling diagnostics demonstrator in MATLAB (`run_full_diagnostics.m`, synthetic data generation, pipe connection masking, three-level heuristic/engineering/statistical detection, plotting, text report, and multi-format export).
- Subsequent prototype physics upgrade commit adding initial formation model, hydraulics, MSE, hole cleaning, and causal complication trigger modules.
