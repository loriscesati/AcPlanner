# AcPlanner — Motore Solver & Pipeline Backend

## 1. Scopo del Motore
Il motore di calcolo (Python + Google OR-Tools CP-SAT) assegna in modo ottimizzato i cantieri ai giorni dell'orizzonte mensile rispettando i vincoli di capacità delle risorse umane (fungibili) e della flotta veicoli.

---

## 2. Pipeline Solver

```
[Payload JSON] 
     │
     ▼
1. Preprocessor (`preprocessor.py`) ──► Validazione vincoli hard, pruning date, calcolo profili teorici
     │
     ▼
2. Model Builder (`model_builder.py`) ──► Istanziazione variabili sparse e vincoli CP-SAT (`AddCumulative`)
     │
     ▼
3. Objective Builder (`objective_builder.py`) ──► Assegnazione pesi pesati (Funzione Obiettivo)
     │
     ▼
4. CP-SAT Solver (`solver_engine.py`) ──► Esecuzione calcolo single-threaded safe (`num_search_workers = 1`, log pre-solve variabili/vincoli)
     │
     ▼
5. Post-Processing & Alignment (`utils.py`) ──► `align_schedule_to_matrix` (Greedy lane matching e stabilità visiva)
     │
     ▼
6. KPI Calculation (`utils.py`) ──► `calculate_kpis_python` (SSOT) + `calculate_gantt_grid_python` (Griglia Gantt)
     │
     ▼
[JobStatusResponse JSON]
```

---

## 3. Funzione Obiettivo (Pesi Canonici SSOT)

La funzione obiettivo massimizza il punteggio globale combinando le componenti principali. I pesi predefiniti e i range sono definiti autoritativamente in `backend/models.py` (`SOLVER_SETTINGS_REGISTRY`):

| Componente | Chiave Canonica | Default SSOT | Min | Max | Step | Descrizione |
|---|---|---|---|---|---|---|
| **Completamento** | `completion_bonus` | `10.000.000` | `5.000.000` | `12.000.000` | `500.000` | Premio per ciascun cantiere completato al 100% |
| **Continuità** | `weight_multi_block_separation` | `-500.000` | `-20.000.000` | `-50.000` | `50.000` | Penalità per distanza temporale tra sotto-parti di cantieri spezzati |
| **Frammentazione** | `weight_multi_block_penalty` | `-500.000` | `-20.000.000` | `-50.000` | `50.000` | Penalità per frammentazione automatica del singolo cantiere in blocchi |
| **Saturazione** | `hourly_base` | `46.000` | `20.000` | `70.000` | `1.000` | Premio per ogni ora di lavoro effettivamente allocata |
| **Omogeneità** | `weight_week_homogeneity_penalty` | `-1.000` | `-10.000` | `0` | `500` | Penalità per sbilanciamento del carico tra le settimane |
| **Scadenze** | `weight_delay_penalty` | `-5.000` | `-20.000` | `0` | `500` | Penalità lineare per ritardo oltre la `Due_Date` pesata sulla taglia |
| **Weekend** | `weightperfectfitbonus` | `5.000` | `0` | `15.000` | `500` | Bonus per cantieri che evitano i giorni di weekend |
| **Compattazione** | `compaction_penalty` | `-10.000` | `-15.000` | `0` | `500` | Penalità per posticipare la chiusura dei cantieri nel mese |
| **Penalità Tempo**| `time_penalty_weight` | `100` | `1` | `200` | `10` | Peso relativo di penalizzazione del ritardo temporale |

---

## 4. Post-Processing & Allineamento Matrice (`utils.py`)

- **`align_schedule_to_matrix`**:
  - Trasforma le assegnazioni flat del solver in una griglia visiva a colonne fisse (`1..N_max`).
  - Esegue il lane matching greedy per massimizzare la continuità verticale ad alto livello ed evitare salti visivi di riga tra giorni contigui.
  - Sostituisce l'assegnazione nominale del solver con l'allineamento deterministico visivo.
- **Ricalcolo Residuo Terminal Day**:
  - Nel giorno finale di un cantiere con ore residue, Python ricalcola analiticamente la quota oraria esatta del turno terminale.

---

## 5. KPI & Griglia Gantt Ownership

- **Single Source of Truth (Backend)**:
  - **`calculate_kpis_python`** (`backend/utils.py`): Owner esclusivo di tutti i calcoli matematici delle metriche (ore pianificate, capacità teorica, saturazione, avanzamento reale, furgoni impegnati, multi-blocco).
  - **`calculate_gantt_grid_python`** (`backend/utils.py`): Owner esclusivo della generazione delle adiacenze visive a 4 direzioni e della matrice Gantt.
- **Ruolo Client Flutter**:
  - **`KpiEngine`** (`lib/services/kpi_engine.dart`): Non esegue calcoli matematici. Esegue **esclusivamente il parsing del JSON** `KpiResult.fromMap(backendKpis)` o fornisce un oggetto fallback con valori a zero prima dell'esecuzione.
  - **`GanttLayoutEngine`** (`lib/widgets/gantt/gantt_layout_engine.dart`): Non calcola adiacenze. Esegue il mapping visivo della griglia ricevuta dal backend.

---

## 6. Note Legacy / Fuori Scope

- **Modello ad Intervalli Compatti (V2)**: Il solver usa `OptionalIntervalVar` e `AddCumulative` sulla capacità aggregata dei giorni lavorabili.
- **Rimozione Modello V1 (Step-Based)**: Rimosse le vecchie variabili discrete `step_comp`, `step_on_day`, `day_of_step` e il vecchio solutore secondario `layout_solver.py`.
- **Nessun Drag & Drop**: Il Gantt è una matrice di sola lettura. Le modifiche avvengono tramite input/vincoli prima dell'ottimizzazione.

---

## 7. Open Questions
- *Auto-fill Stand-by*: Valutazione di un secondo passaggio facoltativo per allocare i cantieri in stand-by solo se la capacità residua a fine mese non è saturata.

---

## 8. Anti-Frammentazione & Gestione Orizzonte (Opzione 3B & Super-Malus Esponenziale Globale)
- **Penalità Quadratica Giorni Lavorativi di Buco (Opzione 3B)**:
  - Calcolata sull'asse degli indici dei giorni lavorativi `total_gap_days` (esclude chiusure festive e ferie).
  - Formulazione: $(\text{total\_gap\_days})^2 \times \text{QUADRATIC\_GAP\_PENALTY\_WEIGHT}$ (precalcolata via CP-SAT `AddElement` LUT).
- **Super-Malus Esponenziale Globale (-|(N^tot)^M| Modello 1)**:
  - Misura il numero totale di cantieri spezzati nel mese $M = \sum \text{is\_task\_frag}$ e applica una scala esponenziale $10^{M-1}$ (cappata a `GLOBAL_EXPONENTIAL_SPLIT_CAP = 10000` anti-overflow).
  - Formulazione: $-\left| \text{global\_exp\_mult\_var} \times \sum (\text{total\_quad\_gap}) \times \text{QUADRATIC\_GAP\_PENALTY\_WEIGHT} \right|$.
- **Penalità Spezzamento Cross-Mese**:
  - Attivata se una task è frammentata (`total_frag > 0`), inizia nel Mese 1 (`start_cal < M1`) e termina nel Mese 2 (`end_cal > M1`).
  - Formulazione: $\text{cross\_month\_split} \times (\text{COMPLETION\_BONUS\_TASK} \times 1.5 + \text{gap\_dur} \times 500)$.
