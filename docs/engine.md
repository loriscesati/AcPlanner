# AcPlanner — Motore Solver & Pipeline

## 1. Architettura & Pipeline CP-SAT
Il motore ottimizza l'allocazione mensile dei cantieri rispettando capacità risorse/veicoli.
- **Preprocessor (`preprocessor.py` / `time_utils.py`)**: Valida vincoli hard, normalizza date lavorative/orizzonti temporali ed esegue profiling timeframes (M2 svincolato dall'ID).
- **Model Builder (`model_builder.py`)**: Istanzia variabili e vincoli CP-SAT (approccio interval-based con `AddCumulative`).
- **Objective Builder (`objective_builder.py`)**: Inietta pesi SSOT. Integra super-malus esponenziali e gap quadratici.
- **Solver Engine (`solver_engine.py`)**: Esecuzione single-thread multijob (safe) monitorato via callback per timeout/early-stop.
- **Validation & Diagnostics (`validator.py`, `debug_reporter.py`)**: `manual_plan_validator.py` valida piani forzati (Draft); `trasferta_validator.py` verifica capienza logistica; `debug_reporter` isola infeasibility.
- **Extractor (`schedule_extractor.py`)**: Estrazione flat schedule e calcolo progressi (propagazione H_max).
- **Ricalcolo Sincrono (`main.py` `/recompute`)**: Modulo rapido per rigenerare KPI e layout visuale da schedule esistente a seguito di mutazioni manuali (Draft Mode), evitando l'esecuzione del solver CP-SAT completo.

## 2. Funzione Obiettivo e SSOT (`models.py`)
Pesi definiti e validati rigorosamente da `SOLVER_SETTINGS_REGISTRY` (SSOT).
- **Premi**: Completamento (`completion_bonus`), Saturazione oraria (`hourly_base`), Evitamento weekend (`weightperfectfitbonus`).
- **Penalità Generiche**: Compattazione (`compaction_penalty`), Ritardo date (`weight_delay_penalty`), Moltiplicatore tempo (`time_penalty_weight`).
- **Penalità Strutturali (Anti-Frammentazione)**:
  - **Quadratica (Opz. 3B)**: $(\text{total\_gap\_days})^2 \times \text{WEIGHT}$ calcolato su giorni lavorativi.
  - **Super-Malus Esponenziale Globale**: $-| \text{exp}(M) \times \sum(\text{gaps}) \times \text{WEIGHT} |$ con $M=$ tot cantieri spezzati.
  - **Spezzamento Cross-Mese**: Penalizzazione extra se un cantiere spazia frammentato tra M1 e M2.
  - **Omogeneità**: Penalità per sbilanciamento ore tra settimane (`weight_week_homogeneity_penalty`).

## 3. Post-Processing e Matrice (`utils.py`)
- **Stabilità Gantt (`align_schedule_to_matrix`)**: Trasforma schedule flat in matrice pre-renderizzata (`1..N_max`). Usa lane matching greedy per massimizzare la continuità su singola riga, minimizzando i salti visivi e sostituendo gli ID di solver con le corsie finali.
- **Residuo Day-Terminale**: Ricalcolo analitico in Python della quota oraria esatta dell'ultimo turno per compensare arrotondamenti ad ore intere nei cantieri parziali.

## 4. Ownership KPI & Layout
- **Backend (SSOT)**:
  - `calculate_kpis_python`: Unico owner del calcolo metriche (ore pianificate/teoriche, saturazione % M1/M2, progressi %). Funge da Sanity Check bloccante sia per `/optimize` che per `/recompute`.
  - `calculate_gantt_grid_python`: Generazione adiacenze e layout tabellare (incluse chiusure/weekend) per frontend.
- **Client Flutter (Passivo & Renderizzatore)**: 
  - `KpiEngine` parsa esclusivamente JSON.
  - `GanttLayoutEngine` esegue solo mapping visuale verso i ViewModels.
  - `GanttCanvasChart`: Renderizza la griglia in alta efficienza su Canvas virtualizzato. Divieto di Drag & Drop libero; modifiche permesse solo tramite transazioni point-and-click controllate in **Draft Mode** (N-a-M swap atomico).

## 5. Legacy & Fuori Scope
- **Rimossi**: Logica step-based (`step_comp`, `step_on_day`) sostituita da `OptionalIntervalVar`. Eliminato `layout_solver.py`.
- **Stand-by**: Allocazione post-solve stand-by valutata come opzione futura non in core model.

