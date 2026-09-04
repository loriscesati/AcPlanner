# AcPlanner — Specifica Funzionale

## 1. Scopo
AcPlanner è un'applicazione desktop (Flutter + Python OR-Tools) per la pianificazione mensile ottimizzata di cantieri e risorse umane fungibili.

---

## 2. Input Utente

### 2.1 File di Ingestione (Excel / CSV / ODS)
- **ID Task**: Stringa univoca identificativa del cantiere.
- **Ore (W_j)**: Monte ore totale richiesto.
- **Scadenza (Due_Date)**: Data obiettivo di fine cantiere (opzionale).
- **Priorità**: Peso relativo del cantiere (Default: 5).
- **IsFixed & StartDate_User_j**: Vincolo di inizio forzato (opzionale).
- **Max_Deviation_j**: Tolleranza in giorni per data forzata (Default: 0).
- **N_max_local_j**: Target di tecnici desiderati in parallelo per giorno.

### 2.2 Configurazione Globale (UI)
- **Ore Turno (H_max)**: Ore per turno per ogni tecnico (Default: 6.5h, Min: 1.0h, Max: 12.0h, Step: 0.5h).
- **Max Tecnici (N_max)**: Numero massimo di tecnici allocabili in parallelo (Default: 10, Min: 1, Max: 50).
- **Numero Furgoni (N_vans)**: Furgoni disponibili (Default: 6, Min: 1, Max: 20).
- **Timeout Calcolo (max_time_in_seconds)**: Limite tempo solver (Default: 180s, Min: 60s, Max: 900s).
- **Gap Relativo (relative_gap_limit)**: Precisione d'arresto (Default: 0.005, Min: 0.0001, Max: 0.01).

### 2.3 Modificatori di Capacità Giornaliera (DayCapacityModifiers)
- **Tecnico Indisponibile**: Riduzione del numero di tecnici disponibili nel giorno.
- **Chiusura Aziendale**: Blocco totale della capacità (tecnici disponibili = 0).
- **Meccanico**: Riduzione furgoni disponibili.
- **Demo**: Riduzione simultanea di 1 tecnico e 1 furgone.
- **Straordinario**: Pianificazione straordinario su weekend/chiusure (tecnici e ore max).

---

## 3. Output Utente

### 3.1 Griglia Gantt & Schedule
- **Schedule**: Assegnazione giornaliera ore/tecnici per ciascun cantiere.
- **Griglia Gantt**: Matrice di celle 1x1 discrete con adiacenze visive e indicatori di completamento.
- **Visualizzazione**: Consultiva di sola lettura (nessuna interazione Drag & Drop).

### 3.2 Metriche & KPI (Backend SSOT)
- **Saturazione Tecnici**: % ore lavorate su capacità teorica totale.
- **Tasso di Completamento**: % cantieri completati rispetto al totale.
- **Utilizzo Furgoni**: Media furgoni impegnati e warning flotta.
- **Indicatori Qualità**: Cantieri con multi-blocco, media blocchi per cantiere.

### 3.3 Esportazione & Persistenza
- **Export**: Generazione workbook Excel (.xlsx) o fogli CSV (.csv).
- **Scenari**: Salvataggio, caricamento ed eliminazione scenari in formato JSON.
- **Autosave**: Salvataggio automatico dello stato corrente in `autosave_draft.json` con debounce.

---

## 4. Regole Funzionali

- **Tecnici Fungibili**: I tecnici sono risorse intercambiabili organizzate in corsie lavorative.
- **1 Task per Tecnico/Giorno**: Un tecnico può lavorare su un solo cantiere al giorno (vincolo hard).
- **1 Furgone per Task Attivo**: Ogni cantiere attivo in un giorno consuma 1 furgone.
- **Split Manuale (_A / _B)**:
  - Divisione cantiere in due parti indipendenti (`_A` principale, `_B` residuo).
  - La parte `_B` nasce con regolazione ore e gestione autonoma dello stand-by.
- **Stand-by (Pausa ⏸️)**:
  - Cantieri marcati `is_standby=true` sono visualizzati con opacità ridotta.
  - Esclusi dall'ottimizzazione e dal consumo di capacità oraria.
- **Scadenze Antecedenti (Past Due Clamping)**:
  - Scadenze antecedenti all'orizzonte vengono clampate al giorno 0 con boost di priorità massimo.

---

## 5. Stati e Vincoli Operativi

| Stato Job Solver | Descrizione UI |
|---|---|
| `idle` | In attesa di caricamento o ottimizzazione |
| `queued` | Job inviato, in coda nel backend |
| `processing` | Solver in esecuzione (banner di stato non-bloccante con contatore tempo reale in secondi; griglia Gantt scorrevole ed ispezionabile) |
| `OPTIMAL` / `FEASIBLE` | Risultati calcolati con successo, schedule e Gantt aggiornati |
| `INFEASIBLE` / `MODEL_INVALID` / `UNKNOWN` | Errore o inammissibilità rilevata dal solver (dettagli diagnostici in dialog dedicato) |
| `failed` | Eccezione interna non gestita nel backend |

### Vincoli di Infeasibility, Protezione SWIG & Feedback Non-Bloccante
- L'esecuzione del solver espone un **banner di stato non-bloccante** in cima alla schermata principale, permettendo all'utente di consultare l'interfaccia ed ispezionare la griglia durante il calcolo.
- Se il solver rileva inammissibilità o errori, restituisce `MODEL_INVALID`, `INFEASIBLE` o `UNKNOWN` con suggerimenti diagnostici raggruppati (`infeasibility_hints`).
- Tutte le interazioni con gli oggetti SWIG nativi C++ post-solve (es. `ResponseProto()`, `Value()`, `ObjectiveValue()`) sono protette da guardie di ammissibilità e blocchi `try-except` per prevenire crash di memoria Windows (`0xC0000005`).

---

## 6. Open Questions
- *Auto-fill Stand-by*: Valutazione di un secondo passaggio del solver per allocare facoltativamente cantieri in stand-by in presenza di capacità residua a fine mese.
