# AcPlanner — System Map & Data Flow (AI-Compact)

## 1. Architettura
- **Frontend**: Flutter Desktop (Windows).
- **Backend**: Python (FastAPI + OR-Tools). Processo locale gestito dal frontend.
- **Comunicazione**: HTTP/JSON via `Dio` su `127.0.0.1`.
- **Discovery**: Path backend calcolato dinamicamente (Debug) via `Platform.script/Directory.current`. Dialog diagnostico se mancante.
- **Self-Termination**: Backend si chiude se `stdin` (Flutter) viene interrotto.

## 2. Moduli Python (backend/utils.py)
- `align_schedule_to_matrix(schedule, completed_task_ids, start_date_str, horizon_days, tasks, buffer_time, n_max, techs_available)`:
  Trasforma assegnazioni flat in matrice stabile. Algoritmo: usa `task_history` e `overlap score` (massimizzazione overlap con giorno precedente) per determinare l'ancora. Applica `priority sort` (history > width > tid) e gestisce il `forced fragmentation fallback` in caso di saturazione delle colonne contigue.
- `validate_post_processing(raw_schedule, formatted_results, n_max, techs_available)`:
  Verifica che il post-processing non abbia alterato le ore totali per giorno/task e rispetti la capacità giornaliera.
- `fallback_raw_mapping(schedule, n_max, horizon_days, base_date, completed_ids, task_targets, techs_available)`:
  Mappatura di emergenza 1:1 basata sugli ID tecnici originali se la validazione fallisce.

## 3. Moduli Dart (lib/services/gantt_layout_engine.dart)
- `GanttLayoutEngine.compute()`: Trasforma `formatted_results` in `GanttLayoutResult`. Unisce blocchi task contigui in un'unica cella per riga per ottimizzare il rendering.
- **Invariante**: `GanttDayLayout.cells.length` può variare, ma la somma degli `spanCols` per ogni giorno deve essere esattamente `Nmax`.
- **isFirstDay / isLastDay**: Calcolati per colonna+taskId confrontando il giorno lavorabile più vicino. Garantisce connessioni visive (silhouette) solo tra blocchi verticalmente allineati dello stesso progetto.

## 4. Contratto dati tra Python e Dart
- `formattedresults.slots`: lista di lunghezza `Nmax`. Ogni elemento è una lista di task objects (multi-task support) o `null` (corsia vuota).
- **Tecnici fungibili**: La colonna visiva è una "corsia" di lavoro riallocabile, non vincolata a un ID tecnico fisico.
- **Invarianza temporale**: Nessun task può cambiare giorno durante il post-processing; la data assegnata dal solver è definitiva.

## 5. Payload POST /optimize
### Request
```json
{
  "settings": {
    "Hmax": 6.0, "Nmax": 10, "Nvans": 10,
    "split_threshold": 120.0, "max_time_in_seconds": 30,
    "relative_gap_limit": 0.05, "weightcompletionbonus": 2000000, "..." : "..."
  },
  "tasks": [
    { "IDTask": "C-1", "Wj": 48.0, "DueDate": "2026-06-15", "PreemptionLock": false, "TravelTime": 0.5, "preferredStartDate": "2026-06-12" }
  ],
  "capacity_modifiers": [
    { "date": "2026-06-10", "tecnico_indisponibile": 2, "chiusura_aziendale": false, "meccanico": 1, "demo": 0, "straordinario": null }
  ],
  "startdate": "2606",
  "repairAfterDrop": true
}
```

### Parametri Job (POST /optimize)
| Campo | Tipo | Note |
|---|---|---|
| repairAfterDrop | bool | true solo per job da drag-drop. Loggato, non cambia solver logic. |
| preferredStartDate | date? | Soft pin data preferita. Omesso se null. |

## 6. Responsabilità
| Concetto | Backend | Frontend |
|---|---|---|
| Assegnazione ore | ✅ Calcolo e lane splitting | — |
| Slot vuoto (null) | ✅ Emette null | ✅ Identifica motivo (Ferie/Chiusura) |
| Split task virtuali | ✅ Preprocessore pre-solver | ✅ Riceve _A/_B, mostra [1/2]/[2/2] |
| Colore/Icone | — | ✅ Hash ID base e mapping tipi |
| KPI calcolo | — | ✅ LayoutState |
| Drag-drop edit | Dart: TaskModel update + job trigger | Python: riceve preferred_start_date, applica soft pin Tier 2 |

## 7. Ciclo di Vita Job
1. **POST**: Crea job → `jobid`.
2. **Polling**: Adattivo (500ms → 4s). Reset a 500ms su variazione progress.
3. **Last-Job-Wins**: Ignora risultati job obsoleti.
4. **Progress Remapping**: Interpola i salti (0→80) di CP-SAT via `ProgressThread`.

## 8. Formule KPI
- **Capacità**: `sum(techs_available[d] * hmax[d])`.
- **Saturazione**: `ore_pianificate / capacita_teorica`.
- **Furgoni**: `(Nvans - meccanico - demo) / Nvans`.
- **Avanzamento**: `progress_real` (media o max su ID base).
- **Cantieri**: `is_completed_real` (completati / totale ID base).

## 9. Sicurezza e Debug
- Validazione Pydantic (min/max) su ogni parametro.
- Log MD5 8char della configurazione a ogni run.
- **Payload Tracking**: Log MD5 completo `[PAYLOAD_SENT]` / `[PAYLOAD_RECEIVED]` per verifica parità Dart↔Python.
- Nessuna gestione UI per `INFEASIBLE`.
