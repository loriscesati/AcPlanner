# AcPlanner — UI Schema (AI-Compact)

## 1. State Management
- **AppConfigState**: SSOT per pesi/soglie. Persistenza `SharedPreferences`.
- **DataState**: `TaskModel` (Excel), `capacity_modifiers`, manual edits.
- **SolverState**: Lifecycle job (POST/Polling). Progress interpolato 0-100.
- **LayoutState**: Trasforma `results` → `ScheduleRenderBlock`. Calcola KPI e dati `ProjectsPanel`.
- **GestureSelectionState**: Gestisce highlight (selectedTaskId, selectedDates[], selectionScope: single/day/block) e isSolverLocked bool.

## 2. Rendering Gantt
- **TableView**: Virtualizzato, rowHeight 48px.
- **Orizzonte**: 100% giorni del mese visibili.
- **Weekend**: Sfondo/Header grigio, larghezza ridotta. Badge 🟡 Nt se straordinario.
- **Lane Matching**: Allineamento orizzontale (corsie) gestito dal backend via Greedy Matching. Colonne fisse = `Nmax`.
- **Completion**: Bordo rosso 3px se `isLastDay AND isCompletedReal`.

## 3. GanttLayoutEngine

### Metodo compute()
Input: `List<GanttDayData> days`, `int nMax`  
Output: `GanttLayoutResult`

Fasi nell'ordine:
1. **Costruzione cells**: per ogni giorno (una cella per slot).
2. **Calcolo isFirstDay/isLastDay PER COLONNA**:
   - `isFirstDay = true` se nel giorno lavorabile precedente la colonna `col` NON conteneva lo stesso `taskId`.
   - `isLastDay = true` se nel giorno lavorabile successivo la colonna `col` NON contiene lo stesso `taskId`.
   - I weekend/festivi NON sono giorni lavorabili per questo calcolo.
   - Garantisce connessioni visive corrette attraverso il weekend SOLO tra celle con stesso `taskId` nella stessa colonna.
3. **Span merging**: celle adiacenti con stesso `taskId` → `spanCols` incrementato, celle assorbite rimosse. Solo tipo "task". Invariante: somma `spanCols` == `nMax`.

### Nota Drag & Drop
Il **Drag Preview** (ghost widget) usa `OverlayPortal` fuori dal TableView virtualizzato. NON modifica `GanttLayoutResult`.
Assert: `formattedresults` hash invariato durante il drag.
Il ricalcolo (repair) avviene solo dopo la conferma esplicita dell'utente.

### Contratto GanttLayoutResult (INVARIANTE ASSOLUTO)
- Non modificare `GanttCellLayout`, `GanttDayLayout`, `GanttLayoutResult`.
- La somma degli `spanCols` di ogni giorno deve coprire tutti gli `nMax` slot.
- `isFirstDay/isLastDay` calcolati PRIMA del merge, non dopo.

### Connessione visiva (regola fondamentale)
Il renderer connette visivamente due celle adiacenti verticalmente SE E SOLO SE:
- `cella_giorno_A.colIndex == cella_giorno_B.colIndex`
- `&& cella_giorno_A.taskId == cella_giorno_B.taskId`
- `&& cella_giorno_A.isLastDay == false`
- `&& cella_giorno_B.isFirstDay == false`

## 4. Sidebar e Pannelli
### LeftSidebar
1. **Data**: Selettore YYMM e Time Fence.
2. **Risorse**: Bottone primario (apre Calendario) con badge notifiche.
3. **Parametri**: Hmax, Nmax, Nvans, Buffer, Travel, Multi-task.
4. **Pesi**: Bottone secondario (apre Tuning Dialog).

### Details Panel
Toggle `PreemptionLock`, Priority, Max Team, Fixed Start, Max Deviation.

### Projects Panel (KPI Cantieri)
Header: `✅ X  🔶 Y  ⚠️ Z`.
Sezioni: "Da fare" (isStarted=false), "In corso", "Completati" (isCompletedReal=true).
Riga: ID base, progress bar, % (o "In corso (continua mese prossimo)" se EOM), DueDate colorata.

## 4. Componenti Interattivi
### Calendario Risorse
- **Tag**: 🔴 Tecnico, 🟢 Chiusura, ⚪ Meccanico, 🔵 DEMO, 🟡 Straordinario.
- **Mouse**: SX (+1 / set true), DX (-1 / set false).
- **Straordinario**: Dialog per `num_tecnici` e `mezza_giornata` (solo weekend/chiusura).
- **Puntini**: 6px, max 7 visibili, poi `×N`.

### SolverTuningDialog
- **Zona 1**: Timeout (5-120s) e Gap (1-20%).
- **Zona 2**: Tier collassabili (1 e 2 aperti, 3 chiuso).
- **Logica**: Dot blu (modificato), Warning giallo (estremo), Import/Export JSON.

## 5. Feedback Visivo
- **Hover**: `GanttTaskTooltip` (OverlayPortal, delay 300ms).
- **Context Menu**: Right-click per ricalcolo manuale (Anticipa/Posticipa/Fissa).
- **Loading**: `OptimizationOverlay` con messaggi ciclici e progress remapped.
- **KPI Card**: Saturazione, Furgoni (Verde >=50%, Arancio 20-49%, Rosso <20%), Avanzamento, Cantieri (cliccabile).
- **Feedback Drag-Drop**: 
    - **Rifiuto**: SnackBar 3s con motivo esplicito (TimeFence, Non lavorativo, Zero capacità). Selezione rimane attiva.
    - **Dialog Fissa/Mobile**: Modale, non dismissabile fuori, Escape=Annulla.
    - **Avviso split**: "Stai spostando solo il segmento [A/B]. L'altro segmento non viene modificato."
    - **Repair overlay**: Stesso `OptimizationOverlay` normale con repairAfterDrop=true.

## 6. TODO
- **Drag & Drop**: IMPLEMENTATO — selezione/drag/dialog/repair — vedere §3, §5.
- **Infeasible**: Manca dialog errore esplicito.
- **Persistenza**: Gantt non salvato su disco.
- **Vista**: Solo mensile.
