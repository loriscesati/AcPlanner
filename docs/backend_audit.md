# AcPlanner — Audit & Invarianti Architetturali Backend

## 1. Scopo
Documento di riferimento per l'architettura del backend Python (FastAPI + OR-Tools CP-SAT). Definisce gli endpoint ufficiali, la pipeline di calcolo, i modelli canonici ed i guardrail anti-drift col frontend.

---

## 2. Endpoint Attivi (`backend/main.py`)

| Metodo | Path | Descrizione | Modello Input / Output |
|---|---|---|---|
| `POST` | `/optimize` | Avvia un job di ottimizzazione asincrono | `OptimizationRequest` ──► `JobStartResponse` (`job_id`) |
| `GET` | `/status/{job_id}` | Polling stato job, metriche e risultati | Path parameter ──► `JobStatusResponse` |
| `GET` | `/metadata/schema` | Espone lo schema OpenAPI Pydantic dei pesi | Query/Response ──► JSON Schema `GlobalSettings` |
| `GET` | `/health` | Diagnostic ping di disponibilità backend | None ──► `{ "status": "ok" }` |

---

## 3. Pipeline Backend

1. **Ingestione & Validazione (`main.py`)**: Valida `OptimizationRequest` tramite Pydantic.
2. **Preprocessing (`core/solver/preprocessor.py`)**: Profilatura ore, pruning date, verifica compatibilità hard.
3. **Building Modello CP-SAT (`core/solver/model_builder.py`)**: Allocazione variabili sparse ed intervalli compatti (`AddCumulative`).
4. **Funzione Obiettivo (`core/solver/objective_builder.py`)**: Applicazione pesi pesati (SSOT `backend/models.py`).
5. **Solving (`core/solver/solver_engine.py`)**: Esecuzione CP-SAT multithread con timeout `max_time_in_seconds`.
6. **Post-Processing Visivo (`utils.py`)**: `align_schedule_to_matrix` (Greedy lane matching).
7. **KPI & Griglia Gantt (`utils.py`)**: `calculate_kpis_python` + `calculate_gantt_grid_python`.
8. **Sanity Check (`utils.py`)**: `perform_sanity_check` solleva `BackendConsistencyError` in caso di difformità.

---

## 4. Modelli Canonici (`backend/models.py`)

- **`SOLVER_SETTINGS_REGISTRY`**: **Single Source of Truth (SSOT)** per default, min, max, step e visibilità UI dei 10 parametri regolabili + 4 parametri generali.
- **`GlobalSettings`**: Modello Pydantic con validatori rigorosi (`ge`, `le`, `multiple_of`) generati dal registry.
- **`JobStatusResponse`**: Modello Pydantic della risposta di polling (contiene `schedule`, `kpis`, `gantt_grid`, `formatted_results`).

---

## 5. Post-Processing Canonico (`backend/utils.py`)

- **`align_schedule_to_matrix`**:
  - Sovrascrive gli ID tecnici nominali del solver (`T1`, `T2`) riassegnandoli a colonne visive trasparenti (`1..N_max`).
  - Minimizza i salti di corsia orizzontali per garantire la stabilità di rendering della griglia.
- **Ricalcolo Residuo Terminal Day**:
  - Python ricalcola analiticamente la quota oraria esatta del turno terminale per cantieri con residui di ore.

---

## 6. Guardrail Anti-Drift

- **Anti-Drift Schema Test**: `test_solver_settings_schema_drift` in `backend/test_split_tasks.py` assicura che ogni campo visibile in `SOLVER_SETTINGS_REGISTRY` sia presente in `GlobalSettings` e viceversa.
- **SSOT Calcoli Metriche**: Tutta la matematica dei KPI risiede in `calculate_kpis_python`. È vietato spostare o duplicare calcoli KPI nel frontend.
- **Sanity Check Obbligatorio**: `perform_sanity_check` valida che le ore totali del Gantt e dei KPI coincidano prima di segnare il job come `done`.

---

## 7. Legacy / Fuori Scope

- **`backend/layout_solver.py`**: Modulo storico deprecato e svuotato (77 byte). Inattivo.
- **Variabili Step-Based V1**: Rimosse dal modello CP-SAT (nessun uso di `step_comp` o `step_on_day`).
