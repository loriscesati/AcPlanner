# Registro degli Owner Canonici di Responsabilità

Questo registro definisce in modo stringente ed esclusivo la paternità delle logiche applicative di **AcPlanner**. L'obiettivo è prevenire la duplicazione del codice (DRY) e mantenere l'architettura pulita e manutenibile.

D'ora in poi, ogni modifica o nuova feature deve rispettare gli owner designati in questa tabella.

---

## 1. Mappa delle Responsabilità Canoniche

| Responsabilità / Logica | Owner Canonico (Modulo/Classe) | Moduli a cui è VIETATO duplicare la logica |
|:---|:---|:---|
| **Calcolo dei KPI & Metriche** | `backend/utils.py` (`calculate_kpis_python`) | `KpiEngine` (frontend - solo parsing), `SolverState`, `LayoutState`, widget della UI |
| **Generazione e Layout della Griglia Gantt** | `backend/utils.py` (`calculate_gantt_grid_python`) | `GanttLayoutEngine` (frontend - solo parsing), `LayoutState`, `GanttChart` |
| **Sanity Check e Convalida Dati (Backend)** | `backend/utils.py` (`perform_sanity_check`) | `main.py`, `solver.py` |
| **Sanity Check e Convalida Payload (Client)** | [ApiService](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/services/api_service.dart) (`validateIncomingPayload`) | `SolverState`, `LayoutState` |
| **Orchestrazione e Reattività di Stato** | [AppEventManager](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/core/app_event_manager.dart) | Inizializzatori locali o callback di UI inline |
| **Bus di Comunicazione Disaccoppiata** | [AppEventBus](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/core/event_bus.dart) | Stream locali o ChangeNotifierProxyProvider |
| **Persistenza & I/O Scenari** | [ScenarioService](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/services/scenario_service.dart) | `ScenarioState`, `DataState`, dialog o parser Excel |
| **Gestione degli Scenari (Stato)** | [ScenarioState](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/state/scenario_state.dart) | Dialog di gestione scenari, `PlannerScreen` |
| **Generazione del Payload del Solver** | [ApiService](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/services/api_service.dart) | `SolverState`, `DataState`, `AppConfigState` |
| **Allineamento della Matrice di Output** | `backend/utils.py` (`align_schedule_to_matrix`) | `solver.py` (backend), `SolverState` (frontend), `LayoutState` |
| **Diagnostica di Infeasibility** | `backend/solver.py` (`_generate_infeasibility_hints`) | `SolverState` (frontend), `InfeasibleDialog` |
| **Orchestrazione Principale UI** | [PlannerScreen](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/screens/planner_screen.dart) | `LeftSidebar`, `AppHeader`, `HeaderStatsRow`, `DetailsPanel` |

---

## 2. Regola d'Oro anti-duplicazione
* **Regola**: Qualsiasi widget o classe che necessiti di calcoli, formattazioni o dati legati alle responsabilità sopra elencate **deve delegare** la chiamata all'owner canonico tramite i metodi pubblici ufficiali o consumando i dati esposti dagli `State` allineati.
* **Sanzione architetturale**: Nuovi helper locali o duplicazioni matematiche di KPI o vettori di capacità all'interno di classi di UI comporteranno il rigetto immediato della Pull Request.
