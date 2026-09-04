# Solver Settings — Single Source of Truth (SSOT)

> Questo documento formalizza il contratto architetturale dei solver settings
> tra backend Python e client Flutter nel progetto AcPlanner.

## 1. Fonte Canonica

La fonte canonica è:

```
backend/models.py → SOLVER_SETTINGS_REGISTRY
```

Ogni setting vi è definito con: `key`, `default`, `min`, `max`, `step`,
`visible_in_ui`, `deprecated`, `editable`.

Il modello Pydantic `GlobalSettings` (stesso file) applica i vincoli
di validazione (`ge`, `le`, `multiple_of`) direttamente dal registry.

## 2. Ruoli per Layer

| Layer | Ruolo | File |
|---|---|---|
| **Backend Registry** | Definisce chiavi, default, range, step, visibilità | `backend/models.py` |
| **Backend API/Pydantic** | Valida rigorosamente ogni payload in ingresso | `backend/models.py`, `backend/main.py` |
| **Flutter Registry (fallback)** | Copia statica di bootstrap per avvio offline | `lib/models/planner_models.dart` → `SolverMetadataRegistry` |
| **Flutter Sync** | Sovrascrive il fallback con i dati reali del backend | `updateFromSolverRegistry()`, `updateFromMetadataList()` |
| **Flutter Normalizzazione** | Compatibilità legacy al boundary di caricamento da disco | `_normalizeValue()` in `planner_models.dart` |
| **Flutter Payload** | Assembla il JSON inviato a `POST /optimize` | `AppConfigState` → `SolverWeightsConfig.toJson()` |

## 3. Parametri Visibili in UI (11)

| Chiave Canonica | Default | Min | Max | Step |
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
| `compaction_penalty` | -10000 | -15000 | 0 | 500 |
| `time_penalty_weight` | 100 | 1 | 200 | 10 |

> **Nota:** La chiave `weightperfectfitbonus` non segue la convenzione snake_case
> per compatibilità storica. Non rinominare senza allineare backend e client.

## 4. Regole Architetturali

1. **Il backend è la verità.** I default, range e step definiti in
   `SOLVER_SETTINGS_REGISTRY` sono autoritativi.

2. **Il fallback Flutter è solo bootstrap.** La lista `parameters` in
   `SolverMetadataRegistry` serve esclusivamente per l'avvio offline.
   Viene sovrascritta alla prima connessione col backend.

3. **La normalizzazione è solo compatibilità legacy.** Le funzioni
   `_normalizeValue`, `_quantizeToStep`, `_coerceToMetadataType` esistono
   per sanitizzare valori salvati su disco da versioni precedenti dell'app.
   Non sono una seconda fonte di verità.

4. **I getter inline sono safety net.** I fallback `?? -500000` nei getter
   di `SolverWeightsConfig` devono rispecchiare i default del backend.
   Non dovrebbero mai attivarsi se il registry è stato sincronizzato.

5. **Il payload non deve contenere chiavi legacy.** Il test anti-drift
   (`test 5` in `solver_state_test.dart`) verifica che chiavi deprecate
   non vengano mai inviate al backend.

## 5. Test di Protezione del Contratto

| Test | Cosa Protegge |
|---|---|
| `test 1` (Flutter) | Payload contiene tutte e sole le 10 chiavi `visible=true` |
| `test 2` (Flutter) | Valori nel payload = valori in AppConfigState |
| `test 3` (Flutter) | Normalizzazione legacy: `30 → 60` per `max_time_in_seconds` |
| `test 4` (Flutter) | Fallback statico include `time_penalty_weight` con metadati corretti |
| `test 5` (Flutter) | Nessuna chiave legacy nel payload |
| `test 6` (Flutter) | Quantizzazione step completa (int e double) |
| `test_solver_settings_schema_drift` (Backend) | Nessun drift tra `GlobalSettings` e `SOLVER_SETTINGS_REGISTRY` |

## 6. Procedura di Modifica di un Setting

1. Modificare `SOLVER_SETTINGS_REGISTRY` in `backend/models.py`.
2. Verificare che `GlobalSettings` (stesso file) usi i vincoli dal registry.
3. Eseguire `python backend/test_split_tasks.py` → `test_solver_settings_schema_drift`.
4. Aggiornare il fallback statico in `SolverMetadataRegistry` (`planner_models.dart`).
5. Aggiornare i fallback inline nei getter di `SolverWeightsConfig` se necessario.
6. Eseguire `flutter test test/solver_state_test.dart`.
7. Aggiornare questa tabella.
