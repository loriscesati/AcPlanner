# AcPlanner — OR-Tools Engine Spec (AI-Compact)

## 1. Convenzioni
- **SOLVER_SCALE**: 100 (1h = 100 unità).
- **Indici**: t=task, tech=0..N-1, d=0..M.
- **Orizzonte**: Giorno 1 → Fine mese (`startdate` YYMM).
- **Variabili Sparse**: Pruning preventivo basato su ferie/chiusure.

## 2. Variabili
### 2.1 Decisionali
- `h[t,tech,d]`: Int [0, min(hmax, Wj, 2e9)]. Ore assegnate. Protezione overflow INT32 (ORTOOLS_MAX_INT).
- `on[t,tech,d]`: Bool (1 se `h > 0`).

### 2.2 Derivate (Flags)
- `working[t,d]`: Bool (sum(on) > 0).
- `isCompleted_solver[t]`: Bool (sum(h) == Wj * SCALE). Logica interna (con EOM override).
- `isCompleted_real[t]`: Bool (ore_fatte >= Wj * 0.99). Calcolato post-processing (Senza EOM override).
- `isStarted[t]`: Bool (sum(h) > 0).
- `stuck[t]`: Bool (`isStarted AND advanced >= 70% AND NOT isCompleted_solver AND d != last_working_day`).
- `snf[t]`: Bool (`Wj <= 60h AND isStarted AND NOT isCompleted_solver`).
- `span[t]`: Int (ultimo_day - primo_day).
- `underfill[tech,d]`: Int (`hmax - sum(h)` per tecnico attivo).
- `numDays[t]`: Int (giorni lavorati totali).
- `isTerminal[t,d]`: Bool (1 se working[t,d] AND sum(working[t, d+1..M]) == 0).
- `hasTerminal[tech,d]`: Bool (1 se sum(isTerminal assigned to tech, d) > 0).

## 3. Vincoli Hard
- **Capacità**: `sum(h) + switches * TravelBetweenTasks <= hmax[d]`.
- **Switch**: Max 1 cambio cantiere/day per tecnico.
- **Minimo**: `on == 1 => h >= 1h`.
- **Viaggio**: `h + TravelTime[t] <= hmax[d]` se `on == 1`.
- **Disponibilità**: `techs_available = Nmax - tecnico_indisponibile - demo - meccanico`.
- **Chiusura**: `hmax = 0` se `chiusura_aziendale OR domenica OR (sabato AND no straordinario)`.
- **Straordinario**: `hmax = Hmax` (o Hmax/2), `techs_available = num_tecnici` (override chiusura).
- **Furgoni**: `sum(working[t,d]) <= Nvans - meccanico - demo`.
- **Task Fissi**: Limitati a `[StartDate +/- MaxDeviation]`.
- **Time Fence**: Task pre-fence sono `IsFixed` automatici.
- **No-Gap**: Obbligatorio se `Wj < 48h` OR `PreemptionLock == true`.
- **Symmetry**: `monthlyHours[Ti] >= monthlyHours[Ti+1]`.

## 4. Funzione Obiettivo (Maximize)
### Tier 1 — Core (Milioni)
- **Completion**: `+2.000.000` per task chiuso.
- **Stuck**: `-3.000.000` per task in stallo.
- **SNF**: `-2.400.000` per task medi/piccoli non finiti.

### Tier 2 — Scadenze (Migliaia)
- **Early Finish**: `+50 * (M - d) * h`. Incentivo a lavorare subito (Front-loading).
- **Delay**: `-2.000 * h` post-scadenza.
- **Priority**: `+50 * LocalBoost * h`.
- **Soft Pin**: `-3.000 * h[t,d]` per `d < preferredDay`. Solo se `preferred_start_date != None` AND `NOT isFixed`.
- **Fragmentation**: `-1.500 * numDays`.

### Tier 3 — Qualità (Decine/Unità)
- **Continuity**: `+1.500` (consecutività task).
- **Stability**: `+2.000` (consecutività tecnico-task).
- **Span**: `-1.500 * span`. Incentivo a chiudere velocemente (Front-loading).
- **Concentration**: DISABILITATA (per massimizzare la saturazione).
- **Hourly Base**: `+500 * h`. Premio massiccio per ogni ora lavorata (Saturazione).
- **Parallelism**: `+150` (per ogni assegnazione attiva).
- **Travel**: `-20 * TravelTime` (solo se multi-task).

### Tier 4 — Saturazione (Underfill)
- **Terminal Underfill**: `-1.000 * hours_void`. Ore vuote a fine giornata. Malus aumentato per forzare il riempimento dei furgoni.
- **Non-terminal Underfill**: `-10.000 * hours_void`. Ore vuote "nel mezzo". Malus critico.

## 5. Logica Speciale
- **Weekend Bridge**: Sab/dom senza straordinario NON interrompono continuità/stabilità.
- **EOM Override**: `stuck[t] = 0` forzato l'ultimo giorno lavorabile del mese (solo per `isCompleted_solver`).
- **Search Workers**: 8 threads paralleli.
- **Domain Tightening**: h in `[0, residuo]`.

## 6. Algoritmo align_schedule_to_matrix

### Input
- **formatted_results**: dizionario date -> lista di slot (None = vuoto).
- **n_max**: numero massimo di colonne.
- **techs_available**: dizionario data -> int (tecnici disponibili quel giorno).

### Strutture dati interne
- **prev_layout**: dict[int, str] — col_index -> task_id del giorno precedente.
- **task_history**: defaultdict[str, int] — task_id -> giorni consecutivi attivi.

### Fase 1: costruzione blocchi
Per ogni giorno: raggruppa le entry per task_id, calcola `width` = numero entry.

### Fase 2: calcolo anchor
Per ogni blocco: trova le colonne occupate da quel `task_id` in `prev_layout`.
`anchor_cols` = colonne del giorno precedente per quel task.

### Fase 3: posizionamento (priority sort + overlap score)
- **Ordine**: task_history decrescente → width decrescente → taskId lessicografico.
- Per ogni blocco: trova tutti gli intervalli contigui liberi di ampiezza `width`.
- **Score intervallo**: `overlap * 1000 - distance * 10`.
- Scegli il massimo. Pareggio: centroide più vicino al centro, poi più a sinistra.
- **Fallback**: Frammentazione forzata SOLO se nessun intervallo contiguo esiste in tutto il giorno lavorabile.

### Fase 4: aggiornamento stato
- Aggiorna `prev_layout` con le colonne assegnate nel giorno corrente.
- Aggiorna `task_history`: +1 per i task presenti, reset a 0 per gli assenti.

### Invarianti post-processing
- `slots.length == n_max` sempre.
- Colonne `>= techs_available[d]` sempre `None`.
- Nessuna entry cambia giorno, taskId o hours.

### Fallback
Se `validate_post_processing` fallisce: chiama `fallback_raw_mapping`.

## 7. Architettura Modulare (Core Solver)
Il solver è suddiviso in componenti specializzati per massimizzare manutenibilità e testabilità:
- **SolverContext**: Container dello stato (modello, variabili, parametri).
- **Preprocessor**: Gestione auto-split, time-fence e pruning orizzonte.
- **ModelBuilder**: Creazione variabili decisionali e vincoli hard.
- **ObjectiveBuilder**: Costruzione Tiered Objective Function.

## 8. Stabilità e Safety Guards
Per prevenire Segmentation Fault nel kernel C++ di OR-Tools:
- **Pre-check (validate_tasks)**: Validazione istantanea dei task prima del solving (range Wj, TravelTime, Nmax).
- **Domain Validation**: Ogni `NewIntVar` è sanitizzata (`max(0, int(val))`) e limitata a `ORTOOLS_MAX_INT` (2.000.000.000).
- **Auto-Correction**: `N_max_local_j` <= 0 viene forzato a 1; se > `N_max` viene limitato a `N_max`.
- **Diagnostic Tracing**: Sistema `[TRACE_STEP]` a 10 livelli per localizzare crash millisecondo per millisecondo.

## 9. TODO e Limitazioni
- **IMPLEMENTATO**: Soft Pin `preferred_start_date` weight=1000 Tier 2. Vedere functional_spec §4.5.
- **Anti-Parallelization**: Effetto indiretto (Completion + Fragmentation).
- **Split Task_B**: DueDate fissa a YYMM+1.
- **Infeasible**: Nessun feedback visuale se non esiste soluzione.
