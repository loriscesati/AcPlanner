# AcPlanner — Functional Spec (AI-Compact)

## 1. Scopo e Obiettivi
Planner mensile desktop per assegnazione automatica tecnici (OR-Tools CP-SAT).
Priorità: 1. Chiusura cantieri (100%) > 2. Rispetto scadenze > 3. Minimizzazione frammentazione > 4. Saturazione (secondaria).

## 2. Modello Dati

### 2.1 Task (Cantieri)
| Campo | Tipo | Note |
|---|---|---|
| IDTask | string | Univoco. Lo split manuale genera suffissi _A/_B |
| Wj | float | Monte ore nominale. Moltiplicato per BufferTime pre-solving |
| DueDate | date | Scadenza soft. Penalità lineare pesata per taglia cantiere (man-days) |
| LocalPriorityBoost | float | Moltiplicatore urgenza (Default: 0.0) |
| IsFixed | bool | Se true, impone un vincolo hard di inizio a StartDateUserj (con MaxDeviationj) |
| StartDateUserj | date | Data inizio obiettivo (richiesta se IsFixed) |
| MaxDeviationj | int | Scostamento hard ammesso in giorni (0 = data esatta) |
| Nmaxlocalj | int | Target desiderato del numero di tecnici richiesti in parallelo (preferenza soft, non un hard constraint assoluto. Default: 2) |
| IsStandby | bool | Se true, il cantiere è in Pausa ⏸️ (Stand-by): visibile con opacità 40% (trasparenza maggiorata) nella tabella UI ed escluso dai calcoli OR-Tools. Per i cantieri splittati, la gestione è indipendente per ciascuna parte e la parte _B (figlio) nasce automaticamente in Stand-by (`IsStandby=true`). (Default: false) |

### 2.2 Risorse (Tecnici)
Fungibili, identificati da indice 0..Nmax-1. Nessuna specializzazione. Completamente intercambiabili. Il solver non usa l’identità del tecnico come valore di qualità.

### 2.3 Modificatori Capacità (DayCapacityModifiers)
| Campo | Tipo | Effetto Solver |
|---|---|---|
| tecnico_indisponibile | int | techs_available -= N |
| chiusura_aziendale | bool | techs_available = 0 (override totale) |
| meccanico | int | vans_available -= N |
| demo | int | techs -= N AND vans -= N |
| straordinario | Config | Sovrascrive capacity=0 (weekend o chiusura) |

OvertimeConfig: `{ num_tecnici: int, mezza_giornata: bool }`

Logica Giornaliera:
- `techs_available[d] = Nmax - tecnico_indisponibile - demo`
- Chiuso se: `chiusura_aziendale OR domenica OR (sabato AND no straordinario)`
- `vans_available[d] = Nvans - meccanico - demo`

### 2.4 Parametri Globali
- **Hmax**: 6.0h (lavoro standard/day)
- **Nmax**: 10 (tecnici totali)
- **Nvans**: 10 (furgoni totali. 1 task attivo = 1 furgone)
- **BufferTime**: 1.0 (margine sicurezza ore)
- **allowmultipletasksperday**: RIMOSSO — un tecnico lavora su un solo cantiere per giornata (vincolo hard)
- **TimeFence**: Data sbarramento (non modifica il passato)
- **max_time_in_seconds**: 120s (timeout calcolo, con arresto anticipato in caso di assenza di miglioramenti)
- **parallelizzazione**: Attiva con numero di workers configurato in modo dinamico tramite `max(2, multiprocessing.cpu_count())`
- **relative_gap_limit**: 0.002 (precisione arresto)

## 3. Flussi e UX

### 3.1 Lifecycle Job
Excel Import → **Task Management Dialog (Gestione Cantieri)** → Tuning Parametri → POST /optimize → **Pre-Check Validation** → **Diagnostic TRACE_STEP Logging** → Polling Status → Render Gantt.

#### Pre-Check Validation (Intercettazione errori a monte)
Prima dell'avvio del solver, il sistema esegue un controllo automatico ed evidenzia incongruenze:
- **Critico (Abort)**: Se `Wj * SCALE > 2e9` (Overflow), il job fallisce immediatamente.
- **Auto-Correct**: `Nmaxlocalj` <= 0 forzato a 1; se > `Nmax` forzato a `Nmax`.
- **Warning**: `Wj` > 500h vengono loggati ma non bloccano il calcolo.
- **Incompatibilità Hard (Evidenziata in rosso, interrompe con MODEL_INVALID)**:
  - Data Inizio > Scadenza.
  - Ore richieste superiori alla capacità massima possibile calcolata sui giorni disponibili prima della scadenza con il limite di operai impostato.
  - **Data Inizio Forzata Non Valida**: Se `IsFixed=true` e `StartDateUserj` cade fuori dall'orizzonte mensile, ricade nel periodo storico bloccato dalla time fence, oppure la finestra `[StartDateUserj +/- MaxDeviationj]` non contiene alcuna giornata lavorativa (workable) utile. In questi casi il sistema abortisce restituendo `MODEL_INVALID` e opportuni `infeasibility_hints`.
- **Gestione Scadenze Antecedenti (Past Due Clamping)**:
  - Se la `Due_Date` è passata (antecedente all'inizio del mese/orizzonte), viene clampata al giorno `0` del mese e al cantiere viene assegnato automaticamente il boost di priorità massimo (`Local_Priority_Boost = 10.0`). La scadenza resta comunque un vincolo soft gestito tramite penalità di ritardo lineare pesata.

### 3.2 Interazione Gantt
  Selezione (Vista puramente consultiva di lettura, nessun supporto a Drag & Drop):
    Click singolo     → GanttCellSelected(taskId, date, colIndex)
    Double click      → seleziona tutte le celle stesso taskId nello stesso giorno
    Alt+click         → seleziona tutti i giorni con quel taskId nel mese

### 3.3 Gestione Cantieri (Pre-Ottimizzazione)
Accessibile tramite il pulsante **"GESTIONE CANTIERI"** nella sidebar di sinistra o mostrato automaticamente subito dopo un'importazione Excel riuscita. Offre un'interfaccia a tabella per personalizzare i vincoli cantiere per cantiere:
* **Ricerca e Ordinamento**: Ricerca rapida per ID cantiere, Commessa o Lavorazione. Ordinamento cliccando sulle intestazioni di colonna (durata, scadenze, ecc.).
* **Modifica Vincoli**:
  * *Data Inizio (Forzata)*: DatePicker per impostare `StartDate_User_j` (imposta automaticamente `IsFixed = true`).
  * *Scadenza*: DatePicker per impostare `Due_Date`.
  * *Max Tecnici*: Dropdown per scegliere il target `Nmaxlocalj` (`[Default (2), 1, 2, 3, 4]`).
* **Vettore Squadra Tecnici (`Squadra Tecnici`)**:
  * Ogni cantiere espone nella colonna dedicata il **vettore di distribuzione giornaliera della squadra** generato automaticamente dal sistema. Il vettore viene calcolato in base alle ore totali, all'`Hmax`, al numero massimo di tecnici (`Nmaxlocalj`) e al limite di straordinario configurato.
  * L'utente può **sovrascrivere manualmente** il vettore cliccando sulla cella, aprendo un editor a lista. Il vettore manuale sostituisce interamente quello automatico per quel cantiere.
  * **Colorazione Dinamica**: La cella del vettore si colora in tempo reale confrontando il vettore attivo (custom o automatico) con il vettore **teorico puro** (senza ottimizzazioni di continuità né straordinario):
    * 🔵 **Blu**: Il vettore attivo ha più man-days del teorico puro → la squadra è stata resa costante (es. `[2, 2, 2]` vs `[2, 2, 1]`).
    * 🟡 **Giallo/Arancio**: Il vettore attivo ha meno man-days del teorico puro → le ore sono state compresse tramite straordinario (es. `[4, 4, 4, 4, 4]` vs `[4, 4, 4, 4, 4, 1]`).
  * **Regole di Costanza della Squadra (Calcolo Automatico)**:
    * Per cantieri con `Nmaxlocalj < 4`: la squadra rimane **costante e pari a `Nmaxlocalj`** per tutti i giorni (incluso l'ultimo). Es. cantiere con 2 tecnici: `[2, 2, 2]` anziché `[2, 2, 1]`.
    * Per cantieri con `Nmaxlocalj >= 4`: se il residuo finale non può essere assorbito come straordinario (entro il limite configurato), l'ultimo giorno viene aggiunto ma non scende mai sotto 3 tecnici (`clamping a 3`).
* **Split e Unione Manuale**:
  * *Dividi*: Sdoppia un cantiere in due parti (`_A` e `_B`) al 50% di default. La scadenza della parte `_B` scivola in automatico all'ultimo giorno del mese successivo.
  * *Slider di Regolazione Ore*: Sulla riga della parte `_A`, uno Slider proporzionale compatto consente di regolare la divisione delle ore in step di 0.5 ore. La parte `_B` riceve automaticamente le ore restanti.
  * *Unisci*: Ricombina le due parti ripristinando il cantiere originario.
* **Persistenza**: Le modifiche manuali e gli split effettuati vengono salvati negli scenari e ripristinati con l'autosave. Al ricaricamento di un nuovo file Excel, un algoritmo di merge intelligente preserva le modifiche fatte a parità di ID.
* **Indicatori di Modifica**: I cantieri personalizzati mostrano un colore del testo blu/grassetto anziché nero per evidenziare le deviazioni rispetto al file Excel originario.

## 4. Logica Solver

### 4.0 Architettura del Solver: Modello ad Intervalli Compatti (V2)

> [!IMPORTANT]
> **Modello ad Intervalli Compatti (SSOT):** Il motore di ottimizzazione attuale (V2) ragiona esclusivamente per intervalli temporali compatti (`OptionalIntervalVar`, `is_completed[t]`, `start_A`/`end_A`, `start_B`/`end_B` per il residuo). 
> Il vecchio modello legacy basato su assegnazione day-by-day (e le relative variabili `step_comp`, `step_on_day`, `day_of_step`, sequenze step `s, d` per ogni task) è stato interamente deprecato e rimosso. Qualsiasi riferimento a tali variabili è da considerarsi obsoleto e non rispecchia l'architettura corrente.
> Il solver alloca capacità e finestre temporali aggregate sui giorni lavorabili effettivi. La matrice di allineamento finale del Gantt, con il posizionamento dei tecnici nominali e delle colonne visive, è calcolata esclusivamente in fase di post-processing (greedy interval coloring). Le colonne dei tecnici sono puramente estetiche, rimappabili e non influenzano il punteggio o l'ottimizzazione del solver.

### 4.1 Continuità a blocchi e team target

#### Razionale di business
* Il solver deve premiare l'efficienza logistica e la stabilità organizzativa senza bloccare la risoluzione con vincoli hard insoddisfacibili.
* Il lavoro continuativo compattato in singoli blocchi riduce i costi di allestimento cantiere e i tempi di trasferimento delle attrezzature.
* Il target di tecnici deciso dall'utente (`Nmaxlocalj`) rappresenta la dimensione ottima della squadra per quella tipologia di lavorazione; deviazioni da questo numero riducono l'efficienza.
* L'ultimo giorno di cantiere deve essere flessibile per consentire il completamento dei lavori residui senza spreco di personale o penalità artificiali.
* Il solver deve ragionare su volumi orari e capacità aggregate giornaliere, rimanendo totalmente disaccoppiato dall'identità dei tecnici e dalla disposizione visiva delle colonne sul Gantt (gestita nel post-processing).

#### Logica di Calcolo
* **Premio Vicinanza Team Target**: Il numero di tecnici giornalieri allocati ad un cantiere attivo deve essere il più vicino possibile al target `Nmaxlocalj` deciso dall'utente. Nei giorni non terminali, l'algoritmo penalizza lo scostamento dal target. L'ultimo giorno di lavorazione del cantiere (giorno terminale) fa eccezione: il team può essere naturalmente ridotto per smaltire le sole ore residue del cantiere senza subire penalità. Il target `Nmaxlocalj` è una preferenza forte (premio soft) ma non un hard constraint.
* **Penalità Progressiva Multi-Blocco**: Invece di un No-Gap rigido o di blocchi forzati tramite PreemptionLock (rimosso), il cantiere può essere interrotto. Tuttavia, ogni interruzione crea un "blocco distinto" di lavoro. Un nuovo blocco nasce solo se tra due tratte lavorate sul cantiere esiste almeno una giornata lavorativa completa (in base al calendario) senza alcuna attività su quel task. Il solver applica una penalità progressiva basata sul numero di blocchi totali: 1 blocco (lavoro continuo) = 0 penalità; 2 blocchi = penalità base; 3 o più blocchi = penalità fortemente crescente. Un aumento del numero di blocchi distinti peggiora sempre la qualità della soluzione a parità di completamento.
* **Weekend Bridge**: I giorni non lavorabili (domenica, chiusure aziendali, sabato senza straordinario) non interrompono la continuità e non fanno nascere nuovi blocchi lavorativi extra.

#### Esempi di sequenze (per un cantiere con target `Nmaxlocalj` = 2)
* **Buono**: `2-2-2-1` -> Un solo blocco continuo di lavoro, squadra target di 2 tecnici per i giorni pieni e 1 tecnico nel giorno finale (terminale) per completare il residuo. Nessuna penalità multiblocco, massimo premio team target.
* **Accettabile**: `2-3-3-2` -> Un solo blocco continuo, ma con squadra fluttuante leggermente superiore o inferiore al target a causa delle disponibilità. 1 blocco, quindi 0 penalità multiblocco. Subisce solo lievi penalità/mancati premi sul team target.
* **Cattivo**: `2-1-2` -> Un solo blocco di giorni consecutivi, ma con un calo a 1 tecnico in un giorno non terminale. Subisce la penalità di underfill/scostamento per non aver mantenuto il team target in un giorno intermedio.
* **Pessimo**: `2-0-2-0-2` su giorni lavorabili -> Tre blocchi di lavoro distinti interrotti da giorni lavorabili vuoti. Subisce una pesantissima penalità progressiva multi-blocco.

#### Invarianti
* `num_blocks >= 1` per ogni cantiere iniziato.
* Se `working_today[d] == 1` e `working_yesterday[d-1] == 0` su un giorno lavorabile, allora viene rilevato l'inizio di un nuovo blocco di lavoro.
* I giorni non lavorabili vengono ignorati ai fini della determinazione dei confini di blocco.
* Il solver non usa l'identità del tecnico come valore di qualità (i tecnici sono fungibili).
* La UI resta un post-processing disaccoppiato.

### 4.2 Split dei Cantieri
* Il solver non esegue auto-split. Lo split dei cantieri è un'operazione esclusivamente manuale gestita dall'utente tramite la UI di Gestione Cantieri.
* Lo split manuale sdoppia il cantiere originario in due parti indipendenti con suffissi `_A` e `_B` (es. `Cantiere_A` e `Cantiere_B`).
* Il solver applica un vincolo hard di sequenza (la parte `_A` deve essere completata prima che la parte `_B` possa iniziare) e applica un fattore di deprioritizzazione alla parte `_B` per favorire il completamento della prima metà.

### 4.3 End-of-Month (EOM) e Rimozione Stuck Penalty
La penalità di Stuck (`STUCK_PENALTY`) è stata completamente rimossa dal motore di ottimizzazione. Questo elimina blocchi artificiali o stalli che costringevano il solver a lasciare i tecnici inattivi (saturazione bloccata al 95% per evitare la penalità di stuck sui cantieri non completabili entro il mese). Il solver ora massimizza liberamente l'utilizzo delle ore di tutto il personale, e la qualità dei cantieri incompleti passati al mese successivo è controllata solo dalla penalità di frammentazione.

### 4.4 Pesi Obiettivo (Defaults)
I pesi attivi impostati nel solver e configurati nel backend (`backend/models.py`) sono:

| Chiave | Default | Range UI | Note |
|---|---|---|---|
| `COMPLETION_BONUS` | 5.000.000 | — | Premio fisso per cantiere completato al 100% (non configurabile esternamente). |
| `COMPACTION_PENALTY` | -1.500 * end_cal | [-5.000, 0] | Penalità per ogni giorno di fine cantiere; spinge il compattamento e l'anticipazione. Configurabile. |
| `weight_multi_block_penalty` | -13.000.000 | [-16M, -10M] | Penalità progressiva LUT cubica per ogni blocco lavorativo extra dopo il primo. Configurabile. |
| `HOURLY_BASE` | 40.000 | [20.000, 50.000] | Premio fisso di saturazione per ora assegnata (configurabile). |
| `weight_week_homogeneity_penalty` | -2.000 | [-5.000, -500] | Penalità per disomogeneità settimanale della taglia dei cantieri attivi rispetto alla media globale (configurabile). |
| `weightperfectfitbonus` | 4.500 | [0, 5.000] | Premio se la durata pianificata coincide esattamente con la durata teorica minima stimata. Configurabile. |
| `max_time_in_seconds` | 120 | [30, 120] | Timeout calcolo in secondi. Configurabile. |
| `relative_gap_limit` | 0.002 | [0.0001, 0.01] | Precisione di arresto del solver (gap ottimale ammesso). Configurabile. |

*Nota: I pesi legacy e la STUCK_PENALTY sono stati completamente deprecati e rimossi dal calcolo, e vengono filtrati e ignorati automaticamente a runtime.*

### 4.5 Esclusione delle Simmetrie e Preemption Lock
- **Symmetry Elimination**: Poiché i tecnici sono completamente fungibili, si disabilita l'ordinamento lessicografico manuale (`GLOBAL_SYMMETRY_BREAKING = False` in `config.py`), permettendo al presolve nativo di Google OR-Tools di ottimizzare i tempi di calcolo.
- **Esclusione del PreemptionLock**: Rimosso il vecchio vincolo rigido di no-gap obbligatorio. La continuità è ora regolata in modo flessibile tramite le sole penalità soft multi-blocco.

### 4.6 Lead Time e Gestione del Team
*   **Workable Span Penalty**: Lo span is misurato esclusivamente sui giorni lavorabili effettivi (`self.ctx.workable_days`), depurandolo da weekend e chiusure aziendali. Incoraggia la consecutività temporale eliminando stalli intermedi logistici.
*   **Gestione Team Target**: L'efficacia della squadra è guidata dal premio di vicinanza al target `Nmaxlocalj`. Il solver evita il frazionamento eccessivo dei tecnici su troppi cantieri contemporaneamente, preferendo concentrare le risorse sul target specificato dall'utente per cantiere.

### 4.7 Rilevamento delle Simmetrie (Symmetry Breaking)
*   **Symmetry Elimination**: Poiché i tecnici sono completamente fungibili ("un tecnico vale l'altro"), si disabilita di default l'ordinamento lessicografico manuale (`GLOBAL_SYMMETRY_BREAKING = False` in `config.py`). Questo evita l'esplosione combinatoria indotta da vincoli di simmetria manuali complessi, lasciando che sia il potente motore di presolve nativo di Google OR-Tools CP-SAT a rilevare e risolvere le simmetrie in modo molto più veloce ed efficiente, soprattutto sotto vincoli di capacità veicoli stretti.

### 4.8 Turni Tecnici Semplificati ed Efficienti (is_partial)
*   **Saturazione del Turno**: Per eliminare la complessità computazionale, non vengono più modellate variabili booleane ausiliarie `is_partial`. Si applica una singola implicazione diretta: se un tecnico lavora oggi in un giorno che NON è la chiusura del cantiere, deve lavorare esattamente ore piene (`hours == day_h_limit`). Se è l'ultimo giorno di cantiere, le ore sono libere di essere parziali (da 1.0h fino a `day_h_limit`) per permettere il completamento.
*   **Dimensionamento del Team**: Il numero di tecnici allocati giornalmente a un cantiere non è vincolato in modo rigido (hard constraint) a rimanere perfettamente identico ogni giorno, ma tende fortemente al target `Nmaxlocalj` (preferenza forte mediata da un premio soft). L'eccezione fisiologica è l'ultimo giorno (giorno terminale) in cui el numero di tecnici può scendere liberamente sotto el target per smaltire le sole ore residue del cantiere senza generare penalità di underfill o scostamento dal target.

### 4.9 Eccezione Trasferta Hard
I cantieri contrassegnati con `Is_Trasferta = true` seguono una regola di business speciale e restrittiva rispetto al comportamento standard del solver:
* **Comportamento Standard (Generale):** La pianificazione dei cantieri ordinari tollera interruzioni (soft multi-blocco con penalità progressiva) e supporta la continuazione attraverso weekend/chiusure aziendali (weekend bridge).
* **Eccezione Trasferta Hard:** Per i cantieri trasferta è richiesto un unico blocco di lavoro continuo e compatto. Non è consentita alcuna interruzione e non può esserci nessun weekend o giornata non lavorabile in mezzo.

*Nota di allineamento:* I task ordinari mantengono invariato il comportamento flessibile con weekend bridge. L'eccezione si applica unicamente se `Is_Trasferta` è valorizzato a true.
* **Precheck Gatekeeper:** Prima dell'esecuzione del solver, il sistema valuta la fattibilità di ciascun cantiere trasferta. Se un cantiere trasferta richiede un numero di giorni consecutivi superiore alla durata delle finestre lavorabili disponibili nel mese, il precheck fallisce immediatamente e restituisce lo status `MODEL_INVALID` corredato dai relativi `infeasibility_hints` specifici (con prefisso `TRASFERTA_INFEASIBLE`), bloccando l'esecuzione del solver.

## 5. Regole di layout visivo (aggiornate)

### Ottimizzazione del Layout (Algoritmo Greedy in puro Python)
L'allineamento visivo e la stabilità verticale delle corsie sono calcolati tramite un algoritmo greedy deterministico in Python (senza OR-Tools, `layout_solver.py` eliminato):
1. **Fase 1: Continuità Visiva (Ancoraggio)**: Se un task attivo oggi era attivo nel giorno precedente (`mappa_corsie_ieri`), prova a collocarlo nello stesso indice di corsia (se libero e entro il limite giornaliero `limit = techs_available[d]`).
2. **Fase 2: Riempimento Buchi (Fallback)**: Per i tecnici addizionali richiesti o per nuovi cantieri, alloca i compiti partendo dal primo slot libero da sinistra (indice `0..limit-1` dove `slots_oggi[i] == None`).

### Continuità attraverso il weekend
- L'allineamento greedy riconosce i weekend e i giorni di chiusura come neutrali per la continuità, connettendo il venerdì al lunedì successivo sulla stessa corsia se il task prosegue.
- Le connessioni visive effettive a 4 direzioni (`hasTop`, `hasBottom`, `hasLeft`, `hasRight`) sono determinate sulle celle discrete 1x1 della griglia dal `GanttLayoutEngine` del frontend.

### Indicatori Visivi di Pausa e Ripresa (Fade)
Per supportare la diagnostica visiva degli split, il Gantt visualizza micro-indicatori sfumati sulle estremità delle celle dei task in caso di interruzioni reali:
* **Pausa dopo il blocco (Fade Bottom):** Mostrato come sfumatura sottile al fondo di una cella se il task è sospeso e riprenderà in un giorno lavorabile futuro.
* **Ripresa dopo gap (Fade Top):** Mostrato come sfumatura sottile in cima a una cella se il task riprende dopo un gap su un giorno lavorabile precedente.
* **Esclusione Weekend/Chiusure:** I weekend naturali e le chiusure aziendali non sono considerati interruzioni reali e non generano alcun marker di dissolvenza.
* **Esclusione Inizio/Fine Assoluti:** L'inizio iniziale del cantiere e il completamento finale definitivo non mostrano sfumature.
* **Comportamento UI:** Si tratta di una decorazione grafica per agevolare l'analisi dei piani e non altera la logica del solver o il posizionamento dei compiti.


### Disaccoppiamento Solver-UI
Il motore di ottimizzazione principale (OR-Tools) assegna le ore aggregate e i giorni di lavoro dei cantieri. Le corsie/colonne visive sul Gantt (da 1 a `N_max`) non corrispondono a tecnici fisici specifici e sono calcolate ed allineate nel post-processing del backend via l'algoritmo greedy in `utils.py` per garantire massima stabilità grafica. Il frontend (`GanttLayoutEngine`) interpreta questa matrice ed esegue il rendering a celle discrete 1x1.

### Visualizzazione del WIP e Cantieri Non Pianificati (Bottom Panel)
- **Barra Inferiore Collassabile**: Inserita in fondo alla schermata principale di Gantt, si visualizza in modo condizionale **solo** se ci sono cantieri con ore pianificate pari a `0.0`.
- **Layout ed Estetica**: Ristrutturato con un'animazione `AnimatedSize` fluida. Le card cantiere mostrano un indicatore colore verticale a sinistra basato sulla priorità (Blu/Giallo/Rosso), tipografia Outfit, ed effetto hover dinamico.
- **Interattività**: Facendo clic su una card, l'app seleziona il task nel `SolverState` e apre istantaneamente il cassetto laterale destro dei dettagli, consentendo una diagnostica ed eventuale forzatura manuale per il successivo calcolo.

## 6. KPI Header e Metriche Layout
- **Saturazione**: giornate_lavorate_effettive / giornate_tecnici_totali. 
  (Nota: un tecnico assegnato a un cantiere occupa l'intera giornata, indipendentemente dalle ore effettive, coerentemente con il vincolo One-Task-Per-Day).
- **Furgoni liberi**: (vans_available_oggi / Nvans) * 100.
- **Avanzamento**: progress_real (calcolato come `planned / total`, media pesata per ciascun task/sotto-task).
- **Cantieri Completati**: `is_completed_real` (completati / totale). Ciascuna parte di uno split manuale (es. sotto-task `_A` e `_B`) viene trattata come cantiere autonomo e indipendente nel calcolo dei KPI e del WIP, senza raggruppamento per ID base. Viene considerata completata e rimossa dalla sezione "Da fare" in modo del tutto indipendente.
- **Giornate Lavorative Necessarie (Sidebar)**: Calcolato usando la formula `ceil(hours * bufferTime / (maxTechs * hMax))`, arrotondato per eccesso all'unità intera, per uniformarsi alle cifre decimali visualizzate all'utente in "Gestione Cantieri".

## 7. Known Issues e Stato (Aggiornato 2026-06-03)
- [RISOLTO] Connessioni visive false tra task diversi nella stessa colonna.
- [RISOLTO] Stallo di fine mese (EOM logic bug) e tecnici inattivi.
- [IMPLEMENTATO] Pannello WIP e dei cantieri non pianificati collassabile a fine Gantt.
- [IMPLEMENTATO] Persistenza automatica (Auto-Save/Auto-Restore) del workspace e gestione manuale dei salvataggi (scenari).

## 8. Bonifica Modello V2 (Verità di Sistema)
Di seguito sono elencate le verità architetturali e i vincoli definitivi del sistema introdotti nella V2 del solver:
1. **Fungibilità dei Tecnici**: I tecnici sono trattati come risorse generiche fungibili ed intercambiabili. Il solver ragiona unicamente in termini di capacità giornaliere aggregate e non memorizza né ottimizza l'identità del singolo operaio.
2. **Nessun Auto-Split**: Il motore di calcolo non esegue in alcun modo lo sdoppiamento automatico dei cantieri. Lo split dei task deve essere effettuato manualmente dall'utente nella UI di Gestione Cantieri per generare suffissi `_A` e `_B`.
3. **Target Tecnici Soft**: Il parametro `Nmaxlocalj` (target di operai in parallelo) è una preferenza flessibile (soft target). Eventuali scostamenti intermedi causati da carenza di capacità complessiva sono penalizzati ma consentiti dal solver per evitare la non-risolubilità.
4. **Flessibilità del Giorno Terminale**: Nel giorno finale di lavorazione, il numero di tecnici assegnati può scendere liberamente sotto il target `Nmaxlocalj` per completare le sole ore residue del cantiere senza generare penalità di underfill o scostamento dal target.
5. **Definizione Rigida di Blocco Lavorativo**: Un cantiere è diviso in più blocchi se e solo se esiste almeno un giorno lavorabile completo di calendario inattivo tra due periodi di lavoro sullo stesso task.
6. **Weekend Bridge**: I giorni non lavorabili (domenica, chiusura aziendale, sabato senza straordinario) sono considerati trasparenti. Non interrompono la continuità logica della lavorazione e non generano nuovi blocchi di lavoro.
7. **Disaccoppiamento UI/Backend**: La determinazione delle corsie/colonne sul Gantt e l'allineamento dei blocchi orizzontali sono operazioni grafiche di post-processing delegate esclusivamente alla UI (`GanttLayoutEngine`). Il solver si occupa esclusivamente dell'allocazione quantitativa delle ore per giorno.
8. **Esclusione del PreemptionLock**: Il concetto di blocco manuale della preemption (`PreemptionLock`) è stato rimosso per garantire flessibilità e stabilità computazionale. La continuità è regolata unicamente dalle penalità soft di multi-blocco.

### Sanity Check di Allineamento
Per verificare la coerenza tra specifica, backend e frontend, il sistema si basa sui seguenti assunti:
* *“Il solver non usa l’identità del tecnico come metrica di qualità”*
* *“Il solver non esegue auto-split”*
* *“Il target tecnici è soft”*
* *“Più blocchi distinti peggiorano la soluzione a parità di completamento”*
* *“La UI resta disaccoppiata”*

### Nomi di Debug e Log Attesi
* `CONFIG_CLEANUP_V2_OK` (Stampato a console e registrato all'avvio dal backend per marcare l'allineamento dei modelli e dei parametri)
* `LEGACY_FIELD_IGNORED` (Loggato ogni qualvolta un payload in ingresso contiene campi storici deprecati come `PreemptionLock` o `splitthreshold`)
* `[OBJECTIVE WEIGHTS]` (Visualizzato nel debug del solver all'avvio del calcolo per validare i coefficienti effettivi usati dal modello CP-SAT)
* `OBJECTIVE_WEIGHT_GUARDRAIL_OK` (Loggato per indicare il superamento dei controlli automatici di dominanza dei pesi)
* `SOLVER_TUNING_UI_V2_OK` (Loggato dal frontend all'apertura o salvataggio delle impostazioni per verificare che non vengano esposti o inviati parametri obsoleti)

## 9. Tuning operativo V2
Questa sezione contiene le linee guida per calibrare e bilanciare i pesi del solver CP-SAT al fine di ottenere comportamenti stabili, realistici ed ottimali per le esigenze operative di cantiere.

### 9.1 Obiettivi in Ordine di Priorità
Il solver lavora massimizzando una funzione obiettivo multi-criterio. Per un tuning corretto, i pesi devono rispettare la seguente gerarchia implicita di importanza (dal più critico al meno critico):
1. **Completamento dei Cantieri**: Completare al 100% i cantieri iniziati rispetto ad avviarne molti nuovi lasciandoli a metà (regolato dal peso fisso Completion Bonus).
2. **Minimizzazione dei Blocchi Distinti**: Ridurre le interruzioni concentrando il lavoro in un unico blocco continuo (regolato da `weight_multi_block_penalty`).
3. **Omogeneità del Carico**: Distribuire uniformemente i turni di lavoro. Nel primo mese la valutazione è settimanale (M1, regolato da `weight_week_homogeneity_penalty`). Nel secondo mese la valutazione è mensile aggregata (M2, con peso scalato a un quarto), confrontando il carico del secondo mese con la taglia media dei task residui.
4. **Perfect Fit Bonus (Ottimizzazione della Durata)**: Assegnare un premio positivo (regolato da `weightperfectfitbonus`) quando un cantiere completato al 100% viene pianificato dal solver con una durata lavorativa effettiva (in giorni workable, escludendo weekend e chiusure aziendali trasparenti) esattamente coincidente con la durata minima teorica stimata a monte in preprocessing (ossia `days_pieni + (1 se has_residuo)`). Questa regola si applica indipendentemente a tutti i cantieri del piano (inclusi i sotto-task splittati `_A` e `_B` che vengono valutati separatamente). Peso configurabile nella UI "Modifica Pesi" (Min: 100, Max: 10000, Default: 1000).

### 9.2 Regole di Tuning
Quando si osserva un comportamento indesiderato nel piano generato dal solver, agire sui pesi globali seguendo queste regole pratiche:

* **Se il solver genera troppi blocchi distinti (lavoro frammentato/interrotto)**:
  * *Azione 1 (principale)*: Aumentare la penalità `weight_multi_block_penalty` (rendendola più negativa, es. da -13M a -16M) per forzare l'unione dei blocchi. ⚠️ Valori troppo aggressivi possono causare cantieri incompleti perché il solver preferisce non avviare un cantiere piuttosto che frammentarlo.
  * *Azione 2 (complementare)*: Alzare `weightperfectfitbonus` verso il massimo (5.000) per aggiungere un'attrazione positiva verso la durata minima continua.
  * *Azione 3 (supporto)*: Rendere `compaction_penalty` più negativo (es. -2.000 o -3.000) per spingere il solver a chiudere ogni cantiere prima, riducendo la finestra temporale in cui può essere interrotto.
  * *Azione 4 (tempo)*: Portare `max_time_in_seconds` al massimo (120s) per dare al solver più tempo per esplorare soluzioni compatte.
* **Se il solver distribuisce in modo sbilanciato i cantieri tra le diverse settimane (settimane vuote alternate a settimane sovraccariche)**:
  * *Azione*: Aumentare il peso di `weight_week_homogeneity_penalty` (rendendolo più negativo, es. da -2.000 a -4.000) per incentivare l'omogeneità del carico di lavoro settimanale.

### 9.3 Esempi di Comportamento (Desiderato vs Indesiderato)

1. **Completamento vs Frammentazione**:
   * *Desiderato*: Un cantiere da 12 ore viene programmato in 2 giorni consecutivi con 1 tecnico (`1-1`).
   * *Indesiderato*: Il cantiere viene spezzato in 1 giorno di lavoro, 3 giorni di stop e poi un altro giorno di lavoro (`1-0-0-0-1`) solo per riempire buchi di capacità.
2. **Flessibilità Terminal Day**:
   * *Desiderato (Target = 3)*: Lavorazione programmata come `3-3-1` (squadra completa all'inizio, 1 tecnico l'ultimo giorno per rifiniture).
   * *Indesiderato*: Il solver allunga la lavorazione a `3-3-3` sprecando 2 tecnici l'ultimo giorno solo per non subire una finta penalità di underfill.
3. **Gestione del Multi-Blocco**:
   * *Desiderato*: L'algoritmo accetta di sforare la scadenza di 1 giorno pur di mantenere il cantiere unito in un solo blocco continuo.
   * *Indesiderato*: Il solver inizia il cantiere, lo ferma dopo 4 ore per fare un'emergenza altrove, e lo riprende la settimana dopo, generando 2 blocchi distinti.
4. **Priorità Scadenza vs Target**:
   * *Desiderato*: Un task con priorità 10 e scadenza domani viene programmato con 1 solo tecnico (anche se il target è 3) pur di finire in tempo.
   * *Indesiderato*: Il task viene rimandato alla settimana successiva perché oggi non ci sono 3 tecnici liberi per fare la squadra ideale.

### 9.4 KPI da Osservare nel Tuning
Durante la taratura manuale dei pesi, fare riferimento ai seguenti KPI diagnostici per misurare quantitativamente gli effetti dei cambiamenti:
* **Cantieri con Multi-Blocco (tasksWithMultiBlock)**: Minore è questo numero, maggiore è la continuità temporale del piano.
* **Media blocchi per task iniziato (avgBlocksPerStartedTask)**: Indica il tasso medio di interruzione. Il valore ottimale è il più vicino possibile a `1.0`.
* **Percentuale task allineati al target (alignmentToTargetTeamNonTerminal)**: Misura quanti cantieri lavorano con la squadra corretta nei giorni ordinari.
* **Saturazione del mese**: Per verificare che un tuning troppo restrittivo sulla continuità non stia riducendo la produttività globale.

---

### 9.5 Errori Tipici di Tuning (Antipattern)
> [!WARNING]
> **Warning Assoluto**: I parametri legacy (`weight_continuity_bonus`, `weight_parallelism_bonus`, `weight_tech_stability_bonus`, `threshold_medium_task_limit`, `split_threshold` o `PreemptionLock`) sono stati completamente eliminati dal registro, dallo schema e dal modello del backend. Modificarli non ha alcun effetto ed è inutile.

Ecco gli errori più comuni commessi durante la calibrazione:
* **Penalità multi-blocco troppo vicina al bonus completamento**: Rende conveniente per il solver non finire o non iniziare affatto un cantiere pur di evitare la penalità di frammentazione.
* **Reward team-target superiore al penalty delay**: Il solver preferisce ritardare sistematicamente i cantieri pur di farli lavorare solo con il numero perfetto di tecnici.
* **Aumento incontrollato di tutti i pesi contemporaneamente**: Scala linearmente tutti i coefficienti distruggendo le proporzioni e le priorità relative tra i diversi obiettivi di business, o rischiando overflow numerici su CP-SAT.
* **Assegnazione di priorità massime (es. priorità 10) a troppi cantieri**: Appiattisce le differenze rendendo inefficace il boost di urgenza locale del solver.
* **Tuning aggressivo delle penalità su weekend o giorni non lavorabili**: I giorni non lavorabili sono gestiti tramite vincoli hard e weekend bridge; tentare di forzare la continuità agendo su di essi è inutile e computazionalmente dannoso.
* **Ignorare la Time Fence**: Modificare pesi per cercare di influenzare l'allocazione in giorni precedenti alla time fence, che è invece bloccata per definizione.

## 10. Protocollo di tuning V2 su scenari reali

Questo protocollo definisce la procedura operativa e ripetibile per effettuare il tuning dei pesi del solver CP-SAT su scenari reali, evitando decisioni soggettive e garantendo la regressione-free del sistema.

### 10.1 I 5 Scenari Standard di Validazione
Ogni variante di tuning deve essere validata su questa suite di 5 scenari rappresentativi:
1. **Mese Normale**: Carico di lavoro bilanciato rispetto alla capacità, date di scadenza distribuite regolarmente.
2. **Urgenze Concentrate**: Molti cantieri critici con scadenze ravvicinate nella prima metà del mese.
3. **Capacità Stretta**: Personale o furgoni ridotti rispetto al fabbisogno complessivo di ore.
4. **Assenze/Chiusure**: Presenza di ponti, ferie di gruppo o modificatori di capacità massivi.
5. **Backlog Frammentato**: Presenza di molti piccoli cantieri residui (lavorazioni corte) mescolati a pochi cantieri molto lunghi.

### 10.2 Procedura Standard di Tuning
Il tuning deve seguire rigorosamente questi passi sequenziali:
1. **Duplica lo Scenario Base**: Utilizza l'azione "VARIANTE TUNING" per creare una copia pulita dello scenario corrente in modo da non alterare il baseline.
2. **Isola le Modifiche (max 1-2 pesi)**: Modifica al massimo uno o due pesi per volta nel pannello "Modifica Pesi Solver", registrando la deviazione.
3. **Lancia il Solver**: Esegui l'ottimizzazione sulla variante creata.
4. **Osserva i KPI di Qualità**: Controlla i valori visualizzati nella sezione "Qualità soluzione" (completamento, multi-blocco, media blocchi, allineamento target, chiusure ridotte).
5. **Registra l'Esito**: Compila la tabella di log del tuning per confrontare i risultati.

### 10.3 Tabella di Log Consigliata
Per tenere traccia delle prove, utilizzare una tabella strutturata come la seguente:

| Variante | Pesi Modificati | Task Completati | Task Multi-Blocco | Blocchi Medi | Note Qualitative |
|---|---|---|---|---|---|
| *Baseline* | Nessuno (Default) | 12 / 15 | 3 | 1.3 | Configurazione standard di partenza. |
| *Tuning_A* | `weight_multi_block_penalty` = -25.000 | 12 / 15 | 1 | 1.1 | Ridotto il multi-blocco senza perdere completamento. |
| *Tuning_B* | `weight_team_target_bonus` = 6.000 | 11 / 15 | 2 | 1.25 | Migliora l'aderenza al target, ma perde 1 cantiere. |

### 10.4 Criterio di Stop del Tuning
Il tuning è considerato **completato e di successo** quando viene identificata una variante che migliora l'obiettivo specifico senza degradare visibilmente le prestazioni di nessuno dei restanti 5 scenari standard rispetto al baseline.

### 10.5 Errori da Evitare (Antipattern)
> [!IMPORTANT]
> **Linee Guida Critiche**:
> - **Cambiare troppi pesi insieme**: Rende impossibile isolare la causa-effetto delle variazioni.
> - **Giudicare solo dall'aspetto del Gantt**: Valutare sempre i KPI quantitativi (es. numero di blocchi o completati) anziché una semplice impressione visiva del layout.
> - **Ignorare i task non completati**: Risolvere la frammentazione a costo di lasciare più cantieri a metà è un peggioramento di business.
> - **Ottimizzare per casi patologici**: Non stravolgere la proporzione globale dei pesi per far quadrare un singolo scenario anomalo o insolubile, compromettendo l'efficacia sui casi normali.

## 11. Protocollo Deep Review Anti-Duplicazione

Questo protocollo stabilisce le linee guida operative e le policy di revisione per eliminare o prevenire l'accumulo di codice morto, ridondanze o sovrapposizioni di responsabilità derivanti da modifiche incrementali successive.

### 11.1 Le 4 Fasi del Protocollo di Revisione
Qualsiasi attività di pulizia o bonifica del codice deve seguire questo processo strutturato in 4 fasi distinte:
1. **Censimento**: Identificare tutti i metodi, le variabili o i widget che offrono funzionalità simili o concorrenti nell'intera codebase (ricerca globale tramite grep).
2. **Classificazione**: Suddividere il codice censito in base a utilità ed obsolescenza, marcando chiaramente i blocchi deprecati rispetto al flusso attivo.
3. **Consolidamento**: Reindirizzare tutti i call-site e le dipendenze attive verso l'owner canonico identificato.
4. **Rimozione**: Eliminare in sicurezza il codice non più referenziato, effettuando una pulizia completa dei file.

### 11.2 Le Regole Fondamentali di Sicurezza ed Integrità
* **Nessuna Eliminazione al Buio (Regola Chiave)**: È severamente vietato eliminare una funzione o blocco di codice senza aver prima identificato con certezza l'**owner canonico** sostitutivo ed aver verificato che ogni singolo call-site (punto di chiamata) sia stato reindirizzato correttamente.
* **Owner Unico di Responsabilità**: Ad ogni specifica responsabilità o logica di business deve corrispondere un singolo modulo o classe di riferimento (es. *KpiEngine* è l'unico deputato ai calcoli analitici dei KPI; lo stato li espone solo reattivamente).
* **Verifica di Non-Regressione**: Ogni operazione di rimozione deve essere protetta da test di non-regressione (`flutter test` superati con successo) o da log di debug espliciti che ne traccino il corretto reindirizzamento.

### 11.3 Aree ad Alto Rischio di Duplicazione
Durante le fasi di sviluppo o refactoring incrementale, prestare la massima attenzione a queste aree critiche:
* **Calcolo dei KPI**: Rischio di calcoli sparsi o duplicati tra frontend (`LayoutState`, `SolverState`) e il motore centrale `KpiEngine`.
* **Persistenza e Gestione Scenari**: Possibili discrepanze o sovrapposizioni nelle logiche di serializzazione/deserializzazione (es. `ScenarioState` vs `SettingsService` o autosave).
* **Generazione dei Payload Optimize**: Rischio di logiche separate per la formattazione dei dati inviati al backend `/optimize` (es. `SolverState` vs `ApiService`).
* **Post-Processing del Layout Gantt**: Rischio di logiche ridondanti di allineamento e ordinamento dei blocchi grafici tra `GanttLayoutEngine` e i widget di cella.
* **Helper UI e Stili Riciclati**: Rischio di duplicazione di pulsanti, badge, formati data o card informative in vari punti dello schermo senza riutilizzare i widget shared.
