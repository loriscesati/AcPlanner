# AcPlanner — Registro Owner Canonici

Definisce in modo stringente la paternità esclusiva delle logiche applicative (SSOT - Single Source of Truth) per prevenire derive architetturali e duplicazione del codice.

---

## 1. Mappa delle Responsabilità (SSOT)

| Dominio Logico | Owner Canonico | Moduli Vietati (Anti-Pattern) |
|---|---|---|
| **Pesi e Parametri Solver** | `backend/models.py` (`SOLVER_SETTINGS_REGISTRY`) | Duplicazione costanti e default in Flutter |
| **Calcolo KPI e Metriche** | `backend/utils.py` (`calculate_kpis_python`) | `KpiEngine` (Flutter) deve restare passivo al 100% |
| **Matrice Topologica Gantt** | `backend/utils.py` (`calculate_gantt_grid_python`) | `GanttLayoutEngine` non calcola adiacenze |
| **Allineamento Corsie Visuali** | `backend/utils.py` (`align_schedule_to_matrix`) | Logiche di spostamento riga in `LayoutState` |
| **Gestione Ciclo di Vita Job** | `backend/services/job_manager.py` | Accesso diretto/mutazione `jobs[id]` altrove |
| **Arresto Job (Atomic Stop)** | `backend/services/job_manager.py` (`stop_job`) | Terminazione manuale non lock-protected |
| **Estrazione Schedule & Progressi** | `backend/core/solver/schedule_extractor.py` | Calcolo progresso isolato in utils o frontend |
| **Pre-elaborazione & Logica M2** | `backend/core/solver/preprocessor.py` | Mapping timeframe dipendente da GUI/ID |
| **Diagnostica Infeasibility** | `backend/core/solver/debug_reporter.py` | Inferenza constraint violati su frontend |
| **Sanity Check Matematico** | `backend/utils.py` (`perform_sanity_check`) | Validazioni equivalenti su `ApiService` |
| **Mediator Reattività (UI)** | `lib/core/app_event_manager.dart` | Catene complesse di `ProxyProvider` |
| **Gestione I/O Scenari** | `lib/services/scenario_service.dart` | Lettura/scrittura diretta JSON da `State` |
| **Design System & Token UI** | `lib/theme.dart` / `lib/core/app_style.dart` | Stili inline (`Color`, magic paddings, inline font sizes) |
| **Finestre Modali & Dialog Frame** | `lib/widgets/shared/app_modal_window.dart` | Dialog custom senza child-injection canonico |
| **Bottoni e Card di Sezione** | `lib/widgets/shared/app_standard_button.dart` / `app_section_card.dart` | Styling eterogeneo di `ElevatedButton` o `Container` |

---

## 2. Invariante di De-Duplicazione
Qualsiasi logica (matematica, topologica, persistenza asincrona) deve essere **strettamente delegata** all'Owner Canonico preposto. 
Tentativi di re-implementare logiche di calcolo metriche (`KPI`), calcolo posizionale o alterazione diretta dello stato dei job in layer non competenti (es. client Flutter o endpoint API crudi) costituiscono una violazione architetturale critica e bloccante.
