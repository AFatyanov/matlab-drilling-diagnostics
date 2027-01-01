# Drilling Diagnostics

A physics-informed MATLAB framework for simulating synthetic drilling time series and diagnosing downhole drilling complications via a three-level detection pipeline.

## Language

### Simulation & Ground Truth

**Complication**:
A physical downhole anomaly triggered in the simulator when wellbore state violates engineering criteria (kick, mud losses, pack-off, or stuck pipe). Serves as ground truth for offline evaluation.
_Avoid_: Event, alarm, incident, injected anomaly

**Scenario Perturbation**:
An optional, configurable change in formation gradients or operating parameters (such as pore pressure, fracture gradient, flow rate, or stationary period) that drives the simulated wellbore toward physical complication thresholds.
_Avoid_: Symptom injection, fault hack

**Control Scenario**:
A synthetic simulation run with scenario perturbations disabled, representing normal drilling and connections with zero expected complications, used to verify false-positive suppression.
_Avoid_: Empty run, baseline noise test

**Connection**:
A planned pipe-connection pause during which drilling stops (`ROP` and `WOB` drop to zero) and parameter transitions are masked out from diagnostic baselines and event detection. In the current prototype, rig operations are modeled strictly as binary states (*Drilling* vs *Connection*).
_Avoid_: Downtime, tripping, rig state

### Physical & Engineering Quantities

**ECD (Equivalent Circulating Density)**:
Effective downhole fluid density combining static mud weight, annular friction pressure loss, and cuttings load pressure loss, expressed in `g/cm³`.
_Avoid_: Mud weight, bottomhole pressure

**MSE (Mechanical Specific Energy)**:
Energy required to destroy a unit volume of rock, calculated from Teale's (1965) axial and rotational work equation in `MPa`.
_Avoid_: Drilling efficiency index, hydraulic specific energy

**Cuttings Load**:
Cumulative volume of unremoved drilled cuttings suspended or accumulated in the annulus, expressed in `m³`.
_Avoid_: Cuttings concentration, packoff index

**Cuttings Capacity Threshold**:
Maximum allowable cuttings load in the annulus (`m³`) above which pack-off risk becomes critical.
_Avoid_: Packoff threshold (when referring to volume in `m³`)

**Pack-off Index**:
Dimensionless ratio of `Cuttings Load` to `Cuttings Capacity Threshold`, where values above `1.0` indicate critical cuttings accumulation.
_Avoid_: Cuttings load

### Diagnostics & Evaluation

**Detection**:
A raw candidate time interval produced by a single diagnostic level (Level 1 heuristic, Level 2 engineering, or Level 3 statistical) from observed drilling data alone.
_Avoid_: Final event, complication

**Diagnostic Event**:
An aggregated output interval produced by merging overlapping detections of the same type across levels into one of four canonical classes: `kick`, `losses`, `packoff`, or `stuck`.
_Avoid_: Ground truth, complication

**Confidence**:
A detector-level score in `[0, 1]` expressing rule or statistical support for a detection.
_Avoid_: Accuracy, probability

**Severity**:
An estimated physical intensity score in `[0, 1]` derived strictly from observable diagnostic features (never from simulator ground truth).
_Avoid_: Ground truth severity, risk score

**Risk Score**:
A weighted aggregate score on `[0, 100]` combining Level 1–3 confidences and estimated severity for a diagnostic event.
_Avoid_: Accuracy, precision, confidence percentage

**Evaluation Metric**:
An offline validation measure (`Precision`, `Recall`, `F1`, `TP`, `FP`, `FN`) computed strictly after diagnosis by matching diagnostic events against simulator complications.
_Avoid_: Confidence, risk score
