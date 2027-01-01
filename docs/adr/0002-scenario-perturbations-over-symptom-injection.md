---
status: accepted
---

# Scenario Perturbations Over Fixed-Window Symptom Injection

We keep the physics-based complication triggers (`trigger_complications.m` and `apply_sensor_response.m`) rather than reverting to fixed-interval symptom injection (`inject_complications.m`), and drive them using minimal, configurable physical scenario perturbations in the generator (plus a zero-perturbation control scenario).

## Considered Options

- **Revert to `inject_complications.m`**: Guarantees four events on fixed timestamps, but discards physical causality and degrades the value of the repository as a physics-informed diagnostic prototype.
- **Configurable physical perturbations + physical triggers (chosen)**: Preserves causal triggering from pressure margins, cuttings load, and stationary/drag conditions while enabling a clean control scenario (`enable_perturbations = false`) to test false-positive suppression.

## Consequences

- Perturbations must represent physical causes (e.g., pore-pressure rise, fracture-gradient drop, reduced flow/RPM, stationary period) and must not be tuned to detector thresholds.
- The simulator keeps its internal `stuck_mechanical` / `stuck_differential` distinction without further expansion, while diagnostic outputs use four canonical classes: `kick`, `losses`, `packoff`, `stuck`.
