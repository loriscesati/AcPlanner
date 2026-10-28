# AcPlanner — Mappa Architetturale e Mappa File

## 1. Vista d'Insieme
- **Frontend**: Flutter Desktop (Windows).
- **Backend**: Python FastAPI (Processo locale gestito da `BackendManager`).
- **Solver**: OR-Tools CP-SAT (Interval-based V2).
- **Comunicazione**: REST HTTP su `127.0.0.1:8000`.

---

## 2. Flusso Dati Frontend ⇄ Backend
```text
[ DataState / TaskModel ] 
          │
          ├──► [ POST /optimize ] ◄────────── SolverState / ApiService
          │              │
          │              ▼ (JobManager Queue: processing)
          │    [ Polling GET /status/{id} ] ──► Progress UI Remapping (Interrompibile via POST /optimize/stop/{id})
          │              │
          │              ▼ (Status: done / FEASIBLE)
          │    [ JobStatusResponse JSON ]
          │      ├── schedule ─────────────► SolverState
          │      ├── kpis (SSOT) ──────────► KpiEngine (Parser)
          │      └── gantt_grid (SSOT) ────► GanttLayoutEngine (Parser) ──► GanttCanvasChart / CustomPainter
          │
          └──► [ POST /recompute ] (Sincrono) ◄── ApiService / DraftingState
                         │
                         ▼
               [ JobStatusResponse JSON ] (KPI + Griglia aggiornati per schedule modificato)
```

---

## 3. Directory & Moduli Principali

### 3.1 Client Flutter (`lib/`)
- **theme.dart**: SSOT Design System M3 (`AppColors`, `AppSpacings`, `AppRadii`, `AppTypography`, `AppShadows`, `AppTheme`, `GanttThemeColors`).
- **core/**: `app_style.dart` (Entrypoint Design System Tokens), `date_utils.dart` (formattazione), `app_event_manager.dart` (Mediator EventBus), `app_design_tokens.dart`.
- **models/**: `planner_models.dart`, `scenario_model.dart`.
- **services/**: 
  - `ApiService` (REST client `/optimize`, `/status`, `/optimize/stop`, `/recompute`), `BackendManager` (Process Lifecycle).
  - `JobPollingService` (Polling asincrono su `/status`), `TaskValidationService` (Validazione ex-ante vincoli cantiere).
  - `KpiEngine` & `ExcelParserService` (Parser passivi), `ScenarioService` (I/O FS scenari), `SettingsService` (Prefs UI).
- **state/**: 
  - `SolverState` (Orchestratore asincrono), `DataState` (Store Cantieri e mutazioni atomiche swap).
  - `AppConfigState` (Settings Globali), `LayoutState` (Gantt ViewModels), `ScenarioState` (I/O FS).
  - `DraftingState` (Transient state e selezioni per Draft Mode N-a-M).
- **widgets/**: 
  - **shared/**: `AppModalWindow` (Finestra modale canonica), `AppStandardButton` (Pulsante Design System), `AppSectionCard` (Scheda/Container di sezione), `DialogCircleCloseButton`, `DialogCircleSaveButton`.
  - **gantt/**: 
    - `GanttCanvasChart` (Entrypoint viewport virtualizzato su Canvas unico), `GanttChart`.
    - `gantt_canvas_geometry.dart` & `gantt_canvas_viewport.dart` (Calcolo topologico viewport e dimensioni cella/corsia).
    - `gantt_canvas_tech_header.dart` & `gantt_canvas_date_sidebar.dart` (Header risorse e sidebar date sincronizzate).
    - `gantt_tasks_painter.dart` & `gantt_canvas_grid_painter.dart` (Disegno griglia, turni, badge e overlay selezioni Draft).
    - `gantt_layout_engine.dart` (Parser e layout ViewModel mapping).
  - **panels/**: `DetailsPanel` (Pannello laterale cantiere), `SolutionQualityButton` & `TaskSolverDiagnosticsSection` (Ispezione qualità e infeasibility solver), `HeaderStatsRow` (Metriche rapide).
  - **dialogs/**: Input vincoli utente (es. `TaskManagementDialog` su `AppModalWindow`).
  - **header/ / sidebar/**: Componenti strutturali primari.
- **screens/**: `PlannerOrchestrator` / `PlannerScreen` (Entrypoint UI root orchestrator).

### 3.2 Backend Python (`backend/`)
- **`main.py`**: Controller API FastAPI (`/optimize`, `/status`, `/optimize/stop`, `/recompute`, `/metadata/schema`, `/health`).
- **`models.py`**: Model Pydantic & `SOLVER_SETTINGS_REGISTRY` (SSOT parametri e alias compatibilità UI).
- **`utils.py`**: Aggregazione post-solve, SSOT matrici KPI (`calculate_kpis_python`), SSOT griglia visiva (`calculate_gantt_grid_python`), sanity check.
- **`services/`**:
  - `job_manager.py`: Thread-safe Job Machine (`stop_job`, update, lifecycle pruning/eviction).
- **`core/solver/`**:
  - `preprocessor.py`: Regole hard, M2 timeframes decoupling.
  - `time_utils.py`: Conversioni orizzonti temporali e giorni lavorativi.
  - `model_builder.py` & `objective_builder.py`: Dichiarazione CP-SAT (Variabili, Vincoli, Pesi).
  - `solver_engine.py`: Single-thread worker per esecuzione solver.
  - `schedule_extractor.py`: Estrazione flat schedule post-solve e propagazione target (`H_max`).
  - `trasferta_validator.py` & `manual_plan_validator.py`: Validazione regole logistiche e piani forzati manuali.
  - `context.py`, `validator.py` & `debug_reporter.py`: Wrapping stato, post-validation e diagnostica infeasibility.

---

## 4. Ownership di Dominio
| Responsabilità | File Owner (SSOT) | Vincolo Architetturale |
|---|---|---|
| **Calcolo Matematico KPI** | `backend/utils.py` | Assoluto divieto di duplicazione logica in Flutter (`KpiEngine` solo parser). |
| **Topologia Griglia Gantt** | `backend/utils.py` | Vietato ricalcolo adiacenze client-side (`GanttLayoutEngine` mappatore). |
| **Ricalcolo Sincrono Schedule** | `backend/main.py` (`/recompute`) | Ricalcola KPI e posizioni visuali senza rieseguire il solver CP-SAT. |
| **Schema Impostazioni** | `backend/models.py` | `SOLVER_SETTINGS_REGISTRY` è l'unica verità per default e range UI. |
| **Arresto Atomico Job** | `job_manager.py` | Mutazioni di stato protette da lock. Divieto alterazione diretta `jobs[jid]`. |
| **Transient Mutazioni UI** | `DraftingState` | Isola le selezioni e gli swap N-a-M fino al commit esplicito su `DataState`. |
| **Stato Persistenza UI** | `ScenarioService` | Centralizza ogni read/write su disco (Scenari JSON / Autosave). |
| **Design System & Token UI** | `theme.dart` / `core/app_style.dart` | Zero tolleranza per stili inline (`Color`, magic paddings, inline font sizes). |
| **Finestre Modali & Dialog Frame** | `widgets/shared/app_modal_window.dart` | Ogni nuova finestra richiede solo l'iniezione del `child` in `AppModalWindow`. |
| **Bottoni e Card di Sezione** | `widgets/shared/app_standard_button.dart` / `app_section_card.dart` | Uso obbligatorio per coerenza visiva e azzeramento del debito tecnico UI. |

---

## 5. Test Suites Principali
- **Flutter (`test/`)**: 
  - `solver_state_test.dart` (Schema settings, lifecycle, mock API).
  - `drafting_state_test.dart` (Transient selections, swap N-a-M, range selection).
  - `data_state_test.dart` (Task store, atomicità swap e mutazioni).
  - `gantt_canvas_chart_test.dart` & `gantt_canvas_viewport_test.dart` (Rendering canvas e navigazione).
  - `kpi_calculation_test.dart`, `scenario_state_test.dart`, `excel_parser_service_test.dart`.
- **Backend (`backend/`)**: 
  - `regression_tests.py` (E2E solver regression).
  - `test_split_tasks.py` (Schema drift protection e vincoli split).
  - `test_job_manager_concurrency.py` (Atomic Job Stop & Thread-safety).
  - `test_job_manager_pruning.py` (Lifecycle e persistenza `solverDiagnostics`).
  - `test_sanity_check.py` (Quadratura ore).

