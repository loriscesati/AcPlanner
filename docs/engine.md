# AcPlanner — OR-Tools Engine Spec (AI-Compact)

## 1. Convenzioni
- **SOLVER_SCALE**: 100 (1h = 100 unità).
- **Indici**: t=task, tech=0..N-1, d=0..M.
- **Orizzonte**: Giorno 1 → Fine mese (`startdate` YYMM).
- **Variabili Sparse**: Pruning preventivo basato su ferie/chiusure.

## 2. Variabili

> [!IMPORTANT]
> **Nota sulla Verità di Sistema (SSOT):** Il modello solver attuale (V2) ragiona per intervalli compatti e non fa più uso delle variabili legacy di assegnazione day-by-day (come step_comp, step_on_day, day_of_step). Se nel codice o in vecchi appunti compaiono queste variabili, esse sono da considerarsi modello storico/superato e NON lo stato reale attuale.

### 2.1 Decisionali (Modello ad Intervalli Compatti - SSOT Corrente)
Il solver usa l'interval scheduling nativo di CP-SAT con `AddCumulative` per allocare capacità aggregata sui giorni workable dell'orizzonte temporale.
- `is_completed[t]`: Bool (`BoolVar`). Determina se il task `t` è pianificato ed eseguito completamente.
- `start_A[t]`, `end_A[t]`: Int (`IntVar` [0..num_workable_days]). Giorno workable di inizio/fine per la parte principale `Interval_A` del task `t`.
- `start_B[t]`, `end_B[t]`: Int (`IntVar` [0..num_workable_days]). Giorno workable di inizio/fine per la parte residua `Interval_B` del task `t` (presente solo se `has_residuo` è True).
- `int_A[t]`: `OptionalIntervalVar`. Intervallo di pianificazione per la parte principale di durata fissa pari a `days_pieni` (attivo se `is_completed[t]` è True).
- `int_B[t]`: `OptionalIntervalVar`. Intervallo di pianificazione per la parte residua di durata fissa pari a `1` (attivo se `is_completed[t]` è True).
- `start_cal[t]`, `end_cal[t]`: Int (`IntVar` [0..horizon_days]). Giorno effettivo di calendario di inizio/fine cantiere, ottenuto mappando `start_A`/`end_B` tramite `AddElement` per gestire weekend e chiusure aziendali.

### 2.2 Derivate e Metriche (Post-processing o Vincoli Ausiliari)
- `working[t,d]`: Bool (`BoolVar`). Vale 1 se il task `t` è attivo sul calendario nel giorno `d` (ossia `start_cal <= d < end_cal` su giorno workable).
- `blockstart[t,d]`: Bool (`BoolVar`). Rileva l'inizio di un nuovo blocco di lavoro se `working_today[d] == 1` e `working_yesterday[d-1] == 0` su giorno workable.
- `numblocks[t]`: Int (`IntVar`). Numero totale di blocchi lavorativi discreti (interruzioni), calcolato sommando `blockstart[t,d]` sui giorni workable.
- `span_w[t]`: Int (`end_w - start_w`). Span del cantiere calcolato sui soli giorni lavorabili effettivi.
- `makespan`: Int [0..horizon_days]. Giorno di calendario massimo di fine tra tutti i cantieri pianificati/completati.
- `delay_j`: Int [0..horizon_days]. Ritardo effettivo di calendario rispetto alla scadenza impostata, calcolato come `max(0, end_cal[t] - (due_day + 1))`.
- `is_term[t,d]`: Bool. Vale 1 se il cantiere `t` è attivo nel giorno `d` e `d` è il suo ultimo giorno lavorativo (giorno terminale `end_w == w_idx + 1`).
- `dailytechs[t,d]`: Int. Numero di tecnici assegnati al task `t` nel giorno `d` (pari a `cap_tecnici` nei giorni pieni e `tecnici_residuo` nel giorno finale se `has_residuo` è True).
- `underfill[tech,d]`: Int. Ore residue vuote del turno del tecnico `tech` nel giorno `d` rispetto al limite giornaliero (`day_h_limit - ore_assegnate`). Diviso in `terminal_underfill` e `nonterminal_underfill` a seconda che il cantiere sia nel giorno terminale o intermedio.

### 2.3 Modello legacy superato
Le seguenti variabili ed approcci non sono più utilizzati nel solver corrente:
- **Niente `step_comp[s]`**: Non si utilizzano più vettori di step booleani per abilitare singolarmente ogni giorno di lavoro del task.
- **Niente `step_on_day[(s, d)]`**: Non esiste più la mappatura sparsa bidimensionale per tracciare quale passo del task cade in quale giorno dell'orizzonte.
- **Niente `day_of_step[s]`**: Non ci sono variabili per tracciare il giorno specifico di ciascuno step intermedio del cantiere.
- **Niente assegnazione identitaria tecnico-persona nel solver**: I tecnici sono risorse fungibili aggregate nel modello (saturate tramite `AddCumulative`).
- **Niente continuità hard via preemption lock**: La consecutività e i gap sono ottimizzati tramite logiche di costo soft (Multi-Block Penalty).
- **UI/Gantt disaccoppiata dal solving**: La stabilità visiva e il posizionamento delle righe non influenzano in alcun modo le variabili decisionali del solver. Il Gantt è una griglia di sola lettura consultiva e non supporta alcuna interazione di trascinamento manuale (drag & drop) o riposizionamento dei task.

## 3. Vincoli Hard
- **Modellazione ad Intervalli Compatti**: Il cantiere viene pianificato usando `NewOptionalIntervalVar` con durate fisse ricavate dal preprocessing dei profili di lavoro. Questo garantisce che ogni singola parte (`Interval_A` o `Interval_B`) avvenga in modo compatto e senza buchi interni.
- **Contiguità Assoluta del Residuo**: Se `has_residuo` è True, la parte principale e quella residua dello stesso cantiere sono vincolate a essere adiacenti nel calendario workable: `model.Add(end_A == start_B)`.
- **Capacità Aziendale Massima (Cumulative)**: La somma dei tecnici allocati in ciascun giorno non può superare la capacità aziendale `Nmax`. Questo vincolo è imposto in modo efficiente usando `model.AddCumulative` su tutti gli intervalli (inclusi finti intervalli per modellare le indisponibilità/ferie).
- **Capacità Veicoli (Cumulative)**: La somma dei furgoni occupati giornalmente (ciascun cantiere attivo consuma 1 furgone) non può superare `Nvans`. Imposto tramite `model.AddCumulative` su tutti gli intervalli attivi.
- **One-Task-Per-Day**: Ogni tecnico è assegnato ad al massimo 1 cantiere per giornata (vincolo hard).
- **Gestione Flessibile Scadenze (Due Date soft)**: Per prevenire la non-risolubilità (infeasibility) del modello, non ci sono vincoli rigidi (hard constraints) di completamento entro la `due_date`. Il rispetto della data di scadenza è gestito in modo soft tramite le penalità di ritardo (`weight_delay_penalty`) e i premi di completamento.
- **Task Fissi e Tolleranza (Fixed Start - Vincolo Hard)**: Un task con `IsFixed=true` è vincolato rigidamente dal modello CP-SAT tramite vincolo hard di inizio. Se `MaxDeviationj == 0`, il task deve iniziare esattamente sulla data prefissata (o su quella allineata in caso di festività). Se `MaxDeviationj > 0`, l'inizio è vincolato alla finestra hard `[StartDateUserj - MaxDeviationj, StartDateUserj + MaxDeviationj]`. Se la data prefissata ricade in un giorno non lavorativo, il pre-processing la allinea deterministicamente al primo giorno lavorativo successivo compreso nella finestra consentita. Se la finestra non include alcun giorno lavorativo, o se la data cade fuori orizzonte o nella time fence, il calcolo fallisce preventivamente con `MODEL_INVALID`.
- **Clamping Scadenza Antecedente e Priority Boost**: Se la data di scadenza (`Due_Date`) è passata (antecedente all'inizio dell'orizzonte temporale del solver), viene clampata al giorno `0` (offset 0) e la priorità del cantiere viene elevata al massimo (boost a 10.0).
- **Time Fence**: Task pre-fence sono considerati già consolidati e non modificabili.
- **Cantieri in Stand-by (Pausa ⏸️)**: I cantieri marcati con `is_standby=True` vengono filtrati preventivamente nel `preprocessor.py` e completamente esclusi dalle variabili decisionali del solutore (Opzione A). Non consumano risorse orarie e non compaiono sul Gantt.
- **ROADMAP TODO (Fase 2 - Auto-fill Cantieri in Stand-by)**: Pianificare una gestione multi-pass in cui i cantieri in Stand-by vengono posizionati facoltativamente dal solutore solo se la saturazione oraria dei cantieri principali non copre la capacità disponibile, affiancandoli preferenzialmente alla fase di chiusura del mese.
- **Symmetry**: Disabilitata di default (`GLOBAL_SYMMETRY_BREAKING = False` in `config.py`) per delegare il presolve di OR-Tools.
- **Turni Rigidi (Shifts)**: Nei giorni intermedi non terminali i tecnici allocati svolgono ore piene (`h == day_h_limit`). Nel giorno terminale le ore possono essere parziali.

## 4. Funzione Obiettivo (Maximize)

La funzione obiettivo del solver è semplificata e consolidata attorno a 3 pilastri soft principali + la saturazione oraria base:

### 1. COMPLETION_BONUS & COMPACTION
- **Completion**: `+5.000.000` per ciascun task/sotto-task completato al 100%. (STUCK_PENALTY eliminata per massimizzare la saturazione ed evitare stalli).
- **Compaction (Anticipation)**: `-2.000` moltiplicato per `end_cal[t]` (giorno di fine effettivo). Funge da tie-breaker per costringere il solver a compattare le assegnazioni e anticipare la chiusura dei cantieri, eliminando lo spalancamento delle ore (in particolare nel secondo mese).

### 2. MULTI_BLOCK_PENALTY
- Applicato se il cantiere viene spezzato in più blocchi di giorni lavorabili separati da giorni workable vuoti.
- Penalità progressiva basata sulla variabile `block_penalty_vars` calcolata in model_builder con LUT cubica.
- Default peso: **`-13.000.000`** per ciascun blocco extra oltre il primo (configurabile tramite `weight_multi_block_penalty`, range: [-16M, -10M]).

### 3. HOURLY_BASE
- Premio di saturazione: `+500` per ogni ora assegnata ai tecnici. Incentiva a saturare i turni e lavorare le ore richieste.

### 4. HOMOGENEITY_PENALTY (Primo Mese Settimanale + Secondo Mese Mensile)
- **Primo Mese (M1 - Settimanale)**: Penalità per disomogeneità del carico di lavoro settimanale. Calcola la deviazione assoluta tra la taglia dei cantieri attivi nella settimana e la taglia media globale di tutti i cantieri richiesti. La taglia di un cantiere è la somma degli elementi del suo vettore squadre (man-days).
  - Default peso: **`-2.000`** (configurabile tramite `weight_week_homogeneity_penalty`, range: [-5.000, -500]).
- **Secondo Mese (M2 - Mensile Aggregato)**: Unico termine mensile che confronta lo scostamento del carico di lavoro del secondo mese con il valore medio di riferimento dei soli task residui preparato nel preprocessing.
  - Peso: Scalato automaticamente a un quarto del peso settimanale (`weight_week_homogeneity_penalty // 4`) per garantirne il corretto impatto relativo e salvaguardato da guardrail di stabilità.

### 5. WEIGHTED_DELAY_PENALTY (Scadenza Soft Pesata)
- Penalità lineare applicata se il cantiere termina oltre la sua scadenza (`end_cal[t] > due_cal_idx`).
- Costo totale: `delay_var * size_weight * global_delay_weight`.
- `delay_var` è la variabile intera `max(0, end_cal[t] - due_cal_idx)`.
- `size_weight` è la costante precalcolata che misura la taglia del cantiere in man-days (somma delle risorse lavorative nel profilo del task).
- Default peso globale: `-1.000` per giorno di ritardo pesato (configurabile tramite `weight_delay_penalty`). Dotato di guardrail per non dominare il completamento.

### 6. PERFECT_FIT_BONUS (Ottimizzazione della Durata)
- Premio positivo applicato se la durata pianificata dal solver (in giorni workable, escludendo weekend e chiusure aziendali trasparenti) coincide esattamente con la durata minima teorica stimata a monte in preprocessing (`days_pieni + (1 se has_residuo)`).
- Si applica solo ai task completati al 100% (se il task non è completato, il bonus non è candidabile).
- Ogni cantiere splittato (`_A` / `_B`) viene trattato come entità indipendente e valutato separatamente.
- Peso configurabile: `weightperfectfitbonus` (Range: `[0, 5000]`, **Default: `4.500`**). Appartiene alla famiglia dei pesi della funzione obiettivo.


## 5. Logica Speciale & Debug Log Attesi
Il sistema produce log informativi per tracciare le metriche:
- **Preprocessor**:
  - `PREPROCESSOR_AUTOSPLIT_DISABLED` (conferma la cardinalità in/out intatta).
  - `PREPROCESSOR_MANUAL_SPLIT_DETECTED` (se rileva task splittati manualmente `_A`/`_B`).
- **ModelBuilder**:
  - `MODELBUILDER_PREEMPTIONLOCK_REMOVED` e `MODELBUILDER_NOGAP_HARD_DISABLED`.
  - `MODELBUILDER_DAILYTECHS_CREATED` e `MODELBUILDER_BLOCK_METRICS_CREATED`.
- **ObjectiveBuilder**:
  - `OBJECTIVE_REMOVED_TECH_STABILITY`, `OBJECTIVE_REMOVED_PARALLELISM`, `OBJECTIVE_REMOVED_OLD_CONTINUITY`.
  - `OBJECTIVE_TEAMTARGET_REWARD_ENABLED` e `OBJECTIVE_MULTIBLOCK_PENALTY_ENABLED`.
  - `OBJECTIVE_WEIGHT_GUARDRAIL_OK` (o `WARNING` se la gerarchia dei pesi è compromessa a runtime).

## 6. Algoritmo align_schedule_to_matrix

### Input
- **schedule**: dizionario raw assegnato dal solver.
- **n_max**: numero massimo di colonne (corsie tecnici).
- **techs_available**: lista giornaliera dei tecnici disponibili.

### Algoritmo di Layout (Greedy Interval Coloring - Puro Python)
L'allineamento visivo e la stabilità verticale delle corsie sono calcolati tramite un algoritmo greedy deterministico in Python (senza OR-Tools, `layout_solver.py` eliminato):

* **Fase 1: Continuità Visiva (Ancoraggio)**: Se un task attivo oggi era attivo nel giorno precedente (`mappa_corsie_ieri`), prova a collocarlo nello stesso indice di corsia (se libero e entro il limite giornaliero `limit = techs_available[d]`).
* **Fase 2: Riempimento Buchi (Fallback)**: Per i tecnici addizionali richiesti o per nuovi cantieri, alloca i compiti partendo dal primo slot libero da sinistra (indice `0..limit-1` dove `slots_oggi[i] == None`).

### Invarianti post-processing
- `slots.length == n_max` sempre.
- Colonne `>= techs_available[d]` sempre `None`.
- Nessuna entry cambia giorno, taskId o hours (la UI resta un post-processing disaccoppiato).
- Se `validate_post_processing` fallisce, chiama `fallback_raw_mapping`.

## 7. Architettura Modulare ed Esecuzione (Core Solver)
Il solver è suddiviso in componenti specializzati per massimizzare manutenibilità e testabilità:
- **SolverContext**: Container dello stato (modello, variabili, parametri).
- **Preprocessor**: Gestione time-fence e pruning orizzonte.
- **ModelBuilder**: Creazione variabili decisionali e vincoli hard.
- **ObjectiveBuilder**: Costruzione Tiered Objective Function (con guardrail sui pesi).
- **Parametri Esecuzione**:
  - **Timeout**: Massimo `60.0` secondi (`max_time_in_seconds = 60.0`).
  - **Parallelizzazione**: Ricerca parallela abilitata con numero di thread impostato a `max(2, multiprocessing.cpu_count())`.

## 8. Stabilità e Safety Guards & Invarianti Modello
Per prevenire Segmentation Fault ed assicurare correttezza di business:
- **Pre-check (validate_tasks)**: Validazione istantanea dei task prima del solving (range Wj, Nmax).
- **Domain Validation**: Ogni `NewIntVar` è sanitizzata (`max(0, int(val))`) e limitata a `ORTOOLS_MAX_INT` (2.000.000.000).
- **Fungibilità dei Tecnici**: I tecnici sono risorse matematicamente fungibili per il solver. Nessuna identità del tecnico specifico entra nel calcolo del punteggio.
- **Dominanza del Completamento**: Evitare un blocco extra non deve mai valere più del completare il cantiere (Tier 1 domina Tier 3).
- **Contenimento del Target**: Il premio team target complessivo non deve superare completion/stuck tier.
- **Progressione Monotona**: A parità di completamento, un aumento del numero di blocchi lavorativi peggiora sempre lo score complessivo della soluzione.
- **Neutralità Giorno Terminale**: Il giorno terminale è esentato dalla vicinanza al target dei tecnici per permettere la chiusura del residuo con team ridotto.
- **Rimozione dei Pesi Legacy**: I parametri obsoleti (es. `weight_tech_stability_bonus`, `split_threshold`, `weight_continuity_bonus`, `threshold_medium_task_limit`) sono stati fisicamente eliminati dallo schema del backend e dal modello `GlobalSettings`. Per robustezza, l'applicazione Dart esegue una bonifica silenziosa (`_cleanAndMigrateLegacyWeights`) all'avvio o caricamento di scenari legacy per ripulire eventuali vecchi file persistiti senza causare crash.
- **Calcolo Giornate Necessarie (Sidebar UI)**: Il numero di giornate lavorative richieste visualizzato nella sidebar è calcolato in modo uniforme alla Gestione Cantieri basandosi sulla formula: `ceil(hours * bufferTime / (maxTechs * hMax))`, garantendo coerenza numerica e arrotondamento per eccesso all'unità intera.
- **Stato di Completamento Progetto**: Ogni parte derivata da uno split manuale (es. sotto-task `_A` e `_B`) viene trattata come progetto indipendente sia nel frontend (nella lista dei cantieri, nei KPI e nel calcolo del WIP) sia nel backend. La rimozione dalla sezione "Da fare" o il calcolo del progresso avviene in modo autonomo per ciascuna parte, senza considerare l'ID base comune. Il progresso di ciascuna parte è calcolato come `planned / total` (media pesata).

## 9. Validation Matrix

La seguente matrice descrive i comportamenti attesi del solver a seguito della rifattorizzazione sul modello soft di continuità e allineamento team:

| Principio / Comportamento | Descrizione e Regola di Validazione |
| :--- | :--- |
| **1. Auto-split disabilitato** | Il preprocessing non deve mai splittare automaticamente i task di grandi dimensioni in task A/B virtuali. I task in uscita coincidono con quelli in ingresso. |
| **2. PreemptionLock rimosso** | Nessun vincolo hard di no-gap obbligatorio è attivo. I gap temporali sono gestiti interamente via penalità soft di qualità. |
| **3. Tecnici fungibili** | I tecnici rimangono risorse fungibili per il solver. Non esiste alcun premio legato alla stabilità dell'identità del singolo tecnico (`weighttechstabilitybonus` rimosso). |
| **4. Team target come preferenza** | La vicinanza al target `Nmaxlocalj` è una preferenza forte (premio soft), non un vincolo hard. Il solver alloca i tecnici preferendo il target dove possibile. |
| **5. Giorno terminale permissivo** | Nell'ultimo giorno di lavorazione del cantiere, il solver è libero di allocare meno tecnici del target (senza penalità underfill o di vicinanza) per smaltire il residuo. |
| **6. Blocchi multipli peggiorativi** | A parità di completamento orario, una soluzione con un numero maggiore di blocchi distinti di lavoro riceve una penalità progressivamente cumulativa peggiorando lo score. |
| **7. Dominanza del completamento** | I pesi di completamento (Tier 1) dominano le penalità multi-blocco. Il solver non deve mai preferire lasciare incompleto un cantiere solo per evitare un blocco extra. |
| **8. Weekend/chiusure neutrali** | Le giornate di chiusura aziendale e i weekend non interrompono la continuità lavorativa: due giorni lavorati separati solo da weekend/chiusura contano come blocco unico. |
| **9. UI disaccoppiata** | La stabilità visiva e il posizionamento delle colonne (layout Gantt) sono gestiti esclusivamente nel post-processing (`align_schedule_to_matrix`), senza impatto sul solving. |
| **10. Contratto formattedresults** | L'output JSON formattato per la UI mantiene invariata la struttura a slots per compatibilità retroattiva con il frontend. |

### Esempi di Sequenze Giornaliere (Target = 2)

Per un task con `Nmaxlocalj = 2` su giorni lavorabili consecutivi:
- **`2-2-2-1` (Buono)**: Il solver lavora a target nei giorni intermedi e riduce a 1 nel giorno terminale per smaltire il residuo (ammesso e ottimale).
- **`2-3-3-2` (Accettabile)**: Sforamento del target nei giorni intermedi per accelerare la chiusura, ammesso se la capacità totale e il limite massimo di tecnici lo consentono.
- **`2-1-2` (Cattivo)**: Presenza di una giornata non terminale sottodimensionata (penalizzato dal premio team target).
- **`2-0-2-0-2` (Pessimo)**: Frammentazione su giorni lavorabili con gap intermedi lavorabili (fortemente penalizzato da `Multi-Block Penalty`).

---

## 10. Expected Debug Logs

I log diagnostici prodotti dal sistema per validare le operazioni e i test includono:

### Log del Preprocessing e del Model Builder
- `[PREPROCESS] PREPROCESSOR_AUTOSPLIT_DISABLED total_tasks_in=... total_tasks_out=...`
- `[PREPROCESS] PREPROCESSOR_MANUAL_SPLIT_DETECTED task_id=...`
- `[MODEL] MODELBUILDER_PREEMPTIONLOCK_REMOVED`
- `[MODEL] MODELBUILDER_NOGAP_HARD_DISABLED`
- `[MODEL] MODELBUILDER_DAILYTECHS_CREATED`
- `[MODEL] MODELBUILDER_BLOCK_METRICS_CREATED`

### Log dell'Objective Function
- `[OBJECTIVE] OBJECTIVE_REMOVED_TECH_STABILITY`
- `[OBJECTIVE] OBJECTIVE_REMOVED_PARALLELISM`
- `[OBJECTIVE] OBJECTIVE_REMOVED_OLD_CONTINUITY`
- `[OBJECTIVE] OBJECTIVE_TEAMTARGET_REWARD_ENABLED`
- `[OBJECTIVE] OBJECTIVE_MULTIBLOCK_PENALTY_ENABLED`
- `[OBJECTIVE] OBJECTIVE_WEIGHT_GUARDRAIL_OK`

### Log di Test e Diagnostica Backend
- `[TEST] TEST_DEBUG completed=...`
- `[TEST] TEST_DEBUG blocks=...`
- `[TEST] TEST_DEBUG dailytechs=...`
- `[DIAGNOSTIC] INFEASIBILITY_HINTS_MODEL_V2`
- `[DIAGNOSTIC] RESULT_DIAGNOSTICS_V2 task=... target=... blocks=...`

---

## 11. Legacy vs Attuale

| Caratteristica | Modello Legacy (Superato) | Modello V2 Attuale (Interval-Based) |
| :--- | :--- | :--- |
| **Ragionamento Base** | Day-by-day (assegnazione del singolo giorno di lavoro) | Intervalli compatti (`OptionalIntervalVar` int_A/int_B) |
| **Variabili Decisioni Core** | `step_comp`, `step_on_day`, `day_of_step` | `is_completed`, `start_A`/`end_A`, `start_B`/`end_B` |
| **Vincoli di Capacità** | Lineari basati sulla somma delle variabili di step giornaliere | Nativi CP-SAT `AddCumulative` su intervalli |
| **STUCK_PENALTY** | Attiva (penalizzava cantieri incompleti a fine mese) | **Rimossa/Disattivata** (la saturazione oraria è massimizzata) |
| **layout_solver.py** | Modulo solver dedicato per la griglia | **Eliminato/Deprecato** (griglia calcolata via post-processing greedy in `utils.py`) |
| **Identità Tecnici** | Nominali nel solving (T1, T2 vincolati) | Risorse fungibili aggregate (assegnazione estetica in post-solve) |
| **Gestione Continuità** | PreemptionLock rigido (vincolo hard) | Soft multi-blocco progressivo (LUT cubica su `num_blocks`) |
