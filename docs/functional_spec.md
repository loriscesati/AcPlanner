# AcPlanner — Specifica Funzionale

## 1. Scopo
Applicazione desktop (Flutter + Python OR-Tools) per l'ottimizzazione mensile dell'allocazione di cantieri a risorse umane fungibili e flotte veicoli.

---

## 2. Input Utente
- **Ingestione (Excel/CSV)**: `ID Task` (univoco), `W_j` (ore totali), `Due_Date` (scadenza), `Priorità` (peso), `StartDate_User_j` (vincolo inizio), `Max_Deviation_j` (tolleranza), `N_max_local_j` (target tecnici).
- **Configurazione Globale**: `H_max` (ore/turno), `N_max` (tecnici max), `N_vans` (furgoni max), `max_time_in_seconds` (timeout solver), `relative_gap_limit` (precisione).
- **Eccezioni Calendario (Modifiers)**:
  - *Assenze/Meccanico/Demo*: Riduzione puntuale capacità giornaliera (Tecnici/Furgoni).
  - *Chiusura Aziendale*: Blocco totale lavorazioni (`capacità = 0`).
  - *Straordinario*: Apertura straordinaria su weekend/festivi con cap dedicati.

---

## 3. Output Utente
- **Griglia Gantt**: Matrice visualizzata ad alte prestazioni via Canvas virtualizzato (`GanttCanvasChart`).
  - **Modalità Consultazione**: Lettura protetta senza interazioni distruttive o Drag & Drop libero non vincolato.
  - **Modalità Draft (Mutazione Controllata)**: Interfaccia interattiva point-and-click per swap atomico N-a-M tra cantieri, con selezione singola o a intervallo (Shift-click).
- **KPI Aziendali**: Calcolati rigorosamente dal Backend (Saturazione %, Completamento, Utilizzo Furgoni, Frammentazione). Client totalmente passivo.
- **I/O e Persistenza (`ScenarioModel`)**: File JSON su disco (scenari e autosave debounced) contenenti stato integrale: `tasks`, `modifiers`, `settings`, `schedule`, `backendKpis`, `backendGanttGrid` e cache metriche/`solverDiagnostics`. Export XLSX/CSV per reportistica esterna.

---

## 4. Regole di Dominio (Business Logic)
- **Fungibilità & Concorrenza**: Tecnici anonimi intercambiabili. Un tecnico lavora 1 task/giorno (vincolo hard).
- **Flotta Veicoli**: 1 Task attivo/giorno consuma 1 Furgone, a prescindere dai tecnici impiegati sul task.
- **Logica Mese 2 (M2)**: L'appartenenza temporale e l'omogeneità M2 è basata matematicamente sulle date di orizzonte, svincolata dal nome ID.
- **Split Manuale (_A / _B)**: Permette all'utente di dividere un cantiere. `_B` assorbe il residuo ore con priorità/stand-by indipendenti.
- **Stand-by (Pausa)**: Cantieri `is_standby=true` ignorati in ottimizzazione e senza consumo ore. (Visualizzati opachi).
- **Past Due Clamping**: Scadenze antecedenti l'orizzonte vengono clampate al Giorno 0 forzando la priorità (gestione arretrati).
- **Swap Interattivo N-a-M (Draft Mode)**:
  - Consente di scambiare blocchi temporali tra cantieri selezionando $N$ giorni dal task sorgente e accumulando $N$ giorni complessivi tra 1 o più task target.
  - Lo stato transitorio è confinato in `DraftingState`. Al commit (`confirmSwap`), la mutazione viene applicata a `DataState` e validata ricalcolando i risultati (via solver completo o sincrono `/recompute`).

---

## 5. Lifecyle Job & Feedback UI
| Stato | UI / Comportamento |
|---|---|
| `idle` / `queued` | Caricamento / job inoltrato in coda. |
| `processing` | Motore CP-SAT in esecuzione. UI non-bloccante con polling progressi %. Presenza pulsante per **Stop Atomico** dell'utente. |
| `OPTIMAL` / `FEASIBLE` | Risoluzione completata. Trigger re-render KPI e Matrice Gantt. |
| `INFEASIBLE` / `MODEL_INVALID` | Inammissibilità logica o vincoli conflittuali. UI mostra i `solverDiagnostics` salvati in persistenza. |
| `failed` | Eccezione Python o crash. |

- **Gestione Stop & Graceful Exit**: L'arresto interattivo (`stop_requested`) interrompe il solver restituendo la soluzione parziale se già trovata (`FEASIBLE`).
- **Ricalcolo Sincrono (`/recompute`)**: Endpoint dedicato per il ricalcolo istantaneo di metriche KPI e griglia visuale a valle di mutazioni manuali o modifiche puntuali, bypassando l'attesa del solver CP-SAT completo.
- **Safe SWIG Access**: L'accesso post-solve a OR-Tools C++ (`Value()`, `ObjectiveValue()`) è isolato tramite guardia/try-except per eludere access violation (Segfault Windows).

---

## 6. Roadmap e Future Estensioni
- **Auto-fill Stand-by (Pianificato)**: Algoritmo euristico post-ottimizzazione per allocare celermente cantieri marcati `is_standby=true` nelle ore residue rimaste libere (senza alterare la schedulazione ottima trovata dal solver CP-SAT per i cantieri prioritari).

