---
status: accepted
---

# Single-Pass Pipeline and Ground-Truth Isolation

We keep the existing single-pass batch pipeline (`generate_synthetic_drilling` -> physics -> `trigger_complications` -> `apply_sensor_response` -> diagnostics) instead of introducing a coupled step-by-step state loop (`update_physical_state.m` from the upgrade spec), while strictly isolating all diagnostic and aggregation modules from simulator ground truth (`complications`).

## Considered Options

- **Coupled step-by-step simulator (`update_physical_state.m`)**: More realistic feedback between cuttings/ECD and ROP/torque, but requires redesigning the entire simulation loop and expands scope beyond stabilizing the existing research prototype.
- **Single-pass pipeline with strict ground-truth isolation (chosen)**: Fixes runtime bugs, dimensional errors, and data leakage with minimal structural churn.

## Consequences

- Diagnostics recompute `ECD`, `cuttings_load`, `packoff_index`, and `MSE` strictly from post-response observed `drilling_data` rather than reusing pre-response simulator arrays.
- `aggregate_detections` must never accept simulator `complications`; severity is derived solely from observable diagnostic features.
- `evaluate_detections` is the only module permitted to compare diagnostic events against ground truth (1-to-1 interval-overlap matching with tolerance), and it runs strictly post-diagnosis.
- Cross-step physical feedback (e.g., cuttings load reducing ROP dynamically inside the generator) remains out of scope for this phase.
