# MATLAB Drilling Diagnostics

A physics-informed synthetic benchmark and offline/batch MATLAB research prototype for simulating downhole drilling complications and evaluating a three-level diagnostic pipeline.

> **Scope & Compatibility:** This repository is a **synthetic benchmark and offline/batch research prototype** written in core MATLAB (**R2020a or newer**, zero external toolboxes). It is **not** compatible with GNU Octave and is **not** real-time WITSML or production rig monitoring software.

## Overview

`matlab-drilling-diagnostics` generates deterministic 5-day synthetic drilling time series (480 samples at 15-minute resolution across 15 surface and wellbore channels), computes simplified wellbore hydraulics, hole cleaning, and Teale's (1965) Mechanical Specific Energy (`MSE`), triggers physical downhole **Complications** from engineering criteria, and evaluates a three-level **Diagnostic Event** pipeline strictly isolated from simulator ground truth.

Key capabilities in `v0.2.0`:

- **Deterministic, callable pipeline:** `run_diagnostics_pipeline(config, opts)` with explicit RNG seeding (`config.simulation.random_seed`) and in-memory or custom-directory execution.
- **Physical Scenario Perturbations & Control Scenario:** Configurable physical formation/operating perturbations drive wellbore state across engineering thresholds to trigger all four canonical classes (`kick`, `losses`, `packoff`, `stuck`), while disabling perturbations (`enable_perturbations = false`) runs a nominal **Control Scenario** for false-positive verification ([ADR-0002](docs/adr/0002-scenario-perturbations-over-symptom-injection.md)).
- **Strict ground-truth isolation:** Diagnostic modules recompute `ECD`, `Cuttings Load`, `Pack-off Index`, and `MSE` strictly from post-response observed surface data, estimate `Severity` solely from observable features, and isolate ground-truth comparison inside `evaluate_detections.m` ([ADR-0001](docs/adr/0001-single-pass-pipeline-and-ground-truth-isolation.md)).
- **Planned Connection masking:** Planned pipe **Connections** (binary rig state: *Drilling* vs *Connection*) are detected and excluded from baselines and detectors to suppress connection-induced false positives.
- **Zero-toolbox MATLAB + automated test suite:** Runs headlessly in core MATLAB R2020a+ with 7 `matlab.unittest` suites and GitHub Actions CI ([ADR-0003](docs/adr/0003-offline-batch-segmentation-and-matlab-only.md)).

## Architecture

The workflow executes as a single-pass offline/batch pipeline ([ADR-0001](docs/adr/0001-single-pass-pipeline-and-ground-truth-isolation.md)):

```text
get_default_config -> generate_formation_model -> generate_synthetic_drilling
        |
        v
detect_connections (Drilling vs Connection mask)
        |
        v
[Simulation Stage]  calculate_hydraulics -> calculate_hole_cleaning -> calculate_mse
        |
        v
trigger_complications (ground truth) -> apply_sensor_response (observed channels)
        |
        v
[Diagnostic Stage - Ground-Truth Isolated]
calculate_hydraulics -> calculate_hole_cleaning -> calculate_mse (recomputed from observed data)
        |
        v
calculate_diagnostic_features -> Level 1 / Level 2 / Level 3 batch detectors
        |
        v
aggregate_detections (canonical Diagnostic Events + observable Severity + Risk Score [0-100])
        |
        +--> evaluate_detections (post-diagnosis offline Evaluation Metrics vs ground truth)
        +--> plot_diagnostics + generate_report + 8-artifact export
```

### Three-Level Detection & Risk Scoring

All three detectors run offline/batch contiguous-segment extraction (`extract_event_segments.m`) using thresholds from `get_default_config.m` ([ADR-0003](docs/adr/0003-offline-batch-segmentation-and-matlab-only.md)):

- **Level 1 (`detect_events_level1.m`):** Heuristic rules on observable surface channels (Pit Volume trend, Gas, SPP deviation, Torque z-score, ROP, Hookload overpull).
- **Level 2 (`detect_events_level2.m`):** Engineering margin and hole-cleaning checks (`ECD - Pore Pressure`, `Fracture Gradient - ECD`, `Pack-off Index`, stuck-pipe risk index).
- **Level 3 (`detect_events_level3.m`):** Multi-signal statistical voting (z-scores, trends, MSE ratio).
- **Aggregation (`aggregate_detections.m`):** Transitively merges overlapping **Detections** of the same canonical class (`kick`, `losses`, `packoff`, `stuck`), estimates observable **Severity** in `[0, 1]` from `features_data` alone, and computes weighted **Risk Score** in `[0, 100]` (`weights = [0.25, 0.40, 0.20, 0.15]` for `[L1, L2, L3, Severity]`).

> **Important Distinction:** **Risk Score** (`[0, 100]`) measures aggregate observable evidence intensity and detector agreement; it is **not** detection accuracy. Offline validation performance is reported strictly through post-diagnosis **Evaluation Metrics** (`TP`, `FP`, `FN`, `Precision`, `Recall`, `F1`) from `evaluate_detections.m`. See [GLOSSARY.md](GLOSSARY.md).

## Diagnostic Figures

Generated directly in headless MATLAB R2025a from the default Perturbed Scenario (`random_seed = 42`, `enable_perturbations = true`):

### Drilling Diagnostics Time Series

![Drilling Diagnostics Time Series](docs/images/diagnostic_timeseries.png)

*Six-panel overview of observed drilling signals, recomputed `ECD` vs. Pore Pressure and Fracture Gradient, and Annular Cuttings Load / Pack-off Index. Light-gray bands mark detected pipe **Connections**; translucent red bands mark aggregated **Diagnostic Events**.*

### Diagnostic Event Risk Timeline

![Diagnostic Event Risk Timeline](docs/images/risk_timeline.png)

*Top: **Risk Score** (`0–100`) per detected **Diagnostic Event** with Medium (40), High (65), and Critical (80) thresholds. Bottom: Detected event intervals by canonical class (`kick`, `losses`, `packoff`, `stuck`) with shaded **Connection** intervals.*

## Reproducible Benchmark Results (MATLAB R2025a)

The tables below are reproduced deterministically by running `run_diagnostics_pipeline` in MATLAB R2025a with `config.simulation.random_seed = 42` and post-diagnosis 1-to-1 interval-overlap matching (`tolerance = +/- 2 steps = +/- 30 min`).

### Perturbed Scenario (`enable_perturbations = true`, `random_seed = 42`)

**Detected Diagnostic Events:**

| Event Type | Start Time | End Time | Start MD (m) | Risk Score | Confidence | Observable Severity |
|------------|------------|----------|--------------|------------|------------|---------------------|
| `kick` | 2026-06-01 16:45 | 2026-06-01 20:00 | 2349.9 | 93.1 / 100 | high | critical (1.00) |
| `losses` | 2026-06-02 16:45 | 2026-06-02 20:00 | 2847.2 | 82.7 / 100 | high | critical (0.68) |
| `packoff` | 2026-06-03 18:45 | 2026-06-03 21:00 | 3369.2 | 86.6 / 100 | high | critical (0.80) |
| `stuck` | 2026-06-04 16:00 | 2026-06-04 19:00 | 3773.1 | 90.2 / 100 | high | critical (0.95) |

**Post-Diagnosis Evaluation Metrics (Perturbed Scenario, `seed = 42`):**

| Canonical Class | TP | FP | FN | Precision | Recall | F1 |
|-----------------|----|----|----|-----------|--------|----|
| `kick` | 1 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| `losses` | 1 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| `packoff` | 1 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| `stuck` | 1 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| **OVERALL (micro)** | **4** | **0** | **0** | **1.000** | **1.000** | **1.000** |

### Control Scenario (`enable_perturbations = false`, `random_seed = 42`)

Nominal drilling with 10 planned pipe **Connections** and zero triggered **Complications**:

| Canonical Class | TP | FP | FN | Precision | Recall | F1 |
|-----------------|----|----|----|-----------|--------|----|
| `kick` | 0 | 0 | 0 | 0.000 | 0.000 | 0.000 |
| `losses` | 0 | 0 | 0 | 0.000 | 0.000 | 0.000 |
| `packoff` | 0 | 0 | 0 | 0.000 | 0.000 | 0.000 |
| `stuck` | 0 | 0 | 0 | 0.000 | 0.000 | 0.000 |
| **OVERALL (micro)** | **0** | **0** | **0** | **0.000** | **0.000** | **0.000** |

*Note: Zero-division cases (no positives and no predictions) report `0.000` by convention so all metrics remain finite; the key Control Scenario verification criterion is **`FP = 0`** across all levels (`L1 = 0`, `L2 = 0`, `L3 = 0`). These synthetic benchmark metrics demonstrate internal pipeline consistency and must not be interpreted as field-validated accuracy on real rig data.*

## Quick Start

### Requirements

- **MATLAB R2020a or newer** (tested on MATLAB R2025a)
- **Zero external toolboxes** (core MATLAB only; headless `-batch` execution supported)
- **GNU Octave is not supported** ([ADR-0003](docs/adr/0003-offline-batch-segmentation-and-matlab-only.md))

### 1. Single-Command Full Run (writes to `output/`)

```matlab
addpath('matlab_diagnostics');
run_full_diagnostics
```

### 2. Callable Pipeline API (Perturbed & Control Scenarios)

```matlab
addpath('matlab_diagnostics');

% Perturbed Scenario in memory (no files written)
cfg = get_default_config();
cfg.simulation.random_seed = 42;
opts = struct('write_outputs', false, 'generate_plots', false, 'verbose', true);
results = run_diagnostics_pipeline(cfg, opts);
disp(results.evaluation.per_type);

% Control Scenario (verify zero false positives on nominal drilling)
ctrl_cfg = get_default_config();
ctrl_cfg.scenario.enable_perturbations = false;
ctrl_results = run_diagnostics_pipeline(ctrl_cfg, opts);
assert(ctrl_results.evaluation.overall.FP == 0);

% Export all 8 artifacts to a custom directory
export_opts = struct('write_outputs', true, 'output_dir', tempdir, 'generate_plots', true);
run_diagnostics_pipeline(cfg, export_opts);
```

### 3. Run the Automated Test Suite

Interactive MATLAB:

```matlab
addpath('matlab_diagnostics');
results = runtests('tests');
disp(table(results));
assertSuccess(results);
```

Headless CLI (macOS / Linux):

```bash
matlab -batch "addpath('matlab_diagnostics'); lastwarn(''); res = runtests('tests'); [w, ~] = lastwarn; disp(table(res)); assertSuccess(res); assert(isempty(w), ['Unexpected warning: ' w]);"
```

## Exported Artifacts

When `opts.write_outputs = true`, the pipeline writes 8 artifacts to `opts.output_dir` (default `output/`):

| Artifact | Description |
|----------|-------------|
| `raw_drilling_data.csv` | Post-response observed drilling time series (`480` samples × `15` parameters + `Time`) |
| `diagnostic_features.csv` | Computed observable engineering, physical, statistical, and composite diagnostic features |
| `detected_events.csv` | Table of aggregated canonical **Diagnostic Events** with `Risk Score`, `Severity`, and explanations |
| `drilling_diagnostics_results.mat` | Complete MATLAB `results` struct (excluding figure handles), including `evaluation` |
| `diagnostic_summary.txt` | Formatted English text summary report including Scenario Mode and `Evaluation Metric` table |
| `diagnostic_timeseries.png` | Six-panel diagnostic time-series figure with shaded **Connection** and **Diagnostic Event** intervals |
| `risk_timeline.png` | **Risk Score** and canonical event-class timeline figure |
| `events_for_web.json` | JSON serialization of detected **Diagnostic Events** |

## Repository Structure

```text
matlab_diagnostics/
├── run_full_diagnostics.m           # Single-command CLI/script entry point
├── run_diagnostics_pipeline.m       # Callable, deterministic 13-step single-pass pipeline
├── get_default_config.m             # Centralized simulation, physics, detector, risk & eval config
├── generate_formation_model.m       # Synthetic geological formation table (lithology & gradients)
├── generate_synthetic_drilling.m    # Synthetic drilling generator with Scenario Perturbations
├── detect_connections.m             # Planned pipe Connection masking (Drilling vs Connection)
├── calculate_hydraulics.m           # Annular velocity, friction/cuttings pressure loss, ECD
├── calculate_hole_cleaning.m        # Annular Cuttings Load, cleaning efficiency, Pack-off Index
├── calculate_mse.m                  # Teale (1965) axial + rotational Mechanical Specific Energy
├── trigger_complications.m          # Physical Complication trigger engine (simulator ground truth)
├── apply_sensor_response.m          # Physically signed surface sensor responses
├── calculate_diagnostic_features.m  # NaN-safe rolling baselines, z-scores, trends, risk indices
├── extract_event_segments.m         # Offline/batch contiguous-segment extraction helper
├── detect_events_level1.m           # Level 1 heuristic rule detector
├── detect_events_level2.m           # Level 2 engineering margin & hole-cleaning detector
├── detect_events_level3.m           # Level 3 statistical multi-signal voting detector
├── aggregate_detections.m           # Ground-truth-free transitive merging & Risk Score aggregation
├── evaluate_detections.m            # Isolated post-diagnosis 1-to-1 interval-overlap evaluator
├── plot_diagnostics.m               # Publication-ready headless English figures
└── generate_report.m                # English diagnostic & Evaluation Metric summary report

tests/
├── PhysicsModelsTest.m              # Analytical MSE, hydraulics MD/TVD separation, hole cleaning
├── ControlScenarioTest.m            # Initial hookload buoyancy, stationary pit noise, nominal run
├── ComplicationsPerturbationsTest.m # Trigger criteria, sensor directions, configurable profiles
├── DetectorsAndIsolationTest.m      # NaN safety, ground-truth isolation, post-response physics
├── EvaluationMetricsTest.m          # Tolerance boundaries, 1-to-1 greedy matching, stuck mapping
├── PipelineSmokeTest.m              # In-memory execution, seed determinism, custom output dir
└── OutputsAndLocalizationTest.m     # Zero Cyrillic, report metrics, plot legends, 8-artifact check
```

## Documentation & Governance

- [GLOSSARY.md](GLOSSARY.md) — Canonical domain vocabulary (Distinguishing `Complication`, `Detection`, `Diagnostic Event`, `Risk Score`, and `Evaluation Metric`)
- Architecture Decision Records:
  - [ADR-0001: Single-Pass Pipeline and Ground-Truth Isolation](docs/adr/0001-single-pass-pipeline-and-ground-truth-isolation.md)
  - [ADR-0002: Scenario Perturbations Over Fixed-Window Symptom Injection](docs/adr/0002-scenario-perturbations-over-symptom-injection.md)
  - [ADR-0003: Offline Batch Segmentation and MATLAB-Only Support](docs/adr/0003-offline-batch-segmentation-and-matlab-only.md)
- [CONTRIBUTING.md](CONTRIBUTING.md) — Development workflow, testing standards, and PR expectations
- [SECURITY.md](SECURITY.md) — Security reporting policy and scope
- [CHANGELOG.md](CHANGELOG.md) — Release history (`v0.2.0` and earlier `v1.0.0` demonstrator)
- [LICENSE](LICENSE) — MIT License

## Limitations & Out of Scope

1. **Synthetic data only:** All benchmark runs use simplified synthetic trajectories and empirical hydraulics coefficients; thresholds must be calibrated against real well logs before field deployment.
2. **Offline/batch processing:** Detectors operate on complete time-series arrays (15-minute sampling) rather than real-time streaming WITSML feeds.
3. **Single-pass non-coupled simulation:** Cuttings accumulation and ECD changes do not dynamically feed back into ROP or torque inside a coupled step-by-step solver ([ADR-0001](docs/adr/0001-single-pass-pipeline-and-ground-truth-isolation.md)).
4. **Binary rig-state model:** Rig operations are modeled strictly as *Drilling* vs. *Connection*; tripping, reaming, cementing, and BHA-specific states are not modeled.
5. **No machine learning or forecasting:** Detectors identify ongoing anomaly intervals using transparent heuristic, engineering, and statistical rules rather than predictive ML models.
6. **MATLAB only:** Requires MATLAB R2020a+; GNU Octave is explicitly out of scope ([ADR-0003](docs/adr/0003-offline-batch-segmentation-and-matlab-only.md)).
