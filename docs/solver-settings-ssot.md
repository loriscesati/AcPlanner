# AcPlanner — Solver Settings (SSOT)

Contratto architetturale dei parametri di ottimizzazione tra backend Python e client Flutter.

---

## 1. Fonte di Verità (SSOT)
- **Registry Backend**: `backend/models.py` → `SOLVER_SETTINGS_REGISTRY`. Definisce autoritativamente `default`, `min`, `max`, `step`, `visible_in_ui` di ogni parametro.
- **Validazione API**: `GlobalSettings` (modello Pydantic) estrae dinamicamente i vincoli di validazione (`ge`, `le`, `multiple_of`) direttamente dal registry per validare i payload.

---

## 2. Ruoli per Layer
| Layer | Ruolo | Modulo |
|---|---|---|
| **Backend Registry** | Definisce SSOT parametri, range, step, visibilità | `backend/models.py` |
| **Backend API** | Validazione cruda payload ingresso | `backend/main.py` |
| **Flutter Registry** | Copia statica di bootstrap (avvio offline) sovrascrivibile via `/metadata/schema` | `lib/models/planner_models.dart` |
| **Flutter Normalizzazione** | Sanitizzazione da salvataggi legacy su disco | `_normalizeValue` in `planner_models.dart` |

---

## 3. Parametri Visibili (9)
| Chiave | Default | Min | Max | Step |
|---|---|---|---|---|
| `relative_gap_limit` | 0.005 | 0.0001 | 0.01 | 0.0005 |
| `max_time_in_seconds` | 180 | 60 | 900 | 60 |
| `weight_multi_block_separation` | -500000 | -20000000 | -50000 | 50000 |
| `weight_multi_block_penalty` | -500000 | -20000000 | -50000 | 50000 |
| `weight_week_homogeneity_penalty` | -1000 | -10000 | 0 | 500 |
| `weight_delay_penalty` | -5000 | -20000 | 0 | 500 |
| `weightperfectfitbonus` | 5000 | 0 | 15000 | 500 |
| `completion_bonus` | 10000000 | 5000000 | 12000000 | 500000 |
| `hourly_base` | 46000 | 20000 | 70000 | 1000 |

*(Nota: `weightperfectfitbonus` preserva la nomenclatura non-snake_case per backward compatibility).*

---

## 4. Invarianti e Guardrails (Anti-Drift)
1. **Verità Unidirezionale**: Il backend detta legge. Il Flutter Sync sovrascrive sempre il fallback client alla prima connessione, usando i dati di `/metadata/schema`.
2. **Getter Safety Net**: I default fallback inline nel client Flutter (es. `?? -500000`) devono specchiare rigorosamente `SOLVER_SETTINGS_REGISTRY`.
3. **Strict Payload**: Nessuna chiave legacy (es. vecchi parametri del modello V1 a step) deve mai essere inviata nel payload JSON al backend.
4. **Parametri Interni e Protezione Frontend**: Parametri algoritmici interni come `front_loading_bias` e `penalty_factors` sono censiti nel registry backend per garantire l'integrità dello schema Pydantic, ma protetti dal flag `visible_in_ui: False` per non inquinarne l'esposizione o l'invio dal frontend.
5. **Test di Protezione**:
   - `Flutter`: 6 test di schema (`solver_state_test.dart`) verificano l'assenza di chiavi deprecate, il corretto mapping per le sole 9 chiavi attese e la quantizzazione sicura dei double (`_quantizeToStep`).
   - `Backend`: `test_split_tasks.py::test_solver_settings_schema_drift` assicura matematicamente che non si introducano mai discrepanze tra Pydantic schema e chiavi del Registry.
