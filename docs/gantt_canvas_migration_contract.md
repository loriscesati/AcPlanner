# Contratto per la Migrazione Gantt da TableView a Canvas

## 1. Stato Attuale
Attualmente l'interfaccia del Gantt si basa su una combinazione ibrida:
- **`TableView`** (`two_dimensional_scrollables`): gestisce la griglia bidirezionale (righe temporali e colonne tecnici), le intestazioni delle date (date sidebar) e dei tecnici (tech header), oltre allo scroll sincronizzato orizzontale e verticale.
- **`CustomPaint` overlay**: renderizza i blocchi visuali dei task pianificati, tracciandoli sopra la griglia calcolata da TableView.

Obiettivo della migrazione: sostituire TableView e l'overlay con un'architettura Canvas unificata ad alte prestazioni, mantenendo la totale compatibilità logica e funzionale.

---

## 2. Invarianti Non Modificabili
Durante e dopo la migrazione a Canvas, devono essere tassativamente rispettati i seguenti vincoli architetturali e di dominio:

1. **`formattedresults`**: la struttura `formattedresults` mantiene sempre `slots.length == Nmax`; `null` significa slot vuoto.
2. **Fungibilità dei tecnici**: i tecnici sono fungibili; la colonna è esclusivamente una rappresentazione visiva rimappabile e non un'assegnazione anagrafica fissa nel solver.
3. **Integrità temporale**: nessun task può cambiare giorno nel post-processing o nel rendering.
4. **Assegnazione solver**: il backend/OR-Tools assegna ore e capacità, non persone specifiche.
5. **Contratto layout**: `GanttLayoutResult` e `GanttDayLayout` non devono cambiare contratto né firme pubbliche.
6. **Ruolo parser**: `GanttLayoutEngine` resta un parser puro: non calcola adiacenze, bordi, KPI o regole solver.
7. **Backend intatto**: non modificare `solver.py` né alcun file del backend per requisiti di visualizzazione front-end.

---

## 3. Matrice Feature Parity

| Feature | Descrizione e Comportamento Richiesto | Stato Parità Canvas |
| :--- | :--- | :--- |
| **Rendering** | Disegno ad alte prestazioni di griglia, celle lavorative, blocchi task, weekend e festività | Obbligatorio |
| **Date Sidebar** | Colonna laterale sticky con le date, giorni della settimana, evidenziazione festivi/domeniche | Obbligatorio |
| **Tech Header** | Barra superiore sticky con indicazione delle colonne/tecnici disponibili | Obbligatorio |
| **Celle Speciali** | Evidenziazione visiva di ferie, indisponibilità, malattie, chiusure aziendali, ore straordinario | Obbligatorio |
| **Errori / Warning** | Evidenziazione visiva e badge di task in conflitto, superamento vincoli o incongruenze | Obbligatorio |
| **Selezione** | Selezione a click singolo di un blocco task o di una cella con evidenziazione del bordo | Obbligatorio |
| **Doppio Click** | Apertura rapida del drawer o del dettaglio del task / cantiere selezionato | Obbligatorio |
| **Alt+Click** | Ispezione avanzata / debug del blocco o salto rapido alle informazioni di logica | Obbligatorio |
| **Context Menu** | Menu contestuale al tasto destro con opzioni (Swap, Ispeziona, Dettagli, ecc.) | Obbligatorio |
| **Swap Mode** | Flusso visivo interattivo per la selezione e lo scambio di assegnazione tra task/giorni | Obbligatorio |
| **ESC** | Annullamento immediato della modalità Swap o deselezione del task corrente | Obbligatorio |
| **WIP** | Overlay o indicatore di lavoro in corso / elaborazione del solver senza congelare la UI | Obbligatorio |
| **Zoom** | Controllo scala orizzontale e verticale delle dimensioni delle celle e dei font | Obbligatorio |

---

## 4. Confini Espliciti di Implementazione

- **Widget Flutter vs Canvas**:
  - Il Canvas è responsabile esclusivamente del rendering ad alto rendimento della griglia, delle celle, delle etichette e dei blocchi task.
  - WIP overlay, drawer laterali, dialog modali, context menu e zoom controls restano widget Flutter standard posizionati sopra il Canvas o gestiti tramite controller Flutter.
- **Drag & Drop**:
  - Drag & drop è FUORI SCOPE finché non esiste una decisione funzionale esplicita che superi il requisito di Gantt consultivo.

---

## 5. Criteri di Uscita e Accettazione

1. **Attivazione Feature Flag**: il motore Canvas deve essere attivabile/disattivabile tramite flag di configurazione applicativa (es. `useCanvasGantt = true`).
2. **Rollback Immediato**: l'implementazione basata su `TableView` deve rimanere disponibile nel codebase come piano di fallback/rollback immediato durante il periodo di validazione.
3. **Suite di Test Verde**: tutti i test unitari e di regressione del frontend devono passare con successo (`flutter test`).
4. **Confronto Visivo Manuale**: superamento del collaudo visivo manuale per ciascuna voce inclusa nella Matrice Feature Parity (rendering, scroll, hover, selezione, header sticky, swap mode, zoom).

---

## 6. Checklist di Rollback

In caso di anomalie bloccanti o regressioni grafiche non risolvibili tempestivamente:
1. Committare o archiviare lo stato di lavoro corrente.
2. Eseguire il rollback rapido della codebase tramite git:
   ```bash
   git switch main
   git checkout tags/gantt-tableview-baseline
   ```
   *(oppure `git switch <branch-stabile>` tornando al tag di baseline `gantt-tableview-baseline`)*
3. In alternativa a runtime (se già fuso nel branch principale), disattivare il flag impostando `useCanvasGantt = false` per ripristinare istantaneamente `TableView`.
4. Rieseguire `flutter analyze` e `flutter test` per confermare la stabilità dell'ambiente di produzione.

---

## 7. Decisioni Aperte

Al termine della migrazione tecnica della visualizzazione a Canvas, rimangono da definire a livello di prodotto e architettura le seguenti decisioni:
- **Il Gantt resterà consultivo oppure supporterà drag/drop?**
- **Il resize/taglio task è consentito oppure no?**
- **Chi è owner della persistenza dopo una futura modifica manuale?** (Il solver ricalcola con pin/fixed? Il frontend salva un delta di override? Oppure il backend acquisisce lo schedule manuale come vincolo rigido?).
