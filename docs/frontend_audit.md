# FRONTEND AUDIT REPORT (SSOT)

Questo documento costituisce il Single Source of Truth (SSOT) per l'architettura, la gestione dello stato e i disallineamenti di rendering nel frontend Flutter del progetto AcPlanner.

---

## 1. DATA INGESTION, MODELS & SCHEMA VALIDATION

### Convalida dello Schema all'Ingresso (Client-Side Validation)
Per garantire l'interoperabilità ed evitare comportamenti asincroni imprevisti o fallimenti silenziosi nella griglia del Gantt, l'applicazione esegue una **validazione di schema rigorosa** in [api_service.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/services/api_service.dart) tramite il metodo `validateIncomingPayload(data)` sul payload ricevuto dal solver (`/status/{job_id}`):
* Verifica che `kpis` sia una `Map<String, dynamic>` non nulla e non vuota.
* Verifica che `gantt_grid` sia una `List` non nulla e non vuota.
* Verifica che `schedule` sia una lista.
* In caso di deviazioni di tipo o struttura, viene sollevata una `PayloadInconsistencyException` (non una `FormatException`), e la pipeline si interrompe segnalando chiaramente l'incompatibilità all'utente senza far crashare l'app.

### Controllo Preventivo Struttura Excel (Ingestion Gatekeeper)
Durante l'importazione di file Excel, CSV o ODS, l'applicazione convalida la presenza delle colonne minime richieste in [excel_parser_service.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/services/excel_parser_service.dart#L322):
* Verifica che sia presente una colonna per l'ID del cantiere (es. `'ID Task'`, `'Testo16'`).
* Verifica che sia presente una colonna per le ore del cantiere (es. `'Ore WJ'`, `'Testo43'`).
* Se una o entrambe le colonne mancano o se il file è vuoto, viene sollevata immediatamente una `FormatException` che blocca l'ingestion e notifica chiaramente l'anomalia all'utente.

### Campi attesi dal Backend (Parsing JSON)
Il frontend deserializza la risposta del backend principalmente in due modelli: `ScheduleEntry` (dalla chiave `schedule` / `result`) e `TaskModel` (dalla chiave `tasks`). La validazione strutturale è garantita in uscita dal backend tramite la classe Pydantic `JobStatusResponse` definita in [models.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/models.py).

#### Deserializzazione in `ScheduleEntry` (`ScheduleEntry.fromMap`)
* `date`: `DateTime` (parsato tramite `DateTime.tryParse`)
* `technician_id`: `String` (chiave JSON `'technician_id'`)
* `task_id`: `String` (chiave JSON `'task_id'`)
* `hours`: `double` (chiave JSON `'hours'`, convertito tramite `TaskModel.parseAsDouble`)
* `working_days_needed`: `int` (chiave JSON `'working_days_needed'`, default `0`)
* `working_days_planned`: `int` (chiave JSON `'working_days_planned'`, default `0`)
* `is_completed_real`: `bool` (chiave JSON `'is_completed_real'`, default `false`)
* `is_completed_solver`: `bool` (chiave JSON `'is_completed_solver'`, default `false`)
* `progress_real`: `double` (chiave JSON `'progress_real'`, default `0.0`)

#### Aggiornamento KPI in `TaskModel` (`DataState.updateTasksKpis`)
* `working_days_needed`: `int` (chiave JSON `'working_days_needed'`)
* `working_days_planned`: `int` (chiave JSON `'working_days_planned'`)
* `is_started`: `bool` (derivato se `is_started` è vero, oppure se `progress_real > 0.0` o `working_days_planned > 0`)
* `is_completed_real`: `bool` (chiave JSON `'is_completed_real'`)
* `is_completed_solver`: `bool` (chiave JSON `'is_completed_solver'`)
* `progress_real`: `double` (chiave JSON `'progress_real'`)

### Robustezza nel Parsing dei KPI e Dati Critici - RISOLTO
* **Il Rischio Precedente:** Il parsing dei dati all'interno di `GanttLayoutEngine` e `LayoutState` faceva affidamento su cast espliciti e insicuri a runtime (es. `as num?`, `as bool?`), che avrebbero causato un arresto anomalo dell'intera applicazione in caso di tipi inattesi (es. stringhe o interi 0/1 dal backend).
* **Soluzione Implementata:** Migrato tutto il parsing critico dei campi slot (`hours`, `progress_real`, `is_completed_real`, `is_completed_solver`) all'utilizzo dei metodi statici sicuri `TaskModel.parseAsDouble` e `TaskModel.parseAsBool`. Se il JSON subisce disallineamenti di tipo, i parser applicano un valore di fallback coerente senza far fallire la compilazione del layout o la visualizzazione dell'interfaccia.

### KpiEngine come Parser (non Calcolatore)
* **Architettura attuale:** `KpiEngine.calculate()` riceve il parametro opzionale `backendKpis` (`Map<String, dynamic>?`).
  - Se `backendKpis != null`: restituisce `KpiResult.fromMap(backendKpis)` senza eseguire alcun calcolo matematico locale.
  - Se `backendKpis == null`: restituisce un `KpiResult` con tutti i valori a zero (stato iniziale/fallback).
* **Owner del calcolo:** Il calcolo effettivo dei KPI risiede interamente in `calculate_kpis_python` nel backend ([utils.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/utils.py)).

---

## 2. STATE MANAGEMENT & REBUILD CHAIN

### Albero dei Provider (`main.dart`)
L'albero dei Provider definisce la seguente gerarchia di dipendenze:

* `Provider.value(apiService)`
* `Provider.value(settingsService)`
* `Provider.value(backendManager)`
* `Provider.value(scenarioService)`
* `ChangeNotifierProvider<ScenarioState>` (dipende da `scenarioService`)
* `ChangeNotifierProvider<AppConfigState>` (dipende da `settingsService`)
* `ChangeNotifierProvider<DataState>` (Stato sorgente dei dati Excel e modificatori)
* **Event-Driven & Mediator Architecture**:
  * Gli State sono istanziati e registrati in `main.dart` in modo piatto tramite `ChangeNotifierProvider.value`.
  * Le dipendenze e i flussi reattivi sono gestiti in modo esplicito da `AppEventManager` (Mediator) in ascolto sul bus centrale `AppEventBus`.

### Rebuild Traps (Widgets & Performance) - RISOLTE
* **La Trappola di `TaskCellContent` (widgets/gantt/):**
  * **Risoluzione:** `TaskCellContent` è stato deprecato e il rendering della griglia è stato migrato su un overlay guidato da `CustomPainter` (`gantt_tasks_painter.dart`), che disegna direttamente su Canvas senza instanziare widget singoli Flutter, evitando la trappola dei rebuild a cascata delle celle.
* **Cascata di Rebuild in `ProjectsPanel` (widgets/projects_panel.dart):**
  * **Risoluzione:** Sostituito l'uso di `context.watch<SolverState>()` in `_buildProjectRow` con l'ascolto selettivo `context.select<SolverState, bool>((s) => s.selectedTaskId == project.id)`. Le singole righe-progetto ora si ricostruiscono solo se la loro selezione specifica cambia.
* **Eliminazione dei ProxyProvider in Cascata:**
  * **Risoluzione:** Sostituiti i ProxyProvider in cascata con un flusso centralizzato in `AppEventManager` guidato dall'EventBus.

* **Ottimizzazione dello Scrolling e della Griglia Gantt:**
  * **Risoluzione:** `GanttChart` è stata ottimizzata spostando `RepaintBoundary` e `CustomPaint` come `child` di `AnimatedBuilder` in modo che la GPU gestisca direttamente le traslazioni di scroll senza scatenare rebuild di widget Flutter a runtime. Inoltre, è stato rimosso `context.watch<DataState>()` all'interno delle singole celle e sostituito con una lettura `context.select` all'inizio del metodo `build` principale.
* **GanttLayoutEngine Immutabile:**
  * **Risoluzione:** `GanttLayoutEngine` è stato disaccoppiato dallo stato di Flutter introducendo il modello immutabile `GanttInputModel`. `LayoutState` prepara il modello solo quando cambiano i dati strutturali basandosi sul fingerprint check, eliminando ricalcoli non necessari.

### 2.5 CENTRALIZZAZIONE LOGICA DI BUSINESS (SSOT)
* **Vettore Tecnici Richiesti:**
  Precedentemente, la logica per calcolare il vettore dei tecnici per ogni giorno di cantiere (days primi, ore residue nel terminal day e limiti di straordinario) era duplicata in 4 posizioni diverse nel frontend (`details_panel.dart` e 3 punti di `task_management_dialog.dart`).
  * **Risoluzione:** Tutta la logica è stata consolidata nel metodo `calculateRequiredWorkforceVector` all'interno di `TaskModel` ([planner_models.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/models/planner_models.dart)), definendo un unico contratto indiscutibile e rimuovendo i calcoli ridondanti inline.


---

## 3. ROTTURE ARCHITETTURALI DEL GANTT / UI GRID - RISOLTE VIA BACKEND

### Logica di Calcolo del Posizionamento (Delegata al Backend)
L'engine di posizionamento (`GanttLayoutEngine`) **non esegue più calcoli di coordinate o adiacenze locali**. Questa responsabilità è stata migrata interamente in Python all'interno di `backend/utils.py` (`calculate_gantt_grid_python`).
Il backend restituisce una matrice Gantt pre-elaborata `gantt_grid` contenente per ogni cella le adiacenze a 4 direzioni (`hasTop`, `hasBottom`, `hasLeft`, `hasRight`), le interruzioni fine settimana (`pauseAfter`, `resumeBefore`), gli spessori di bordo e lo stato di completamento.

### Eliminazione della Vulnerabilità su Matrici Bidimensionali Fisse
Grazie alla pre-elaborazione centralizzata sul server Python, non vi è più alcun rischio di disallineamento della griglia discreta o sovrapposizione casuale degli indici sul client:
* Il backend stabilisce dinamicamente la larghezza massima in base al numero massimo reale di colonne allocate nel Gantt.
* Il client esegue un parsing statico lineare tramite `GanttLayoutEngine.parseGrid(backendGanttGrid)` mappando fedelmente la struttura bidimensionale senza rischiare troncamenti (`Truncating`) o sovrapposizioni.
* Questo garantisce che la visualizzazione sul Canvas del custom painter rimanga perfettamente coerente con i vincoli del solver di ottimizzazione.

---

## 4. DEAD WIDGETS & ORPHAN FILES

* **Rimozione di `addWorkingDays`:**
  La funzione legacy `addWorkingDays` in `lib/core/date_utils.dart` è stata completamente eliminata.
* **Rimozione di `task_cell_content.dart` e `gantt_tooltip.dart`:**
  Entrambi i file sono stati deprecati e svuotati dopo la migrazione al rendering ad alte prestazioni su Canvas (`GanttTasksPainter`).
* **Svuotamento di `layout_solver.py`:**
  Il file backend `layout_solver.py` è stato svuotato. La logica di layout è ora in `align_schedule_to_matrix` all'interno di `utils.py`.


---

## 5. PERSISTENZA KPI E GANTT NEGLI SCENARI

### Salvataggio dei Risultati del Backend in ScenarioModel
* **Problema precedente:** I file scenario `.json` contenevano solo lo schedule grezzo e i cantieri. Ricaricando uno scenario, i KPI mostravano 0% fino al completamento della chiamata `/recompute`.
* **Soluzione implementata:** `ScenarioModel` in [scenario_model.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/models/scenario_model.dart) include ora i campi opzionali:
  - `backendKpis`: `Map<String, dynamic>?` — l'ultimo set di KPI calcolati dal backend.
  - `backendGanttGrid`: `List<dynamic>?` — la griglia Gantt pre-elaborata dal backend.
* **Serializzazione:** Entrambi i campi sono inclusi in `toMap()` e deserializzati in `fromMap()`, garantendo la persistenza nei file `.json` degli scenari.
* **Caricamento istantaneo:** All'apertura di uno scenario, `loadScenario` in [scenario_state.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/state/scenario_state.dart) passa immediatamente questi dati a `solver.loadResults(...)` prima che la chiamata `/recompute` di resincronizzazione si completi.
* **Resincronizzazione in background:** `SolverState.recomputeKPIsFromServer()` viene comunque invocato dopo il caricamento per aggiornare i dati con la versione più recente calcolata dal backend attivo.


---

## 5. RECENT ARCHITECTURAL IMPROVEMENTS (V2)

### 5.1 Separazione Dati Sorgente vs Dati Lavorati
* **Stato Immutabile Excel (`_sourceTasks`):** Introdotto in `DataState`. Gli oggetti originati dall'importazione Excel rimangono inalterati come Single Source of Truth.
* **Stato Attivo Sessione (`_tasks`):** Mantiene lo scenario di lavoro mutabile corrente.
* **Ripristino Puntuale:** Aggiunto il pulsante "Ripristina" in `DetailsPanel` collegato a `restoreOriginalTask(taskId)` per resettare singoli cantieri (e fondere gli split attivi) alla forma originaria, ricollocandoli nell'ordine corretto.

### 5.2 Shadow State (Sandbox Mode)
* **Logica Sandbox:** `DataState` offre una transazione sandbox attivata all'apertura del `TaskManagementDialog`. Le letture e modifiche agiscono sulla lista `_draftTasks`.
* **Transazioni Confermate:** Premendo "Salva Scenario", le modifiche vengono trasferite su `_tasks` notificando l'applicazione. Premendo "Annulla" o chiudendo il dialogo con la "X", le modifiche vengono scartate senza effetti collaterali sulla UI e sui KPI.

### 5.3 Step-Wizard & Validazione Inline in Tempo Reale
* **Blocco Ottimizzazione:** Il pulsante **OTTIMIZZA AGENDA** in `AppHeader` viene disabilitato se l'Excel non è caricato, se il solver è bloccato (`isSolverLocked`) o se sono presenti errori di validazione.
* **Blocco Salvataggio Sandbox:** Il pulsante **Salva Scenario** nel dialogo viene disabilitato se sono presenti errori di validazione (es. `DueDate` antecedente alla `StartDate` forzata). I campi non conformi vengono evidenziati contestualmente in rosso.

### 5.4 Mappatura Colonne Excel Flessibile (UI Wizard)
* **MissingColumnsException:** Se le colonne minime richieste (`ID_Task` e `W_j`) non vengono rilevate in automatico nel file Excel/CSV/ODS, l'eccezione `MissingColumnsException` viene sollevata e catturata.
* **Mappatura Manuale (ColumnMappingDialog):** Il client interrompe l'importazione automatica e presenta all'utente un dialogo interattivo per mappare manualmente le colonne necessarie selezionandole tra le intestazioni lette dal file.
* **Caricamento con Custom Mapping:** Alla conferma dell'utente, viene invocato `loadFileWithMapping(...)` per caricare e validare correttamente il file con la mappatura personalizzata.

### 5.5 Assenza di Drag & Drop
* **Paradigma Solver-Driven**: La pianificazione è interamente delegata al motore CP-SAT. La UI non prevede alcuna gesture di trascinamento o riposizionamento manuale (drag & drop) dei cantieri. Tutte le modifiche avvengono in modo transazionale all'interno della sandbox di configurazione o dei pannelli e dialog dedicati.

### 5.6 Integrazione Configurazione Perfect Fit
* **weightperfectfitbonus**: Integrato in `AppConfigState` (tramite il getter `wPerfectFit`), `SolverWeightsConfig` (getter `weightPerfectFitBonus` e default `1000`) e `SolverMetadataRegistry.parameters` (range `[100, 10000]`). Viene serializzato in SharedPreferences e inviato come parte della configurazione del payload di ottimizzazione.


