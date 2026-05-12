# Pattern Prompt Validati — AcPlanner

Questi pattern sono stati validati con Gemini Flash 3 in vibe-coding mode.
Usarli come template per i prompt futuri.

---

## Pattern A: Modifica algoritmica Python

Quando usare: modifica di logica in `utils.py` (mai `solver.py` senza richiesta esplicita).

Struttura:
1. Indica file e nome funzione esatta.
2. Descrivi il PROBLEMA ATTUALE in 2 righe (comportamento sbagliato osservato).
3. Fornisci pseudocodice dell'algoritmo nuovo (non codice Python completo).
4. Lista VINCOLI ASSOLUTI (cosa NON cambia: firma funzione, strutture dati output).
5. Chiedi log DEBUG per verifica (formato: BEFORE/AFTER/BLOCKS/OVERLAPS).

**Anti-pattern**: non dare il codice completo a Gemini, solo pseudocodice.
Gemini tende a copiare/incollare codice senza capirlo se gliene dai troppo.

---

## Pattern B: Modifica UI Dart

Quando usare: logica in `gantt_layout_engine.dart` o widget Flutter.

Struttura:
1. Indica classe e metodo esatto.
2. Descrivi il comportamento attuale SBAGLIATO con un esempio concreto
   (es: "venerdì col 3 taskA → lunedì col 3 taskB → renderer li connette, sbagliato").
3. Descrivi il comportamento TARGET con lo stesso esempio.
4. Specifica cosa NON modificare (contratti `GanttLayoutResult`/`GanttDayLayout`/`GanttCellLayout`).
5. Chiedi assert in debug mode sull'invariante.

**Anti-pattern**: non dare il file .dart completo in input. 
Incolla solo il metodo da modificare.

---

## Pattern C: Destroy + Rebuild funzione

Quando usare: quando una funzione è da riscrivere completamente.

Prompt 1: "In [file], cancella il corpo di [funzione], lascia solo la firma e return []"
Prompt 2: "Riscrivi [funzione] con questo pseudocodice: [pseudocodice]"
Prompt 3: "Aggiungi log/debug/assert a [funzione]"

**Regola**: MAI in un prompt unico. Gemini Flash 3 perde il filo su richieste >200 righe.

---

## Pattern D: Debug da screen

Quando usare: hai uno screenshot con errori visivi annotati.

Struttura:
1. Descrivi ogni errore con: giorno, colonna, taskId, comportamento osservato.
2. Indica il comportamento atteso per ciascuno.
3. Chiedi il log BEFORE/AFTER per quei giorni specifici.
4. NON chiedere fix prima di avere i log.

**Regola**: prima log, poi fix. Mai chiedere fix direttamente da uno screen.

---

## Dimensioni ottimali dei prompt

| Tipo modifica | Righe pseudocodice | Righe output atteso |
|---|---|---|
| Bug fix puntuale | 5-15 | < 30 righe modificate |
| Nuova fase algoritmo | 20-40 | < 80 righe modificate |
| Riscrittura funzione | 30-60 (in 3 prompt) | < 150 righe totali |
| Nuovo modulo | Suddividi in ≥ 4 prompt | — |
 
+---
+
+## Pattern E: Feature multi-prompt con lock solver
+
+Quando usare: feature che toccano UI + dati + solver in sequenza (es. drag-drop).
+
+Struttura:
+1. Prompt UI-only (nessun dato modificato, solo feedback visivo).
+2. Prompt validazione + feedback (nessun solver, solo rejection logic).
+3. Prompt modello dati (nessun solver, solo update TaskModel).
+4. Prompt payload + trigger job (solver invariato, solo POST mapping).
+5. Prompt solver (solo se autorizzato esplicitamente).
+
+**Regola chiave**: `isSolverLocked=true` per tutta la durata dell'interazione utente. Reset solo a conferma o annulla.
+
+**Anti-pattern**: non unire UI + dati + solver in un unico prompt. Gemini Flash 3 perde i vincoli trasversali se il prompt supera i 200 token di istruzioni logiche.
+
+Dimensioni ottimali: feature complessa multi-file → 4-5 prompt separati.
+
