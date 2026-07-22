# Audit of Orphans (Unused Settings & Code Parameters) - AcPlanner (All Resolved)

This document lists the audit and cleanup status of variables, parameters, and configurations in both the frontend (Dart) and backend (Python) of the **AcPlanner** repository that previously had no active "owner" (unused or ignored).

As of the latest V2 refactoring and code cleanup, **all orphans have been successfully resolved and eliminated from the codebase**.

---

## 1. Frontend Settings Sent to Backend (Resolved)
* **Status**: **RESOLVED (Cleaned Up)**.
  - The method `_getOptimizationSettings()` in [solver_state.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/state/solver_state.dart) has been cleaned up. It no longer packages or sends any of the 16 legacy weight parameters to the backend.
  - It now only sends the active configurable parameters: `H_max`, `N_max`, `N_vans`, `Buffer_Time`, `Time_Fence`, `relative_gap_limit`, `max_time_in_seconds`, `weight_multi_block_penalty`, and `weight_week_homogeneity_penalty`.

---

## 2. Frontend UI Model Metadata (Resolved)
* **Status**: **RESOLVED (Cleaned Up)**.
  - The metadata registry `SolverMetadataRegistry.parameters` in [planner_models.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/models/planner_models.dart) has been cleaned up.
  - All 16 legacy parameters that had no effect on the CP-SAT engine have been removed from the registry.
  - The registry now contains only the active, configurable parameters (`weight_multi_block_penalty`, `weight_week_homogeneity_penalty`, `max_time_in_seconds`, `relative_gap_limit`).
  - As a result, the "Modifica Pesi Solver" tuning dialog now only displays sliders for the parameters that actually influence the optimization.

---

## 3. Backend GlobalSettings Orphans (Resolved)
* **Status**: **RESOLVED (Cleaned Up)**.
  - The unused operational threshold `threshold_completion_threshold` has been removed from `GlobalSettings` in [backend/models.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/models.py).
  - It has been added to the `legacy_keys` in `handle_legacy_settings` to ensure that any old client payloads containing this key are filtered out safely without validation issues.

---

## 4. Backend Settings config Orphans (Resolved)
* **Status**: **RESOLVED (Cleaned Up)**.
  - The unused config settings `NUM_SEARCH_WORKERS` and `GLOBAL_SYMMETRY_BREAKING` have been completely removed from [backend/core/config.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/core/config.py).
  - The number of search workers is calculated dynamically and set directly on the CP-SAT solver parameters inside `solver.py` (`solver.parameters.num_search_workers = max(2, multiprocessing.cpu_count())`).
