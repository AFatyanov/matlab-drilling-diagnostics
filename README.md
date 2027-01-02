# MATLAB Drilling Diagnostics

[![MATLAB CI](https://github.com/AFatyanov/matlab-drilling-diagnostics/actions/workflows/matlab-ci.yml/badge.svg?branch=main)](https://github.com/AFatyanov/matlab-drilling-diagnostics/actions/workflows/matlab-ci.yml)
[![MATLAB R2020a or newer](https://img.shields.io/badge/MATLAB-R2020a%2B-0076A8)](#quick-start)
[![Latest release](https://img.shields.io/github/v/release/AFatyanov/matlab-drilling-diagnostics)](https://github.com/AFatyanov/matlab-drilling-diagnostics/releases/latest)
[![MIT license](https://img.shields.io/badge/license-MIT-247A50)](LICENSE)

**A physics-informed, open-source MATLAB benchmark for detecting drilling complications in synthetic data.**

How can you tell a kick from a change in routine drilling operations? Simulate five days of drilling, inspect the signals around each event, and compare the detections with the simulator's event log. The benchmark covers **kicks, lost circulation, pack-off, and stuck pipe**.

[Quick start](#quick-start) · [Engineering models](#engineering-models) · [Benchmark results](#benchmark-results) · [Research opportunities](#research-opportunities) · [Citation](#citation)

![Risk scores and detection intervals for a kick, lost circulation, pack-off, and stuck pipe over five simulated days](docs/images/risk_timeline.png)

*The reference run detects four events. The upper panel shows the Risk Score for each event, with thresholds at 40, 65, and 80. The lower panel shows when each event was detected. Gray bands mark planned pipe connections.*

> **Scope** — This offline research prototype uses synthetic data. Its results describe controlled simulations. Field use would require calibration and independent validation on real well data.

## Why this project?

Labeled drilling records can be hard to share. Drawing on 15 years of industry experience, Anton Fatyanov developed this project to make specialized drilling knowledge accessible through open code and reproducible experiments. You can trace a change in formation properties through the simulated sensor response to the rule that raised an alert, without needing proprietary well logs.

- **Drilling engineers** can relate changes in pit volume, standpipe pressure, and torque to downhole conditions.
- **Researchers and data scientists** can compare detection rules against known event intervals and measure false alarms on a control run.
- **Educators and students** can change one operating parameter at a time and inspect the resulting pressure margins and drilling signals.

## Quick start

Use **MATLAB R2020a or later** with no additional toolboxes. The examples below were tested in R2025a. GNU Octave is unsupported.

Download and extract the [latest release](https://github.com/AFatyanov/matlab-drilling-diagnostics/releases/latest) or clone the repository. Set the MATLAB current folder to the repository root.

### Run the benchmark in memory

```matlab
addpath('matlab_diagnostics');
results = run_diagnostics_pipeline();
disp(results.evaluation.overall);
```

The default run uses `config.simulation.random_seed = 42` and generates **480 samples at 15-minute intervals across 15 channels**. Expect `TP = 4`, `FP = 0`, and `FN = 0`. Inspect `results.final_events` for event times and explanations, or `results.evaluation.per_type` for class-level metrics. This call leaves the results in memory and writes no files.

### Generate figures and reports

```matlab
addpath('matlab_diagnostics');
run_full_diagnostics
```

This script closes open figures and writes [eight files](#exported-artifacts) to `output/`. Open `diagnostic_timeseries.png` to inspect the signals or `diagnostic_summary.txt` to read the event report.

### Compare with a control run

Keep the seed fixed and disable only the physical scenario perturbations. Planned pipe connections remain in both runs. Check whether the detector raises any false alarms during nominal drilling.

```matlab
addpath('matlab_diagnostics');
cfg = get_default_config();
cfg.simulation.random_seed = 42;
opts = struct('write_outputs', false, 'generate_plots', false, 'verbose', true);
results = run_diagnostics_pipeline(cfg, opts);
disp(results.evaluation.per_type);

ctrl_cfg = cfg;
ctrl_cfg.scenario.enable_perturbations = false;
ctrl_results = run_diagnostics_pipeline(ctrl_cfg, opts);
assert(isempty(ctrl_results.complications));
assert(ctrl_results.evaluation.overall.FP == 0);
```

<details>
<summary>Export the perturbed run to a separate directory</summary>

Reuse `cfg` from the example above. The pipeline creates the directory if needed.

```matlab
export_opts = struct('write_outputs', true, 'output_dir', tempname, 'generate_plots', true);
exported = run_diagnostics_pipeline(cfg, export_opts);
disp(exported.output_dir);
```

</details>

## Engineering models

The simulator changes formation or operating conditions. Engineering criteria determine when a Complication occurs. The sensor model then modifies the simulated measurements. This lets you inspect the chain of evidence for each class.

| Complication | Simulated conditions | Signals to inspect |
|---|---|---|
| Kick (`kick`) | Formation pressure exceeds circulating pressure | Pit gain, rising gas, falling standpipe pressure |
| Lost circulation (`losses`) | Circulating pressure exceeds the fracture limit | Pit loss and falling standpipe pressure |
| Pack-off (`packoff`) | Cuttings accumulation restricts flow | Rising torque and standpipe pressure, falling penetration rate |
| Stuck pipe (`stuck`) | Mechanical obstruction or differential sticking | Increased hookload and torque, loss of penetration |

### From measurements to diagnostic features

| Model | What it computes |
|---|---|
| [Wellbore hydraulics](matlab_diagnostics/calculate_hydraulics.m) | Annular velocity, friction and cuttings pressure losses, and equivalent circulating density (ECD). Friction uses measured depth (MD), while the ECD conversion uses true vertical depth (TVD). |
| [Hole cleaning](matlab_diagnostics/calculate_hole_cleaning.m) | Cuttings load, cleaning efficiency, and a pack-off index |
| [Mechanical specific energy](matlab_diagnostics/calculate_mse.m) | Axial and rotational energy per unit rock volume in MPa using [Teale's formulation](#scientific-reference). MSE is undefined outside active drilling. |
| [Diagnostic features](matlab_diagnostics/calculate_diagnostic_features.m) | Pressure margins, rolling baselines, trends, z-scores, and composite risk indices |

The diagnostic inputs include simulated surface measurements and formation information. The model expresses `PorePressure` and `FractureGradient` as equivalent densities (g/cm³) so they can be compared with ECD. For example, the loss detector can combine a low fracture margin with a falling pit volume. The detectors have no access to the simulator's event labels.

## Architecture

```mermaid
flowchart TD
    A[Formation and operating conditions] --> B[Synthetic drilling data]
    B --> C[Identify connections and compute wellbore physics]
    C --> D[Trigger simulated complications]
    D --> E[Apply sensor responses]
    E --> F[Recompute physics and extract features]
    F --> G[Level 1 - Heuristic rules]
    F --> H[Level 2 - Engineering checks]
    F --> I[Level 3 - Statistical voting]
    G --> J[Merge detections and score events]
    H --> J
    I --> J
    J --> K[Evaluate detected events]
    D -. Ground truth .-> K
    J --> L[Plots and event exports]
    K --> M[Summary report]
```

The [callable pipeline](matlab_diagnostics/run_diagnostics_pipeline.m) processes the full time series in one pass. After the sensor response, it recomputes ECD, cuttings load, the pack-off index, and MSE. Planned connections are excluded from detector baselines and event detection. The evaluator compares the final events with the simulator log only after detection.

### Three detection levels

All three detectors use [configurable thresholds](matlab_diagnostics/get_default_config.m) and [extract contiguous event intervals](matlab_diagnostics/extract_event_segments.m).

| Level | Evidence used |
|---|---|
| [1 · Heuristic rules](matlab_diagnostics/detect_events_level1.m) | Pit volume trends, gas, standpipe pressure (SPP) deviations, torque z-scores, rate of penetration (ROP), and hookload overpull |
| [2 · Engineering checks](matlab_diagnostics/detect_events_level2.m) | ECD relative to pore pressure and fracture gradient, the pack-off index, and stuck-pipe risk |
| [3 · Statistical voting](matlab_diagnostics/detect_events_level3.m) | Agreement across multiple signals, including z-scores, trends, and changes in MSE relative to its baseline |

[Aggregation](matlab_diagnostics/aggregate_detections.m) merges overlapping detections of the same class, including chains of overlaps. It estimates Severity on a 0–1 scale from diagnostic features. The default **Risk Score** weights mean confidence at levels 1, 2, and 3 by 25%, 40%, and 20%, respectively, and Severity by 15%.

The 0–100 Risk Score ranks the strength of the evidence for an event. The default thresholds are 40 (medium), 65 (high), and 80 (critical). A score of 90 does **not** imply a 90% probability. Detection quality is measured separately using precision, recall, and F1. See the [glossary](GLOSSARY.md) for definitions.

## Benchmark results

Both figures and the detailed tables below use MATLAB R2025a and seed `42`. The perturbed run has **one simulated event per class**. The control run has **10 planned connections and no simulated complications**. These small synthetic examples check pipeline behavior and cannot establish accuracy on independent field data.

| Scenario | Reference events | True positives | False positives | Missed events |
|---|---:|---:|---:|---:|
| Perturbations enabled | 4 | 4 | 0 | 0 |
| Control | 0 | 0 | 0 | 0 |

Repeating both runs with seeds `7` and `99` produced the same event counts in each scenario. Changing the seed varies the synthetic signals while keeping the scenario design fixed.

[Evaluation](matlab_diagnostics/evaluate_detections.m) matches intervals of the same class one-to-one using a greedy algorithm. The default tolerance allows a gap of up to two samples (30 minutes) between intervals. Mechanical and differential sticking both map to `stuck`. The metrics count **events**. They do not measure how precisely the detector locates the start of an event.

**Example from the reference run.** On June 3, the simulated pack-off began at 18:15 and detection began at 18:45. Both intervals ended at 21:00. They overlap, so the evaluator counts a true positive despite the 30-minute difference in onset. Compare `results.complications` with `results.final_events` to examine timing.

![Six time-series panels comparing drilling signals, ECD and formation limits, cuttings load, and the pack-off index](docs/images/diagnostic_timeseries.png)

*Gray bands mark pipe connections. Red bands mark detected events. Compare the pressure margins with the pit volume around the second event to investigate lost circulation.*

<details>
<summary>Detected events and per-class metrics for seed 42</summary>

### Perturbed Scenario (`enable_perturbations = true`, `random_seed = 42`)

**Detected events**

| Event Type | Start Time | End Time | Start MD (m) | Risk Score | Confidence | Severity |
|------------|------------|----------|--------------|------------|------------|----------|
| `kick` | 2026-06-01 16:45 | 2026-06-01 20:00 | 2349.9 | 93.1 / 100 (critical) | high | 1.00 |
| `losses` | 2026-06-02 16:45 | 2026-06-02 20:00 | 2847.2 | 82.7 / 100 (critical) | high | 0.68 |
| `packoff` | 2026-06-03 18:45 | 2026-06-03 21:00 | 3369.2 | 86.6 / 100 (critical) | high | 0.80 |
| `stuck` | 2026-06-04 16:00 | 2026-06-04 19:00 | 3773.1 | 90.2 / 100 (critical) | high | 0.95 |

**Event-level metrics**

| Canonical Class | TP | FP | FN | Precision | Recall | F1 |
|-----------------|----|----|----|-----------|--------|----|
| `kick` | 1 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| `losses` | 1 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| `packoff` | 1 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| `stuck` | 1 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| **OVERALL (micro)** | **4** | **0** | **0** | **1.000** | **1.000** | **1.000** |

### Control Scenario (`enable_perturbations = false`, `random_seed = 42`)

All three levels reported zero detections during nominal drilling.

| Canonical Class | TP | FP | FN | Precision | Recall | F1 |
|-----------------|----|----|----|-----------|--------|----|
| `kick` | 0 | 0 | 0 | 0.000 | 0.000 | 0.000 |
| `losses` | 0 | 0 | 0 | 0.000 | 0.000 | 0.000 |
| `packoff` | 0 | 0 | 0 | 0.000 | 0.000 | 0.000 |
| `stuck` | 0 | 0 | 0 | 0.000 | 0.000 | 0.000 |
| **OVERALL (micro)** | **0** | **0** | **0** | **0.000** | **0.000** | **0.000** |

With no actual or predicted events, the evaluator returns `0.000` for undefined precision, recall, and F1 to keep the output finite. The meaningful control check is **FP = 0** at each level and after aggregation.

</details>

### Multi-seed benchmark (seeds 1–20)

To sweep both the Perturbed Scenario and the `Control Scenario` quietly in memory across multiple RNG seeds (default `1:20`), run:

```matlab
summary = run_benchmark_suite(1:20);
```

The table below reports the aggregated offline synthetic benchmark in MATLAB R2025a across `seeds = 1:20` (20 perturbed runs with 4 simulated complications each, and 20 control runs with zero complications). Because only the stochastic noise realization changes while scenario designs remain fixed, these numbers verify synthetic pipeline stability and do not establish field generalization.

| Canonical Class | TP | FP | FN | Precision | Recall | F1 |
|-----------------|---:|---:|---:|----------:|-------:|---:|
| `kick` | 20 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| `losses` | 20 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| `packoff` | 20 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| `stuck` | 20 | 0 | 0 | 1.000 | 1.000 | 1.000 |
| **OVERALL (micro)** | **80** | **0** | **0** | **1.000** | **1.000** | **1.000** |

Across all 20 `Control Scenario` runs (`enable_perturbations = false`), total simulated complications = `0` and total false positives (`summary.control.total_fp`) = `0`.

## Research opportunities

- **Threshold sensitivity.** Vary a detection threshold in [`get_default_config.m`](matlab_diagnostics/get_default_config.m) while holding the scenario fixed. Track changes in recall and false alarms.
- **Robustness.** Extend the scenarios with missing samples or different sensor noise levels. Measure how the estimated event boundaries shift.
- **Alternative detectors.** Compare a new rule or data-driven model with the three reference levels. Keep `results.complications` separate from detector inputs and use [the same event matching procedure](matlab_diagnostics/evaluate_detections.m).
- **Model uncertainty.** Investigate how uncertainty in formation gradients and hydraulic coefficients affects the pressure window and detection outcomes.

These are proposed experiments. When reporting results, record the release or commit, MATLAB version, seed, scenario settings, and matching tolerance.

## Testing and reproducibility

Ten `matlab.unittest` suites cover the physical models, scenario generation, configuration externalization, quiet mode, detector isolation, evaluation, multi-seed benchmarking, reproducibility, and exported files. [MATLAB CI](https://github.com/AFatyanov/matlab-drilling-diagnostics/actions/workflows/matlab-ci.yml) runs the tests on pushes and pull requests.

Run the suite in MATLAB.

```matlab
addpath('matlab_diagnostics');
results = runtests('tests');
disp(table(results));
assertSuccess(results);
```

For a headless run on macOS or Linux, the following command also checks for warnings.

```bash
matlab -batch "addpath('matlab_diagnostics'); lastwarn(''); res = runtests('tests'); [w, ~] = lastwarn; disp(table(res)); assertSuccess(res); assert(isempty(w), ['Unexpected warning: ' w]);"
```

## Exported artifacts

Set `opts.write_outputs = true` to save six data and report files. Enabling `opts.generate_plots` adds two PNGs, for **eight files** in a full run. Plot generation defaults to the value of `write_outputs`. The default destination is `output/` under the repository root. Supplying `opts.output_dir` enables writing unless you explicitly disable it.

| Artifact | Description |
|----------|-------------|
| `raw_drilling_data.csv` | Post-response drilling data including formation inputs and recomputed ECD (`480` samples × `15` parameters + `Time`) |
| `diagnostic_features.csv` | Engineering, physical, statistical, and composite diagnostic features |
| `detected_events.csv` | Table of aggregated canonical **Diagnostic Events** with `Risk Score`, `Severity`, and explanations |
| `drilling_diagnostics_results.mat` | MATLAB `results` struct including `evaluation` and `complications`, with figure handles omitted |
| `diagnostic_summary.txt` | Formatted English text summary report including Scenario Mode and `Evaluation Metric` table |
| `diagnostic_timeseries.png` | Six-panel diagnostic time-series figure with shaded **Connection** and **Diagnostic Event** intervals |
| `risk_timeline.png` | **Risk Score** and canonical event-class timeline figure |
| `events_for_web.json` | JSON serialization of detected **Diagnostic Events** |

## Repository guide

<details>
<summary>Explore all MATLAB functions and test suites</summary>

```text
matlab_diagnostics/
├── run_full_diagnostics.m           # Single-command CLI/script entry point
├── run_diagnostics_pipeline.m       # Callable, deterministic 13-step single-pass pipeline
├── run_benchmark_suite.m            # Quiet in-memory multi-seed Perturbed & Control sweep
├── get_default_config.m             # Centralized simulation, physics, detector, risk & eval config
├── is_verbose_logging.m             # Shared verbosity resolution helper for sub-modules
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
├── build_detection_table.m          # Shared Detection table builder across Level 1–3 detectors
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
├── ConfigExternalizationTest.m      # Trigger, Connection, plot thresholds & build_detection_table
├── DetectorsAndIsolationTest.m      # NaN safety, ground-truth isolation, post-response physics
├── EvaluationMetricsTest.m          # Tolerance boundaries, 1-to-1 greedy matching, stuck mapping
├── PipelineSmokeTest.m              # In-memory execution, seed determinism, custom output dir
├── QuietModeAndDeadCodeTest.m       # Silent opts.verbose=false & removed unused config/data fields
├── BenchmarkSuiteTest.m             # Multi-seed determinism, aggregation invariants & zero-FP control
└── OutputsAndLocalizationTest.m     # Zero Cyrillic, report metrics, plot legends, 8-artifact check
```

</details>

The [glossary](GLOSSARY.md) defines Complication, Detection, Diagnostic Event, Risk Score, and Evaluation Metric. The architectural decisions explain three design choices.

- [ADR-0001 · Single-pass pipeline and ground-truth isolation](docs/adr/0001-single-pass-pipeline-and-ground-truth-isolation.md)
- [ADR-0002 · Scenario perturbations and physical triggers](docs/adr/0002-scenario-perturbations-over-symptom-injection.md)
- [ADR-0003 · Offline segmentation and MATLAB support](docs/adr/0003-offline-batch-segmentation-and-matlab-only.md)

See the [published v0.2.0 release](https://github.com/AFatyanov/matlab-drilling-diagnostics/releases/tag/v0.2.0) for the benchmark and the [changelog](CHANGELOG.md) for the version history, including the earlier demonstrator labeled `v1.0.0`.

## Limitations

- **Synthetic data.** The simulator uses simplified trajectories and empirical hydraulics coefficients. Real well logs are needed to calibrate thresholds and assess generalization.
- **Offline detection.** The rules identify event intervals in complete time series. The project does not provide live WITSML ingestion, operational rig monitoring, machine learning, or forecasting.
- **Single-pass simulation.** Changes in cuttings load and ECD do not feed back dynamically into ROP and torque through a coupled time-stepping solver.
- **Two rig states.** The model distinguishes drilling from pipe connections. Tripping, reaming, cementing, and states specific to the bottom-hole assembly (BHA) are outside its scope.

## Scientific reference

The [MSE implementation](matlab_diagnostics/calculate_mse.m) follows the axial and rotational work formulation in R. Teale (1965), [“The concept of specific energy in rock drilling”](https://doi.org/10.1016/0148-9062%2865%2990022-7), *International Journal of Rock Mechanics and Mining Sciences & Geomechanics Abstracts*, 2(1), 57–73.

## Citation

If you use this benchmark in research or teaching, please cite the version you ran. For the published v0.2.0 release, use the following BibTeX entry.

```bibtex
@software{fatyanov_matlab_drilling_diagnostics,
  author  = {Fatyanov, Anton},
  title   = {{MATLAB} Drilling Diagnostics},
  year    = {2027},
  version = {0.2.0},
  url     = {https://github.com/AFatyanov/matlab-drilling-diagnostics/releases/tag/v0.2.0},
  license = {MIT}
}
```

## Contributing

Drilling engineers, researchers, educators, and MATLAB developers are welcome to contribute. A useful starting point is a reproducible scenario with the configuration, expected signal changes, and a test. Read the [contribution guide](CONTRIBUTING.md) for the development workflow and [security policy](SECURITY.md) for private vulnerability reporting.

## License

[MIT License](LICENSE) © 2026 Anton Fatyanov.
