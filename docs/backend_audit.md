# BACKEND AUDIT REPORT (SSOT)

Questo documento costituisce il Single Source of Truth (SSOT) per l'architettura e lo stato implementativo del backend del progetto AcPlanner.

---

## 1. API CONTRACT & SERIALIZZAZIONE

### Mappatura Struttura JSON Status Job
Il backend gestisce l'ottimizzazione in modo asincrono. L'endpoint di polling `/status/{job_id}` restituisce lo stato del job memorizzato in `JobManager`. Di seguito è dettagliata la struttura del payload JSON restituito in caso di successo (`status = "done"`).

| Chiave principale | Tipo | Descrizione |
| :--- | :--- | :--- |
| `job_id` | `str` | UUID identificativo del job di ottimizzazione. |
| `status` | `str` | Stato del calcolo (`queued`, `processing`, `done`, `failed`, `INFEASIBLE`, `MODEL_INVALID`). |
| `progress` | `int` | Percentuale di completamento del calcolo (0-100). |
| `result` | `list` | Elenco delle assegnazioni dettagliate (equivalente a `schedule`). |
| `error` | `str` \| `null` | Messaggio di errore in caso di fallimento. |
| `metrics` | `dict` \| `null` | Metriche parziali trasmesse in tempo reale durante la ricerca del solver. |
| `formatted_results` | `list` | Matrice a colonne fisse allineata per il calendario del frontend. |
| `tasks` | `list` | Lista dei cantieri di input arricchiti con indicatori di avanzamento reali. |
| `schedule` | `list` | Elenco completo delle assegnazioni arricchito con metriche e progressi individuali. |
| `solverDiagnostics` | `dict` | Diagnostiche avanzate di coesione temporale, blocchi e completamenti. |
| **`kpis`** | `dict` | KPI calcolati ufficialmente dal backend: `plannedHours`, `theoreticalCapacity`, `saturationIndex`, `completionRate`, `completedTasks`, `totalProjects`, `tasksWithMultiBlock`, ecc. |
| **`gantt_grid`** | `list` | Griglia Gantt pre-elaborata dal backend: lista di colonne, ognuna con lista di celle contenente adiacenze 4-direzioni, flag weekend e stato completamento. |

#### Dettaglio `schedule` / `result` (Lista di Oggetti)
Ogni elemento rappresenta l'assegnazione di un tecnico a un cantiere in una specifica data:

| Chiave | Tipo | Descrizione |
| :--- | :--- | :--- |
| `task_id` | `str` | Identificativo del cantiere (es: `"102"`, `"102_A"`, `"102_B"`). |
| `technician_id` | `str` | Identificativo nominale del tecnico assegnato dal solver (es: `"T1"`, `"T2"`). |
| `date` | `str` | Data dell'assegnazione nel formato `YYYY-MM-DD`. |
| `hours` | `float` | Ore assegnate al cantiere in quel giorno. |
| `start_cal` | `int` | Offset del giorno di inizio pianificato rispetto all'inizio del mese. |
| `end_cal` | `int` | Offset del giorno di fine pianificato rispetto all'inizio del mese. |
| `working_days_needed` | `int` | Giorni lavorativi teorici necessari stimati dal pre-processing. |
| `working_days_planned`| `int` | Giorni lavorativi effettivamente pianificati nella matrice. |
| `is_completed_solver`| `bool` | Flag di completamento logico del solver (se il cantiere è completato). |
| `is_completed_real`  | `bool` | Flag di completamento effettivo basato sul calcolo delle ore accumulate (soglia >= 99%). |
| `progress_real`       | `float` | Percentuale reale di avanzamento del cantiere (`ore_accumulate / target_wj`). |

#### Dettaglio `formatted_results` (Lista di Oggetti)
Rappresenta la matrice di allineamento per la visualizzazione a griglia fissa nel frontend:

| Chiave | Tipo | Descrizione |
| :--- | :--- | :--- |
| `date` | `str` | Data nel formato `YYYY-MM-DD`. |
| `slots` | `list` | Array di lunghezza fissa pari a `N_max`. Ciascun elemento può essere `null` o una lista contenente un dizionario con chiavi: `task_id` (str), `hours` (float), `tech` (str), `is_completed_solver` (bool), `is_completed_real` (bool), `progress_real` (float). |

#### Dettaglio `solverDiagnostics`
Struttura contenente metriche e diagnostiche aggregate post-calcolo:

| Chiave | Tipo | Descrizione |
| :--- | :--- | :--- |
| `tasks` | `dict` | Mappa `task_id` -> diagnostiche individuali: `targetTech`, `workedDays`, `numBlocks`, `isCompletedSolver`, `isCompletedReal`, `nonTerminalDailyTechs` (list), `terminalDayTechs` (int). |
| `global` | `dict` | Metriche globali del piano: `completedTasks`, `startedTasks`, `tasksWithMultiBlock`, `avgBlocksPerStartedTask`. |

---

### Punto Esatto di Serializzazione e Trasformazioni
La serializzazione avviene implicitamente tramite FastAPI che converte i dizionari e i modelli Pydantic in formato JSON. Tuttavia, vi sono due **trasformazioni non tracciate** a livello di variabili del solver durante il post-processing:

1. **Re-computation delle Ore Residue in Python:**
   In `solver.py` (`_extract_schedule`), per l'ultimo giorno lavorativo (`is_terminal`) di un cantiere avente un residuo di ore, il valore `hours` viene calcolato analiticamente tramite formula matematica Python e non letto dal modello CP-SAT:
   $$\text{hours} = \frac{W_j \times \text{buffer} - (\text{days\_pieni} \times \text{cap\_tecnici} \times H_{max})}{\text{tecnici\_residuo}}$$
   Il solver lavora solo con la presenza o meno dell'assegnazione e con ore nominali ridotte nei giorni di limite capacità giornalieri, lasciando alla logica Python la quadratura finale del residuo.

2. **Riassegnazione Nominale dei Tecnici (Anchor & Compaction):**
   In `utils.py` (`align_schedule_to_matrix`), l'ordine e gli ID dei tecnici nominali calcolati dal solver (es. `T1`, `T2`) vengono completamente sovrascritti e scartati. La colonna visiva finale (`tech` da `"1"` a `"N_max"`) viene assegnata dinamicamente per massimizzare la coesione visiva verticale ed evitare saltellamenti orizzontali (fragmentation visiva).

---

## 2. PIPELINE OR-TOOLS E VARIABILI DI STATO

### Elenco delle Variabili di Decisione CP-SAT

Le variabili utilizzate dal solver sono catalogate secondo il loro ruolo architetturale reale nel modello attuale (V2):

#### 2.1 Variabili Decisionali Reali (Interval-Based)
Queste sono le variabili principali ottimizzate dal motore di ricerca di OR-Tools:
*   **`completed_{t_idx}`** (`BoolVar`): Indica se il cantiere `t_idx` viene completato entro l'orizzonte. Range: `[0, 1]`.
*   **`start_cal_{t_idx}`** (`IntVar`): Giorno effettivo di calendario in cui comincia il cantiere. Range: `[0, horizon_days]`.
*   **`end_cal_{t_idx}`** (`IntVar`): Giorno effettivo di calendario in cui termina il cantiere. Range: `[0, horizon_days]`.
*   **`int_A[t]`** (`OptionalIntervalVar`): Intervallo principale del cantiere (attivo se completato, durata pari a `days_pieni`).
*   **`int_B[t]`** (`OptionalIntervalVar`): Intervallo residuo del cantiere (attivo se completato e se presente un residuo, durata pari a `1`).

#### 2.2 Metriche Derivate e Variabili Ausiliarie
Variabili calcolate tramite vincoli o utilizzate per le metriche della funzione obiettivo:
*   **`working_{t_idx}_{d}`** (`BoolVar`): Vale 1 se il cantiere `t_idx` è attivo nel giorno `d`. Range: `[0, 1]`.
*   **`assigned_techs_{t_idx}_{d}`** (`IntVar`): Numero di tecnici allocati sul cantiere `t_idx` nel giorno `d`. Range: `[0, cap_tecnici]`.
*   **`block_start_{t_idx}_{d}`** (`BoolVar`): Rileva se il giorno `d` segna l'inizio di un nuovo blocco consecutivo di lavoro. Range: `[0, 1]`.
*   **`num_blocks_{t_idx}`** (`IntVar`): Numero totale di blocchi lavorativi discreti in cui è suddiviso il cantiere. Range: `[0, len(block_starts)]`.
*   **`block_penalty_{t_idx}`** (`IntVar`): Valore della penalità associata al numero di blocchi (tramite `AddElement` con LUT cubica). Range: `[min_cost, 0]`.
*   **`delay_{t_idx}`** (`IntVar`): Ritardo in giorni solari rispetto alla scadenza (`Due_Date`), calcolato come `max(0, end_cal[t] - due_cal_idx)`. Range: `[0, horizon_days]`.
*   **`makespan`** (`IntVar`): Giorno di calendario massimo in cui si conclude l'ultimo cantiere completato. Range: `[0, horizon_days]`.
*   **`sm_score`** (`IntVar`): Deviazione mensile dell'omogeneità del secondo mese. Range: `[-max_dev_sm, max_dev_sm]`.
*   **`abs_sm_score`** (`IntVar`): Valore assoluto della deviazione del secondo mese per la funzione obiettivo. Range: `[0, max_dev_sm]`.

#### 2.3 Variabili di Controllo / Hard Constraint
*   **`vans_{t_idx}_{d}`** (`IntVar`): Numero di furgoni riservati per il cantiere `t_idx` nel giorno `d` (limitato a `[0, max_vans]`). Usata per garantire il vincolo hard di capacità dei veicoli.
*   **Vincoli di Data Inizio Forzata (Fixed Start)**:
    *   Mappati tramite i campi `fixed_cal_idx` e `fixed_work_idx` calcolati deterministicamente nel pre-processing.
    *   Se `IsFixed=true` e `Max_Deviation_j == 0`, viene imposto il vincolo hard `start_cal == fixed_cal_idx` condizionato al completamento del cantiere.
    *   Se `IsFixed=true` e `Max_Deviation_j > 0`, viene imposto il vincolo hard `start_cal` all'interno dell'intervallo `[fixed_cal_idx - Max_Deviation_j, fixed_cal_idx + Max_Deviation_j]`.
    *   La presenza di incongruenze bloccanti (data fuori orizzonte, time fence, o finestra oraria priva di giorni workable) viene intercettata dal preprocessing che forza la data a `"1970-01-01"`, inducendo il Gatekeeper di validazione a interrompere il calcolo restituendo `MODEL_INVALID`.
    *   **Assenza di Riposizionamento Manuale (No Drag & Drop)**: Il solvitore opera unicamente in base a vincoli ed obiettivi lineari. Non viene fornito alcun supporto a input di posizionamento manuale o drag & drop provenienti da operazioni grafiche.
    *   **Perfect Fit Bonus (Ottimizzazione della Durata)**: Il solvitore massimizza il termine `weightperfectfitbonus` (default `1000`) per ogni task completato al 100% che presenta `num_blocks == 1` (nessuna frammentazione intermedia lungo l'orizzonte workable). I sotto-task splittati `_A` e `_B` sono valutati in modo indipendente.


---

### Variabili Disconnesse e Ricalcoli Post-Solve (Python)

*   **`vans_{t_idx}_{d}` (Disconnessa da Obiettivo ed Export):**
    Utilizzata come vincolo hard per non superare il limite fisico dei furgoni disponibili (`N_vans`). Questa variabile non compare nella funzione obiettivo (nessun costo associato all'uso di furgoni) e il suo valore non viene mai estratto né esportato nel payload di risposta finale.
*   **`is_frag_{t_idx}` (Eliminata):**
    Variabile legacy rimossa dal modello attuale.
*   **Ricalcolo in Python delle Metriche Diagnostiche:**
    Le metriche aggregate e diagnostiche esportate in `solverDiagnostics` (es. `numBlocks`, `workedDays` e `isCompletedReal`) non sono lette direttamente dalle `IntVar` del solvitore. Al contrario, sono interamente ricalcolate a freddo in Python partendo dalle assegnazioni effettive nel dizionario dei risultati per evitare overhead nel modello CP-SAT.

---

### Context Drift Corretto & Modello Legacy Superato

> [!IMPORTANT]
> **Correzione di Context Drift:** Il vecchio modello basato su step giornalieri (variabili `step_comp`, `step_on_day`, `day_of_step`) e preemption lock rigido è da considerarsi **totalmente superato e deprecato**. Il backend adotta esclusivamente il modello ad intervalli compatti (V2) come unica sorgente di verità (SSOT). Eventuali riferimenti residui a vettori di step temporali o vincoli hard di consecutività nel codice storico non rispecchiano l'architettura attiva attuale.

---

### Analisi della Funzione Obiettivo e Pesi Inattivi

L'architettura della funzione obiettivo in `objective_builder.py` è stata completamente semplificata ed allineata.

*   **`STUCK_PENALTY` (Rimossa/Inattiva):**
    La penalità per cantieri iniziati ma incompleti a fine mese è stata completamente rimossa dal motore di ottimizzazione. Questo elimina blocchi artificiali o stalli che costringevano il solver a lasciare i tecnici inattivi (saturazione bloccata al 95% per evitare la penalità di stuck sui cantieri non completabili entro il mese). Il solver ora massimizza liberamente l'utilizzo delle ore di tutto il personale, e la qualità dei cantieri incompleti passati al mese successivo è controllata solo dalla penalità di frammentazione.
*   **Parametri Legacy Deprecati:** Tutti i coefficienti inutilizzati (`weight_early_completion_multiplier`, `weight_nonterminal_underfill_multiplier`, `weight_underfill_penalty`, `weight_early_finish_factor`, `weight_span_penalty`, ecc.) sono stati rimossi.
*   **Punti di Forza Attivi:** L'obiettivo è calcolato unicamente sulla somma di:
    - Completion Bonus (`+1.000.000` o `+5.000.000` fisso)
    - Compaction Penalty (`-2.000` * end_cal)
    - Multi-Block Penalty (regolato da `weight_multi_block_penalty`)
    - Hourly Base (`+20_000` o `+500` fisso per ora saturata)
    - Week Homogeneity Penalty (regolato da `weight_week_homogeneity_penalty` per il primo mese, con l'aggiunta del termine aggregato mensile per il secondo mese a un quarto del peso, autogestito da guardrail)
    - Weighted Delay Penalty (regolato da `weight_delay_penalty` e pesato per la taglia costante del cantiere `size_weight_j` in man-days)

---

## 3. DEAD CODE & CONTEXT DRIFT

### Analisi Statica del Codice Inattivo
Di seguito l'elenco delle classi, funzioni ed import dichiarati ma mai richiamati nel flusso di esecuzione che porta alla generazione dei risultati:

*   **Funzioni e Classi in `utils.py` (ora rimossi):**
    *   `preprocess_tasks_v2` e `UniformPartitionSampler` sono stati del tutto eliminati in quanto logiche stocastiche obsolete (sostituite da `core/solver/preprocessor.py`).
*   **Funzioni in `models.py` (Rimosse):**
    *   `calculate_task_work_profile` è stata rimossa, con il calcolo del profilo spostato interamente all'interno del metodo `TaskInput.get_work_profile`.

> [!WARNING]
> Il modulo `layout_solver.py` è **deprecato e disattivato** (svuotato). La logica di layout a griglia (greedy interval coloring) è stata interamente spostata all'interno di `align_schedule_to_matrix` in `backend/utils.py`, perciò `layout_solver.py` non viene più eseguito attivamente.

*   **Vettore `W_j_solver` in `TaskInput` (Rimosso):**
    Il campo `W_j_solver` è stato rimosso dal modello `TaskInput` in [models.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/models.py).
*   **Vettori di Input Custom `custom_vector`:**
    La gestione di `custom_vector` in `preprocessor.py` sovrascrive `N_max_local_j` e `W_j` del task a runtime. Sebbene questa logica esista, le restanti parti del calcolo si basano unicamente su `W_j` normalizzato, rendendo ridondante il calcolo di input non consumato direttamente dai motori OR-Tools attuali.
*   **Rimozione di `TravelBetweenTasks`:**
    Come indicato dai log espliciti nel codice (`TravelBetweenTasks rimosso dal post-processing`), vi sono riferimenti e predisposizioni per logiche di logistica e viaggio tra cantieri che sono state del tutto rimosse, lasciando residui di variabili e commenti inattivi.

---

## 4. RECENT ARCHITECTURAL IMPROVEMENTS (V2)

### 4.1 Schema Registry & Pydantic response_model
* **JobStatusResponse:** Introdotto in [models.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/models.py). Definisce il contratto di risposta formale e rigoroso per l'endpoint di polling `/status/{job_id}`, assicurando che tutte le chiavi (`formatted_results`, `schedule`, `tasks`, `solverDiagnostics`) siano validate e tipizzate all'uscita dal backend FastAPI.

### 4.2 Pre-Check Validation Gatekeeper
* **Gatekeeper Preventivo:** Implementato nel metodo `run_precheck_validation` all'interno della classe `PlanningSolver` in [solver.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/solver.py).
* **Controlli Effettuati:** Esegue controlli analitici sulle ore totali dei cantieri richieste rispetto alla capacità massima di ore dei tecnici del mese e verifica se vi siano cantieri fissati a data fissa fuori orizzonte temporale.
* **Comportamento di Errore:** Se la validazione fallisce, il backend blocca l'avvio del solver OR-Tools, ritorna immediatamente lo stato `MODEL_INVALID` e popola gli `infeasibility_hints` con i messaggi di errore descrittivi, riducendo a zero il tempo perso per il calcolo di modelli matematici intrinsecamente non conformi.

### 4.3 Calcolo KPI e Griglia Gantt sul Backend (SSOT)
* **Owner Canonico:** `calculate_kpis_python` e `calculate_gantt_grid_python` in [utils.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/utils.py).
* **Esecuzione:** Entrambe le funzioni vengono richiamate al termine di ogni ottimizzazione riuscita, prima di segnare il job come `DONE`. Il risultato viene incluso nel payload di risposta dell'endpoint `/status/{job_id}` sotto le chiavi `kpis` e `gantt_grid`.
* **KpiEngine (Dart) come Parser:** Il `KpiEngine` nel frontend non esegue più calcoli matematici propri. Si limita a deserializzare il dizionario `backendKpis` tramite `KpiResult.fromMap(map)`. Se `backendKpis` è `null` (es. scenario non ancora ottimizzato), restituisce un `KpiResult` con tutti valori a zero.

### 4.4 Sanity Check Logico Post-Calcolo
* **`perform_sanity_check(gantt_grid, kpis)`** in [utils.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/utils.py):
  - Confronta la somma delle ore nella griglia Gantt con `kpis['plannedHours']` (tolleranza ±1%).
  - Verifica che il numero di blocchi per ciascun task dichiarato in `gantt_grid` sia coerente con il numero di celle assegnate.
  - Solleva `BackendConsistencyError` se i controlli falliscono, impostando il job come `FAILED` prima di inviare dati incoerenti al client.

### 4.5 Endpoint /recompute (Sincrono)
* **`POST /recompute`** in [main.py](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/backend/main.py):
  - Accetta un `RecomputeRequest` (uguale a `OptimizationRequest` con in più il campo `schedule`).
  - Ricalcola sincronicamente KPI e griglia Gantt a partire da uno schedule esistente, senza rilanciare il solver CP-SAT.
  - Invocato dal client al caricamento di uno scenario salvato tramite `SolverState.recomputeKPIsFromServer()`, per allineare i dati con la logica backend più aggiornata.
  - Viene applicato il sanity check prima di restituire la risposta.
