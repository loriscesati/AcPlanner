# AcPlanner — Mappa Architetturale e Mappa File

## 1. Vista d'Insieme

- **Frontend**: Flutter Desktop (Windows).
- **Backend**: Python FastAPI (processo locale `ac_backend.exe` / `backend/main.py` gestito da `BackendManager`).
- **Motore Solver**: OR-Tools CP-SAT (Modello ad intervalli compatti V2).
- **Comunicazione**: HTTP REST via package `http` su `http://127.0.0.1:8000`.

---

## 2. Flusso Dati Frontend ⇄ Backend

```
[ Excel / CSV Ingestion ] ──► DataState / TaskModel
                                     │
                                     ▼
[ POST /optimize ] ◄────────── SolverState / AppConfigState / ApiService
        │
        ▼ (Async Job Queue)
[ Polling GET /status/{id} ] ──► Progress Clamping (UI)
        │
        ▼ (Status: done)
[ JobStatusResponse JSON ]
  ├── schedule ─────────────► SolverState._schedule
  ├── kpis (SSOT) ──────────► KpiEngine (Parser) ──► KpiResult
  └── gantt_grid (SSOT) ────► GanttLayoutEngine (Parser) ──► CustomPainter Overlay
```

---

## 3. Moduli Principali

### 3.1 Client Flutter (`lib/`)
- **core/**: `date_utils.dart` (formattazione e `normalizedTaskId`), `app_event_manager.dart` (Mediator), `event_bus.dart`, `app_design_tokens.dart`, `constants.dart`.
- **models/**: `planner_models.dart` (`TaskModel`, `ScheduleEntry`, `SolverMetadataRegistry`), `scenario_model.dart` (`ScenarioModel`).
- **services/**:
  - `ApiService`: Interfaccia REST HTTP e validazione schema.
  - `BackendManager`: Gestione processo locale Python.
  - `KpiEngine`: Parser JSON delle metriche ricevute dal backend.
  - `ExcelParserService`: Ingestione file Excel/CSV/ODS.
  - `ScenarioService`: I/O fisico degli scenari JSON su disco.
- **state/**:
  - `SolverState`: Orchestrazione job, polling, caricamento risultati.
  - `DataState`: Repository cantieri e modificatori di capacità.
  - `AppConfigState`: Impostazioni globali e pesi solver.
  - `LayoutState`: Aggregazione per il rendering visivo del Gantt.
  - `ScenarioState`: Reattività e gestione scenari / autosave.
- **widgets/**:
  - **header/**: `AppHeader` (wrapper snello) e sotto-moduli sotto `header/` (`resource_micro_cards.dart`, `header_actions_menu.dart`, `header_export_dialog.dart`).
  - **panels/**: `DashboardStrip` (metriche KPI in testata), `DetailsPanel` (dettagli cantiere).
  - **gantt/**: `GanttChart`, `GanttLayoutEngine`, `gantt_tasks_painter.dart` (overlay CustomPainter).
  - **sidebar/**: `LeftSidebar` (navigazione e comandi).
  - **dialogs/**: `TaskManagementDialog` (wrapper snello) e sotto-moduli sotto `task_management/` (`task_management_header`, `task_management_table`, `task_table_row`, `task_constraints_guide_dialog`, `hours_cell`, `vector_cell`, `vector_edit_dialog`), `ResourceManagementDialog`, `SolverTuningDialog`, `InfeasibleDialog`, `BaseDialogFrame`.
- **screens/**: `PlannerScreen` (orchestratore UI principale).

### 3.2 Backend Python (`backend/`)
- **`main.py`**: Entrypoint FastAPI, endpoints (`/optimize`, `/status/{job_id}`, `/metadata/schema`).
- **`models.py`**: Model Pydantic (`GlobalSettings`, `OptimizationRequest`, `JobStatusResponse`) e `SOLVER_SETTINGS_REGISTRY` (SSOT).
- **`utils.py`**:
  - `calculate_kpis_python`: **SSOT calcolo KPI**.
  - `calculate_gantt_grid_python`: **SSOT griglia Gantt**.
  - `align_schedule_to_matrix`: Post-processing allineamento visivo a corsie.
  - `perform_sanity_check`: Verifica coerenza griglia e KPI.
- **`solver.py`**: Façade top-level di compatibilità.
- **`core/solver/`**:
  - `preprocessor.py`: Profilatura ore e vincoli hard.
  - `model_builder.py`: Istanziazione modelli CP-SAT (`AddCumulative`).
  - `objective_builder.py`: Funzione obiettivo pesata.
  - `solver_engine.py`: Orchestrazione esecuzione solver multithread.

---

## 4. Owner Canonici per Responsabilità

| Responsabilità | Owner Canonico | Moduli Vietati da Duplicare |
|---|---|---|
| **Calcolo KPI** | `backend/utils.py` (`calculate_kpis_python`) | `KpiEngine` (solo parser), `SolverState`, `LayoutState`, UI Widgets |
| **Griglia Gantt** | `backend/utils.py` (`calculate_gantt_grid_python`) | `GanttLayoutEngine` (solo parser), `LayoutState`, `GanttChart` |
| **Sanity Check Backend** | `backend/utils.py` (`perform_sanity_check`) | `main.py`, `solver.py` |
| **Sanity Check Client** | `ApiService.validateIncomingPayload` | `SolverState`, `LayoutState` |
| **Persistenza Scenari** | `ScenarioService` | `ScenarioState`, `DataState`, `AppConfigState` |
| **Allineamento Matrice** | `backend/utils.py` (`align_schedule_to_matrix`) | `solver.py`, `SolverState`, `LayoutState` |
| **Orchestrazione UI** | `PlannerScreen` | `LeftSidebar`, `AppHeader`, `DashboardStrip`, `DetailsPanel` |

---

## 5. Test Suites

- **Flutter Tests (`test/`)**:
  - `solver_state_test.dart`: Test di contratto e schema dei solver settings.
  - `kpi_calculation_test.dart`: Test di parsing ed isolamento metriche.
  - `scenario_state_test.dart`: Test di serializzazione ed I/O scenari.
  - `excel_parser_service_test.dart`: Test di ingestion file e formattazione.
  - `gantt_layout_engine_test.dart`: Test del parser di layout visivo.
  - `api_service_test.dart`: Test di comunicazione REST e mock.
- **Backend Tests (`backend/`)**:
  - `regression_tests.py`: Suite di regressione E2E sul solver.
  - `test_split_tasks.py`: Test sui vincoli di split e schema drift (`test_solver_settings_schema_drift`).
  - `test_sanity_check.py`: Test di convalida interna griglia e KPI.

---

## 6. File Fuori Scope / Legacy (Svuotati)

- `lib/widgets/projects_panel.dart` (Svuotato)
- `lib/widgets/gantt/task_cell_content.dart` (Svuotato)
- `lib/widgets/gantt/gantt_tooltip.dart` (Svuotato)
- `test/widget_test.dart` (Svuotato)
- `backend/layout_solver.py` (Svuotato)
