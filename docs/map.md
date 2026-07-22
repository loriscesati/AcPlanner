# AcPlanner — System Map & Data Flow (AI-Compact)

## 1. Architettura
- **Frontend**: Flutter Desktop (Windows).
- **Backend**: Python (FastAPI + OR-Tools). Processo locale gestito dal frontend.
- **Comunicazione**: HTTP/JSON via package `http` su `127.0.0.1`.
- **Discovery**: Path backend calcolato dinamicamente (Debug) via `Platform.script/Directory.current`. Dialog diagnostico se mancante.
- **Self-Termination**: Backend si chiude se `stdin` (Flutter) viene interrotto.

## 2. Struttura del Progetto (Dart lib/)
- **core/**: Logiche trasversali (Logging, Costanti, Date, Failure).
- **models/**: `TaskModel` (domain model) in [planner_models.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/models/planner_models.dart), `ScheduleEntry`, `DayCapacityModifiers`.
- **services/**:
  - `ApiService`: Comunicazione REST con backend (injectable `http.Client`).
  - `BackendManager`: Gestione processo `ac_backend.exe`.
  - `KpiEngine`: Logica pura di calcolo metriche.
  - `ExcelParserService`: Ingestione dati da Excel.
  - `ScenarioService`: Servizio per caricare, salvare ed eliminare scenari e bozze di autosave locali in formato JSON.
- **state/**:
  - `SolverState`: Orchestrazione job, polling, ricalcolo KPI.
  - `DataState`: Repository centrale dei task e modificatori capacità.
  - `AppConfigState`: Settings globali e pesi del solver.
  - `LayoutState`: Aggregazione dati per il rendering del Gantt.
  - `ScenarioState`: Gestisce il caricamento e salvataggio manuale degli scenari di pianificazione e la persistenza automatica (`autosave_draft`).
- **widgets/**:
  - **gantt/**: `GanttLayoutEngine`, `GanttChart` (rendering custom con pannello WIP/non pianificati collassabile e _WipTaskCard).
  - **sidebar/**: Navigation e filtri.
  - **panels/**: Pannello dettagli task.
  - **dialogs/**: Dialoghi di configurazione, gestione risorse e gestione vincoli cantieri (TaskManagementDialog).
- **screens/**: `PlannerScreen` (entry point UI principale).

## 3. Moduli Python (backend/utils.py)
- `align_schedule_to_matrix(schedule, completed_task_ids, start_date_str, horizon_days, tasks, buffer_time, n_max, techs_available)`:
  Trasforma assegnazioni flat in matrice stabile tramite un algoritmo greedy deterministico in Python (senza solutore secondario o il modulo deprecato/svuotato `layout_solver.py`) per massimizzare la continuità verticale a lungo raggio e l'adiacenza orizzontale.
- `calculate_kpis_python(tasks, schedule, n_max, n_vans, h_max, buffer_time, capacity_modifiers, start_date_str, horizon_days)` (**SSOT calcolo KPI**):
  Calcola ore pianificate, capacità teorica, saturazione, completamento, utilizzo furgoni e `tasksWithMultiBlock` interamente sul server.
- `calculate_gantt_grid_python(formatted_results, n_max, capacity_modifiers, start_date_str, horizon_days)` (**SSOT griglia Gantt**):
  Genera la matrice Gantt pre-elaborata con adiacenze a 4 direzioni, flag `pauseAfter`/`resumeBefore`, spessori di bordo e stato di completamento per ogni cella.
- `perform_sanity_check(gantt_grid, kpis)`:
  Valida la coerenza logica tra griglia Gantt e KPI (ore totali e numero di blocchi). Solleva `BackendConsistencyError` bloccando il completamento del job in caso di incongruenze.

## 4. Motore di Layout (lib/widgets/gantt/gantt_layout_engine.dart)
- `GanttLayoutEngine.compute()`: Trasforma `formatted_results` in `GanttLayoutResult`.
- **Modello 1x1 Discreto**: rimosso lo span merging (`spanCols` e relativi `isFirstDay/isLastDay`). Il motore crea celle discrete 1x1 e calcola i flag di adiacenza a 4 direzioni (`hasTop`, `hasBottom`, `hasLeft`, `hasRight`).
- **taskEndCoordinates**: Mappa delle coordinate assolute di fine di ciascun task per disegnare il badge di completamento esattamente una volta sul pixel finale.

## 5. Contratto dati tra Python e Dart
- `formatted_results.slots`: lista piatta di lunghezza `Nmax`. Ogni elemento è `null` o un singolo dizionario contenente dettagli del task (es: `task_id`, `hours`, `is_completed_real`, `progress_real`, ecc.).

- **Tecnici fungibili**: La colonna visiva è una "corsia" di lavoro, non vincolata a un ID tecnico fisico.
- **Invarianza temporale e No Drag**: La data assegnata dal solver è definitiva; il post-processing non sposta task tra giorni diversi e la UI non consente alcuna manipolazione diretta o trascinamento (drag & drop) dei blocchi.

## 6. Payload POST /optimize
- **Settings**: Include `Hmax`, `Nmax` e pesi obiettivi (`weight_completion_bonus`, `weightperfectfitbonus`, etc.).
- **Tasks**: `ID_Task`, `W_j` (ore), `Priorita`, `IsFixed`, `StartDateUserj`.
- **Capacity Modifiers**: Mappa di date con `tecnico_indisponibile`, `chiusura_aziendale`, `straordinario`.

## 7. Responsabilità
| Concetto | Backend | Frontend |
|---|---|---|
| Assegnazione ore | ✅ Calcolo e lane matching | — |
| Slot vuoto (null) | ✅ Emette null | ✅ Identifica motivo (Ferie/Chiusura) |
| Split task manuali | ✅ Ordinamento/sequenza (_A prima di _B) | ✅ Generazione suffissi _A/_B |
| **KPI calcolo** | ✅ `calculate_kpis_python` (SSOT) | `KpiEngine` = solo parsing del JSON ricevuto |
| **Griglia Gantt** | ✅ `calculate_gantt_grid_python` (SSOT) | `GanttLayoutEngine.parseGrid` = solo mapping statico |
| **Sanity Check** | ✅ `perform_sanity_check` + `/recompute` | `ApiService.validateIncomingPayload` (schema check) |
| **Persistenza KPI** | — | `ScenarioModel` salva `backendKpis` + `backendGanttGrid` |

## 8. Ciclo di Vita Job
1. **POST**: Invia payload → riceve `job_id`.
2. **Polling**: Adattivo (500ms → 4s) via `ApiService.getJobStatus`.
3. **Progress Remapping**: Curva piecewise (0-80% reale -> 0-40% UI) per migliorare la percezione di fluidità.
4. **Infeasibility Diagnostics**: Se il solver fallisce, il backend genera `infeasibility_hints` (conflitti di date, sovraccarico capacità, vincoli no-gap) mostrati tramite `InfeasibleDialog`.
5. **Finalization**: Aggiornamento `schedule` e trigger ricalcolo KPI.

## 9. Testing
- **SolverState**: Test unitari con mock di ApiService (13 test).
- **ApiService**: Test di comunicazione e parsing JSON (13 test).
- **KpiEngine**: Test di regressione matematica sulle metriche (9 test).
- **GanttLayoutEngine**: Test di stabilità colonne e edge cases (10 test).

## 10. Pattern Architetturali (Refactoring)
- **Event-Driven & Mediator Architecture**: Il ricalcolo dei KPI e la rigenerazione del layout grafico sono disaccoppiati ed eseguiti in risposta ad eventi discreti pubblicati su un `AppEventBus` (come `AppConfigUpdatedEvent` o `DataStateUpdatedEvent`) gestiti dall'orchestratore `AppEventManager` (Mediator Pattern), eliminando del tutto la complessa catena di `ProxyProvider`.
- **Stateless Engine Pattern**: Estrazione della logica computazionale pesante e pura in classi "Engine" separate (`KpiEngine`, `GanttLayoutEngine`) svincolate dal Flutter `State`.
- **Component Decomposition**: Migrazione dai metodi helper privati (`_buildXxx`) a widget dedicati e file-scoped (`SolverTuningWidgets`, `CalendarDayTile`) per ridurre la complessità dei file principali.
- **Centralized Reactive Pipeline**: Il ricalcolo dei KPI e del layout è governato centralmente dal gestore eventi `AppEventManager`, che assicura che `SolverState` e `LayoutState` siano allineati e ricalcolati in modo efficiente solo in corrispondenza di reali modifiche dei dati (fingerprint check).


## 11. Persistenza e Ripristino (Auto-Save & Auto-Restore)
- **Ascolto Modifiche**: `PlannerScreen` registra ascoltatori (`addListener`) sui repository di stato principali (`DataState` e `AppConfigState`).
- **Salvataggio Automatico (Debounce)**: Quando viene intercettata una modifica di dati, assenze o configurazioni, viene avviato un timer di debounce di 2 secondi. Alla scadenza del timer, `ScenarioState.autoSave()` scrive in background lo stato corrente nel file `autosave_draft.json` in modo trasparente. Un auto-save viene inoltre attivato direttamente al termine di ogni ottimizzazione del solver.
- **Caricamento all'Avvio (Auto-Restore)**: All'avvio dell'applicazione (`initState` di `PlannerScreen`), se viene rilevata la presenza di `autosave_draft.json`, il file viene caricato automaticamente per ripristinare la sessione precedente, mostrando una notifica SnackBar indicante il mese di riferimento ripristinato.

---

## 12. Owner canonici per responsabilità

| Responsabilità | Owner canonico | Moduli che NON devono duplicarla |
|---|---|---|
| **KPI calcolo** | `backend/utils.py` (`calculate_kpis_python`) | `KpiEngine` (solo parsing), `SolverState`, `LayoutState`, widget |
| **Griglia Gantt** | `backend/utils.py` (`calculate_gantt_grid_python`) | `GanttLayoutEngine` (solo parsing), `LayoutState`, `GanttChart` |
| **Sanity Check backend** | `backend/utils.py` (`perform_sanity_check`) | `main.py`, `solver.py` |
| **Sanity Check payload client** | `ApiService.validateIncomingPayload` | `SolverState`, `LayoutState` |
| scenario persistence | `ScenarioService` | `ScenarioState`, `DataState`, `AppConfigState` |
| scenario duplication | `ScenarioState` | `ScenarioService`, `ScenarioManagementDialog`, `PlannerScreen` |
| optimize payload assembly | `ApiService` | `SolverState`, `DataState`, `AppConfigState` |
| gantt layout parsing | `GanttLayoutEngine.parseGrid` | `LayoutState`, `GanttChart` |
| post-processing matrix alignment | `backend/utils.py` (`align_schedule_to_matrix`) | `solver.py` (backend), `SolverState` (frontend), `LayoutState` |
| infeasibility diagnostics | `backend/solver.py` (`_generate_infeasibility_hints`) | `SolverState` (frontend), `InfeasibleDialog` |
| planner screen orchestration | `PlannerScreen` | `LeftSidebar`, `AppHeader`, `HeaderStatsRow`, `DetailsPanel` |

### Code Reduction Policy
Per garantire la leggibilità a lungo termine e prevenire la proliferazione di LOC ridondanti:
1. **Delegare, non duplicare**: Ridurre le linee di codice significa delegare all'owner canonico designato nella tabella precedente, senza copiare helper equivalenti.
2. **Nessun nuovo KPI esterno**: Tutte le metriche e i calcoli KPI risiedono in `backend/utils.py` (`calculate_kpis_python`). `KpiEngine` in Dart si limita a fare `KpiResult.fromMap(backendKpis)` senza matematica propria.
3. **Nessuna nuova logica di persistence esterna**: Qualsiasi operazione di I/O o serializzazione fisica degli scenari deve essere delegata a [ScenarioService](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/services/scenario_service.dart).
4. **Nessuna nuova logica di matrix alignment esterna**: L'allineamento della matrice dei risultati deve risiedere esclusivamente in `backend/utils.py`.


