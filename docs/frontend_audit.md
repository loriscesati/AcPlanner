# AcPlanner — Audit & Invarianti Architetturali Frontend

## 1. Scopo
Documento tecnico di riferimento per l'architettura frontend Flutter Desktop di AcPlanner. Stabilisce i guardrail di stato, rendering e separazione delle responsabilità per prevenire regressioni e duplicazioni di codice.

---

## 2. Architettura Frontend Corrente

### 2.1 Provider & Management dello Stato (`lib/state/`)
- **`DataState`**: Repository centrale e mutevole dei dati dei cantieri (`tasks`) e dei modificatori giornalieri di capacità (`modifiers`).
- **`AppConfigState`**: Verità dello stato configurazione locale, orizzonte temporale, turni e pesi solver.
- **`SolverState`**: Orchestratore dell'esecuzione dell'ottimizzazione (`POST /optimize`), polling asincrono (`GET /status/{job_id}`) e detentore del risultato `kpiResult`.
- **`LayoutState`**: Aggregatore dei ViewModel visivi del Gantt (`projects`, `ganttLayout`) derivati dal backend per la griglia UI.
- **`ScenarioState`**: Gestore delle operazioni sugli scenari salvati e della persistenza trasparente in background (`autosave_draft.json`).

### 2.2 Reattività & Event-Driven Mediator
- **`AppEventBus` & `AppEventManager`**: Disaccoppiano le reazioni incrociate tra gli `State` senza catene `ProxyProvider`.
- Gli aggiornamenti di configurazione o dati emettono eventi discreti (`DataStateUpdatedEvent`, `AppConfigUpdatedEvent`) gestiti centralmente dal Mediator `AppEventManager`.

### 2.3 Layer di Servizi (`lib/services/`)
- **`ApiService`**: Client REST HTTP per comunicazione col backend locale e gatekeeper di schema payload (`validateIncomingPayload`).
- **`BackendManager`**: Gestione del processo nativo `ac_backend.exe`.
- **`ScenarioService`**: I/O fisico ed operazioni di file system su JSON.
- **`KpiEngine`**: **Parser puro del JSON KPI** (`KpiResult.fromMap`). Non contiene formule di calcolo matematico.
- **`ExcelParserService`**: Ingestione e parsing strutturale dei file Excel/CSV/ODS.

---

## 3. Flussi Critici

### 3.1 Pipeline Ingestion & Ottimizzazione
1. **Excel Ingestion**: `ExcelParserService` valida colonne minime → carica `DataState`.
2. **Setup Vincoli**: `TaskManagementDialog` (composto dai moduli `TaskManagementHeader`, `TaskManagementTable`, `TaskTableRow`, `TaskConstraintsGuideDialog`) / `TaskModel.effectiveNMaxLocal` personalizza vincoli per-task.
3. **Dispatch Job**: `SolverState.optimize()` → assembla 14 chiavi canoniche → `ApiService.optimizePlanning()`.
4. **Polling & Remapping**: Polling asincrono con remapping visuale del progresso (0-80% reale → 0-40% UI).
5. **Update State**: Risposta `done` → `SolverState.loadResults` memorizza `schedule` e `backendKpis` → `LayoutState._refreshLayout` aggiorna i ViewModel visivi.

---

## 4. Guardrail Anti-Regressione

- **Nessuna Matematica KPI in UI / State**:
  - Il calcolo matematico dei KPI risiede esclusivamente in Python (`backend/utils.py`).
  - La UI consuma `KpiResult` direttamente da `SolverState.kpiResult`.
- **Nessun Layout Local In-Gantt**:
  - Adiacenze visive a 4 direzioni e spessori di bordo sono calcolati dal backend (`calculate_gantt_grid_python`).
  - `GanttLayoutEngine` esegue solo il parsing `parseGrid()`.
- **Formattazione ID & Date Centralizzata**:
  - La pulizia dei suffissi `_A`/`_B` avviene esclusivamente via `task.id.normalizedTaskId` in `date_utils.dart`.
- **Prestazioni di Rendering Gantt**:
  - Rendering overlay su Canvas tramite `CustomPainter` (`gantt_tasks_painter.dart`).
  - I `CustomPaint` risiedono sotto `RepaintBoundary` con child immutabili rispetto all'asse di scroll.
  - Vietato inserire `context.watch` nei cicli di rendering di singola cella.

---

## 5. Hotspots

- **`lib/screens/planner_screen.dart`**: Entrypoint UI orchestratore. Deve limitare gli ascoltatori diretti ai soli eventi di alto livello.
- **`lib/widgets/gantt/gantt_chart.dart`**: Componente complesso di rendering. Eventuali modifiche devono preservare la separazione tra la griglia dello scrollable ed il `CustomPainter` trasparente.
- **`lib/models/planner_models.dart`**: Contiene `TaskModel` ed i parser statici sicuri (`parseAsDouble`, `parseAsInt`, `parseAsBool`).

---

## 6. Sola Lettura Consultiva & Guardrail UI Gantt

- **Visualizzatore Consultivo**: Il componente Gantt è uno strumento di sola lettura consultiva (badge visivo permanente `🔒 Piano Ottimizzato — Sola Lettura Consultiva`).
- **Prevenzione Interazioni Dirette Ex-Post**: La schedulazione è calcolata matematicamente dal motore OR-Tools. Eventuali tentativi di modifica/drag diretto sulla griglia CustomPainter vengono intercettati con notifica informativa floating, indirizzando l'operatore alla configurazione ex-ante tramite i dialoghi ed i pannelli dei vincoli.
