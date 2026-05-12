# AcPlanner — Functional Spec (AI-Compact)

## 1. Scopo e Obiettivi
Planner mensile desktop per assegnazione automatica tecnici (OR-Tools CP-SAT).
Priorità: 1. Chiusura cantieri (100%) > 2. Rispetto scadenze > 3. Minimizzazione frammentazione > 4. Saturazione (secondaria).

## 2. Modello Dati

### 2.1 Task (Cantieri)
| Campo | Tipo | Note |
|---|---|---|
| IDTask | string | Univoco. Auto-split genera suffissi _A/_B |
| Wj | float | Monte ore nominale. Moltiplicato per BufferTime pre-solving |
| DueDate | date | Scadenza soft. Penalità oraria post-scadenza |
| LocalPriorityBoost | float | Moltiplicatore urgenza (Default: 0.0) |
| IsFixed | bool | Vincola inizio a StartDateUserj |
| StartDateUserj | date | Data inizio obiettivo (usata se IsFixed) |
| MaxDeviationj | int | Tolleranza giorni da StartDateUserj |
| Nmaxlocalj | int | Limite tecnici in parallelo (Max fisico: 3) |
| TravelTime | float | Ore viaggio/day. Sottrae capacità. Default 0.5h |
| PreemptionLock | bool | Hard constraint No-Gap (consecutività forzata) |
| preferredStartDate | date | Default null. Solo da drag-drop. Non importato da Excel. Separato da StartDateUserj e IsFixed. Ignorato se IsFixed=true o se > DueDate. |

### 2.2 Risorse (Tecnici)
Fungibili, identificati da indice 0..Nmax-1. Nessuna specializzazione. Completamente intercambiabili.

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
- **TravelBetweenTasks**: 0.5h (spostamento tra due task lo stesso giorno)
- **allowmultipletasksperday**: true (permette switch cantiere nello stesso giorno)
- **TimeFence**: Data sbarramento (non modifica il passato)
- **split_threshold**: 120.0h (soglia per auto-frazionamento)
- **max_time_in_seconds**: 30 (timeout calcolo)
- **relative_gap_limit**: 0.05 (precisione arresto)

## 3. Flussi e UX

### 3.1 Lifecycle Job
Excel Import → Tuning Parametri → POST /optimize → **Pre-Check Validation** → **Diagnostic TRACE_STEP Logging** → Polling Status → Render Gantt.

#### Pre-Check Validation (Intercettazione errori a monte)
Prima dell'avvio del solver, il sistema esegue un controllo automatico:
- **Critico (Abort)**: Se `Wj * SCALE > 2e9` (Overflow), il job fallisce immediatamente.
- **Auto-Correct**: `Nmaxlocalj` <= 0 forzato a 1; se > `Nmax` forzato a `Nmax`.
- **Warning**: `Wj` > 500h o `TravelTime` incoerente vengono loggati ma non bloccano il calcolo.

### 3.2 Interazione Gantt
  Selezione:
    Click singolo     → GanttCellSelected(taskId, date, colIndex)
    Double click      → seleziona tutte le celle stesso taskId nello stesso giorno
    Alt+click         → seleziona blocco cross-day:
                        PreemptionLock=true → giorni contigui fino al primo gap lavorativo
                        PreemptionLock=false → tutti i giorni con quel taskId nel mese

  Drag:
    Ghost semitrasparente segue il cursore
    Giorno target evidenziato se > TimeFence
    isSolverLocked=true per tutta la durata del drag

  Validazione drop (in ordine):
    1. targetDate <= TimeFence → rifiuto "Il giorno è nel passato (TimeFence bloccato)"
    2. targetDate == fromDate  → rifiuto silenzioso
    3. Giorno chiuso/weekend senza straordinario → rifiuto "Giorno non lavorativo"
    4. techsAvailable==0       → rifiuto "Nessun tecnico disponibile in questa data"
    5. ok                      → apre dialog Fissa/Mobile

  Dialog Fissa/Mobile:
    Fissa   → IsFixed=true, StartDateUserj=targetDate (hard)
    Mobile  → preferredStartDate=targetDate (soft)
    Annulla → nessuna modifica, isSolverLocked=false
    Task splittata: modifica solo il segmento selezionato

  Post-conferma:
    Aggiorna TaskModel → lancia job repair automatico con repairAfterDrop=true
    Lifecycle job invariato.

## 4. Logica Solver

### 4.1 No-Gap (Consecutività)
- **Automatica**: se Wj < 48h.
- **Forzata**: se PreemptionLock == true.
- **Weekend Bridge**: sab/dom (senza straordinario) non interrompono la consecutività.

### 4.2 Split Automatico
Se Wj > split_threshold:
- Task_A: split_threshold/2, DueDate originale. Eredita IsFixed.
- Task_B: residuo, DueDate = YYMM+1 (mese successivo).
- KPI: Task_A chiusa = progetto chiuso.

### 4.3 End-of-Month (EOM)
Stuck penalty azzerata (`stuck[t]=0`) nell'ultimo giorno lavorabile del mese per evitare stalli artificiali.
**IMPORTANTE**: Questo genera una discrepanza tra completamento 'solver' (fittizio) e 'reale' (ore effettive). La UI deve mostrare solo il completamento reale.

### 4.4 Pesi Obiettivo (Defaults)
| Chiave | Valore |
|---|---|
| weightcompletionbonus | 2.000.000 |
| weightstuckpenalty | -3.000.000 |
| weightdelaypenalty | 2.000 |
| weightpriorityboostfactor | 50 |
| weightcontinuitybonus | 1.500 |
| weightfragmentationpenalty | -1.500 |
| weightparallelismbonus | 150 |
| weight_soft_pin | -3.000 |

### 4.5 Soft Pin (preferredStartDate)
Tier 2 funzione obiettivo, WEIGHT_SOFT_PIN=1000.
Pseudocodice:
  se preferred_start_date != None
    AND preferred_day < horizon
    AND NOT isFixed
    AND preferred_start_date <= DueDate:
      per d < preferred_day:
        penalità += 1000 * h[t, tech, d]
Ignorato se: IsFixed=true | > DueDate | fuori orizzonte.
Non introduce infeasibility.

## 5. Regole di layout visivo (aggiornate)

### Priorità di posizionamento
1. Task con più giorni consecutivi di storia ha priorità sul posizionamento.
2. A parità: width maggiore ha priorità.
3. A parità: taskId lessicografico.

### Obiettivo visivo
- Massimizzare la sovrapposizione di colonne tra giorno corrente e giorno precedente.
- Un task attivo 5 giorni deve restare nella stessa colonna per tutti i 5 giorni.
- Task nuovo o rimappato: posizionato nello spazio libero migliore.

### Continuità attraverso il weekend
- La connessione visiva venerdì→lunedì è corretta SE E SOLO SE lo stesso taskId occupa la stessa colonna in entrambi i giorni.
- Il calcolo ignora i giorni non lavorabili nella ricerca del giorno precedente/successivo.

### Frammentazione
- Un task di width N è sempre posizionato in N colonne contigue SE possibile.
- La frammentazione (colonne non contigue) è un fallback di emergenza.
- Log WARNING emesso in caso di frammentazione forzata.

## 6. KPI Header
- **Saturazione**: ore_pianificate / capacita_teorica.
- **Furgoni liberi**: (vans_available_oggi / Nvans) * 100.
- **Avanzamento**: progress_real (media/max su ID base).
- **Cantieri**: is_completed_real (completati / totale).

## 7. Known Issues e Stato (2026-05-08)
- [RISOLTO] Connessioni visive false tra task diversi nella stessa colonna.
  Causa: `isFirstDay`/`isLastDay` calcolati per taskId globale, non per colonna.
  Fix: calcolo ora per (colonna, taskId) in `gantt_layout_engine.dart`.

## 8. TODO e Limitazioni
- **Drag & Drop**: IMPLEMENTATO — vedere §3.2.
- **Prompt 4B Soft Pin**: IMPLEMENTATO — vedere §4.5.
- **INFEASIBLE dialog**: Assente (non mostra motivi di fallimento).
- **Persistenza**: Risultati non salvati su disco (solo export Excel).
- **Split Task_B DueDate**: Attualmente fissa a YYMM+1.
