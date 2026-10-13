# AcPlanner — Audit & Invarianti Architetturali Backend

## 1. Scopo
Memoria tecnica ad alta densità per l'architettura del backend Python (FastAPI + OR-Tools CP-SAT). Documenta invarianti architetturali, state management, modelli canonici e difese anti-drift.

---

## 2. Endpoint HTTP (`backend/main.py`)
| Metodo | Path | Descrizione |
|---|---|---|
| `POST` | `/optimize` | Avvia job di ottimizzazione asincrono (`OptimizationRequest` ──► `JobStartResponse`). |
| `GET` | `/status/{job_id}` | Polling asincrono: stato, metriche, progressi e risultati completi. |
| `POST` | `/optimize/stop/{job_id}` | Arresto atomico e thread-safe del job (delega a `JobManager.stop_job`). |
| `GET` | `/metadata/schema` | Espone OpenAPI JSON Schema di `GlobalSettings` per frontend. |
| `GET` | `/health` | Diagnostic ping di disponibilità backend (`{"status": "ok"}`). |

---

## 3. Gestione Stato Asincrono (`JobManager`)
- **Thread Safety**: Ogni operazione di scrittura sui job (es. `update_job`, `stop_job`) è protetta dal lock reentrante `_lock`. Vietato l'accesso o la mutazione diretta del dizionario `jobs[jid]`.
- **Atomic Stop**: Il metodo `stop_job(job_id)` è l'unico punto di ingresso per cancellare un job, marcando simultaneamente `status="stopped"` e `stop_requested=True`.
- **Diagnostics Lifecycle**: I diagnostici di infeasibility (`solverDiagnostics`) vengono passati come `kwargs` a `update_job`. Sopravvivono all'operazione di `pruning` (eliminazione dei payload pesanti sui job vecchi) ma vengono rimossi durante l'`eviction` (capacità massima storia raggiunta). Logging gestito come fire-and-forget: `[JOB_DIAGNOSTICS] action=update_requested`.

---

## 4. Pipeline di Ottimizzazione CP-SAT
1. **Ingestione**: Validazione Pydantic rigorosa via `OptimizationRequest`.
2. **Preprocessing**: Profilatura ore, pruning date, calcolo M2 (scorporato dal suffisso ID `_B`, basato solo su logica di timeframe temporali).
3. **Modellazione (`model_builder.py`)**: Allocazione variabili CP-SAT (`AddCumulative`, intervals, booleans).
4. **Obiettivo (`objective_builder.py`)**: Applicazione pesi (`SOLVER_SETTINGS_REGISTRY`).
5. **Solving (`solver_engine.py`)**: Multithreading, timeout (`max_time_in_seconds`), callback di polling check `stop_requested`.
6. **Estrazione**: Propagazione coerente di `H_max` configurato nel calcolo dei progressi task.
7. **Post-Processing (`utils.py`)**: `align_schedule_to_matrix` (Stabilità della griglia Gantt e ottimizzazione salti riga).
8. **KPI & Sanity Check**: `calculate_kpis_python` calcola e valida la quadratura matematica ore. In caso di difformità solleva `BackendConsistencyError`.

---

## 5. Modelli e SSOT (Single Source of Truth)
- **`SOLVER_SETTINGS_REGISTRY` (`models.py`)**: SSOT assoluta per parametri e pesi (default, range, step, label UI).
- **`GlobalSettings`**: Validazione strict generata dinamicamente dal registry (`ge`, `le`, `multiple_of`).
- **`calculate_kpis_python`**: SSOT per le logiche dei KPI aziendali. Vietato ricalcolare metriche equivalenti sul frontend.

---

## 6. Guardrails e Invarianti
- **Anti-Drift Schema**: `test_solver_settings_schema_drift` impedisce discrepanze tra chiavi del registry e modello Pydantic.
- **Sanity Check Job**: Impedisce il salvataggio in stato `done` se il totale ore posizionate non coincide col computo metriche KPI.
- **Pruning Payload**: Snellimento automatico (`max_jobs_history`) dei vecchi job in RAM svuotando `gantt_grid` e `schedule` per evitare OOM, mantenendo solo status e diagnostica.

---

## 7. Legacy e Fuori Scope
- `backend/layout_solver.py`: Modulo storico deprecato (77 byte, inattivo).
- Variabili Step-Based V1: Architettura `step_comp` e `step_on_day` sostituita interamente da Intervals base.
