# Audit of Duplicated and Legacy Code - AcPlanner (Updated V2)

This document provides a detailed audit of duplicated names, classes, methods, functions, and files within the **AcPlanner** repository. It registers the resolution status of legacy elements and verifies the cleanliness of the codebase.

---

## 1. Duplicate & Alternative Files (Resolved)

### `model_builder_2.py` vs `model_builder.py`
* **Status**: **RESOLVED (Deleted)**.
  - `model_builder_2.py` has been **completely deleted** from `backend/core/solver/`.
  - Only the unified [model_builder.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/core/solver/model_builder.py) remains active and is used by `solver.py`.

### `objective_builder_2.py` vs `objective_builder.py`
* **Status**: **RESOLVED (Deleted)**.
  - `objective_builder_2.py` has been **completely deleted** from `backend/core/solver/`.
  - Only the unified [objective_builder.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/core/solver/objective_builder.py) remains active and is used by `solver.py`.

---

## 2. Duplicate Classes & Data Structures

### `class ModelBuilder` & `class ObjectiveBuilder`
* **Status**: **RESOLVED (Cleaned Up)**.
  - Since the parent `_2.py` files have been deleted, no duplicate classes exist. Only the active instances in the main builder files are present.

### `TaskWorkProfile` vs `TaskWorkProfileV2`
* **TaskWorkProfile**: [models.py:L53](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/models.py#L53)
  - **Status**: **USED**. Used as a fallback inside `model_builder.py` and returned by `TaskInput.get_work_profile()`.
* **TaskWorkProfileV2**: [preprocessor.py:L8](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/core/solver/preprocessor.py#L8)
  - **Status**: **USED**. Specifically used inside [preprocessor.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/core/solver/preprocessor.py) to manage the V2 compact solver profiling blocks. Contains an extra field `days_residuo` compared to `TaskWorkProfile`.

### Private UI Classes in `task_management_dialog.dart`
* **Status**: **RESOLVED (Modularized)**.
  - The monolithic [task_management_dialog.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/widgets/dialogs/task_management_dialog.dart) has been refactored.
  - The private classes `_HoursCell`, `_VectorCell`, and `_VectorEditDialog` have been deleted from the main file.
  - They have been reconstructed as clean, standalone widgets under [lib/widgets/dialogs/task_management/](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/widgets/dialogs/task_management/) (`hours_cell.dart`, `vector_cell.dart`, and `vector_edit_dialog.dart`).

---

## 3. Duplicate Methods & Functions (including `_v2`, `_legacy`, `_old` suffixes)

### `_generate_infeasibility_hints` vs `_generate_infeasibility_hints_v2`
* **Status**: **RESOLVED (Integrated)**.
  - The dynamic monkey patch in `main.py` has been **completely removed**.
  - The advanced diagnostics from `_generate_infeasibility_hints_v2` have been natively merged and integrated into `_generate_infeasibility_hints` in [solver.py:L432](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/solver.py#L432).

### `handle_legacy_settings`
* **Location**: [models.py:L28](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/models.py#L28)
  - **Status**: **USED**. A Pydantic `@root_validator` that filters out obsolete objective function weights and configs to prevent errors when reading legacy payload structures.

### `handle_legacy_task_fields`
* **Location**: [models.py:L108](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/models.py#L108)
  - **Status**: **USED**. A Pydantic `@root_validator` that automatically maps legacy task fields (e.g., `Priorita` to `Local_Priority_Boost`) and filters out `PreemptionLock` variations.

### `isPercent` (Legacy Variable)
* **Location**: [solver_tuning_widgets.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/widgets/shared/solver_tuning_widgets.dart)
  - **Status**: **RESOLVED (Deleted)**. This variable was used to format the obsolete `threshold_completion_threshold` slider percentage. Since the parameter was removed from the active solver, the variable became dead and caused compile errors. It has been completely cleaned up and removed from `ParameterInputField`.

---

## 4. Other Notes & Code Design

* **Utility Files**: The repository maintains a single Python utility file at [utils.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/utils.py) and a single Dart utility file at [date_utils.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/core/date_utils.dart). Legacy functions such as `addWorkingDays` have been deleted.
* **Solvers**:
  - [solver.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/solver.py) (Main scheduling solver)
  - [layout_solver.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/layout_solver.py) (Deprecated and emptied; layout logic migrated to `backend/utils.py` greedy alignment)
