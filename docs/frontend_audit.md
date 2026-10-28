# AcPlanner — Audit & Invarianti Architetturali Frontend

## 1. Scopo
Memoria tecnica ad alta densità per l'architettura frontend Flutter Desktop. Fissa i guardrail di state management, rendering e delimitazione delle responsabilità per prevenire derive della business logic.

---

## 2. Architettura State & Mediator (`lib/state/`)
- **`DataState`**: Store reattivo dei cantieri (`tasks`) e modificatori giornalieri capacità (`modifiers`). Supporta mutazioni atomiche di swap cantiere (`executeInteractiveSwap`).
- **`AppConfigState`**: Verità della configurazione orizzonte temporale, turni e pesi SSOT.
- **`SolverState`**: Orchestratore asincrono di ottimizzazione (`POST /optimize`), polling progressi (`GET /status/{job_id}`), gestione risultati e interrupt atomico (`POST /optimize/stop/{job_id}`).
- **`LayoutState`**: Container dei ViewModels per la matrice visiva Gantt (`ganttLayout`) elaborata dal backend.
- **`ScenarioState`**: Gestore persistenza JSON, load/save file system e autosave silente (`autosave_draft.json`).
- **`DraftingState`**: Gestore del transient state per la modalità di mutazione (Draft Mode), isolato dal solver backend finché non viene eseguito il commit:
  - Gestisce selezioni granulari (`DraftSelection`) e mutazioni N-a-M swap tra cantiere sorgente e target.
  - Supporta selezione a intervallo (Shift-click) e multiselect a singolo giorno.
  - Al commit (`confirmSwap`), delega la mutazione atomica a `DataState` e rilancia l'ottimizzazione o la re-computation preservando la coerenza SSOT.
- **Mediator (`AppEventManager`)**: Disaccoppia dipendenze incrociate tra `State` usando eventi discreti (es. `AppConfigUpdatedEvent`) rimpiazzando costosi `ProxyProvider`.

---

## 3. Layer dei Servizi (`lib/services/`)
- **`ApiService`**: HTTP Client per RPC locali Python. Gatekeeper per la validazione di schema (`validateIncomingPayload`), binding della route di `stop` e ricalcolo sincrono (`POST /recompute`).
- **`JobPollingService`**: Gestore del polling asincrono su `/status/{job_id}` con interrupt atomico.
- **`TaskValidationService`**: Validatore client-side ex-ante per coerenza date e vincoli prima del dispatch al solver.
- **`BackendManager`**: Controllo ciclo di vita processo nativo `ac_backend.exe`.
- **`KpiEngine`**: Parser puro e passivo (`KpiResult.fromMap`). Divieto architetturale di contenere logica matematica di calcolo.
- **`ExcelParserService`**: Modulo d'ingestione strutturale per Excel/CSV/ODS verso dominio `TaskModel`.
- **`ScenarioService` & `SettingsService`**: I/O su filesystem per scenari completi JSON (con debounce autosave) e preferenze locali UI.

---

## 4. Layer Design System & Token UI (`lib/core/app_style.dart`, `lib/theme.dart`)
SSOT per la coerenza visiva e la manutenibilità del frontend Flutter Desktop:
- **`AppColors`**: Palette semantica centralizzata:
  - Brand Core: `primary` (#EE0036), `secondary` (#0288D1), `tertiary` (#388E3C), `surface` (#FEFEFE), `onSurface` (#1A1C1E).
  - Stati Semantici: `success` (#2E7D32), `warning` (#E65100 / Amber #FFA000), `error` (#BA1A1A / #D32F2F), `info` (#0288D1 / #1976D2).
  - Gantt/Timeline: `ganttWeekendBg` (#E2E8F0), `ganttAlternateRowEven` (#F8F8F8), `ganttAlternateRowOdd` (#F2F2F2), `ganttWarningSem` (#E65100), `ganttCompanyClose` (#CBD5E1), `ganttLockedOverlay` (#0F172A).
  - Overlay: `barrierColor` (40% black), `shadowSubtle`, `shadowMedium`, `shadowStrong`.
- **`AppSpacings`**: Griglia modulare e insets standard:
  - Scalari: `xxxs: 2`, `xxs: 4`, `xs: 8`, `sm: 10`, `s: 12`, `md: 14`, `m: 16`, `l: 20`, `xl: 24`, `xxl: 32`, `xxxl: 40`, `huge: 48`.
  - Insets Uniformi & Simmetrici: `paddingXS` ... `paddingXXL`, `badge` (8h, 4v), `tag` (10h, 4v), `buttonCompact` (12h, 6v), `pill` (14h, 8v), `input` (12h, 8v), `button` (16h, 10v), `cardBody` (16), `dialogContent` (24h, 16v), `dialogBody` (32h, 24v).
- **`AppRadii`**: Raggi e shape border canonici:
  - Scalari: `xxs: 2`, `xs: 4`, `s: 6`, `m: 8`, `md: 10`, `l: 12`, `lg: 14`, `xl: 16`, `xxl: 20`, `dialog: 24`, `pill: 999`.
  - Preset `BorderRadius` e `RoundedRectangleBorder`: `radiusS` ... `radiusDialog`, `shapeM` ... `shapeDialog`.
- **`AppTypography`**: Scala tipografica proporzionata:
  - Font Brand: `'Neuropol'` (displayLarge 64px, headline 36-28px, title 24-20px).
  - Font Body: `'Outfit'` (bodyLarge 16px, bodyMedium 14px, bodySmall 13px, labelSmall 12px, caption 11px, overline 10px w900).
  - Cifre numeriche tabulari con `FontFeature.tabularFigures()`.
- **`AppShadows`**: Ombreggiature controllate (`subtle`, `card`, `dialog`).
- **`ThemeData` Centralizzato (`AppTheme.lightTheme`)**: Wiring globale M3 per `CardTheme`, `DialogTheme`, `ElevatedButtonTheme`, `OutlinedButtonTheme`, `TextButtonTheme`, `InputDecorationTheme`, `TooltipTheme`, `DividerTheme`, `ChipTheme` e `GanttThemeColors`.

---

## 5. Componenti Astratti Condivisi (`lib/widgets/shared/`)
Architettura a componenti pronti per massimizzare la velocità di estensione della UI e azzerare il debito tecnico:
- **`AppModalWindow`**: Finestra modale canonica con animazione elastica centralizzata (`Curves.easeOutCubic`), gestione DPI/overflow dinamica e posizionamento standardizzato di Header, Footer e bottoni cerchiati top-right. Ogni nuova modale richiede esclusivamente l'iniezione del `child`.
- **`AppStandardButton`**: Pulsante unificato con varianti semantiche (`primary`, `secondary`, `outlined`, `text`, `danger`, `warning`, `success`), supporto nativo ad icone, stato `isLoading` e densità compatta.
- **`AppSectionCard`**: Contenitore a schede per sezioni di dialogo e pannelli con varianti `standard`, `flat`, `error`, `warning`, `info`, `success`.

---

## 6. Pipeline Operativa
1. **Importazione**: `ExcelParserService` → riversa in `DataState`.
2. **Configurazione Vincoli**: L'utente setta constraint ex-ante (es. max risorse per-task) tramite la UI modale `TaskManagementDialog` (estendendo `AppModalWindow`).
3. **Dispatch & Lifecycle**: `SolverState.optimize()` costruisce il payload → asincrono polling (possibilità di interrupt atomico interattivo).
4. **Aggiornamento Stato**: Ricevuto status `done` → propagazione in `SolverState.kpiResult` e ricaricamento overlay Gantt su `LayoutState._refreshLayout`.
5. **Modalità Draft & Mutazioni Manuali**: Attivazione di `DraftingState.isDraftMode` per consentire swap di allocazione point-and-click N-a-M:
   - Le mutazioni rimangono transitorie e isolate in `DraftingState` fino alla conferma.
   - Al `confirmSwap()`, le modifiche vengono committate in `DataState` e riconvalidate tramite riesecuzione solver o ricalcolo sincrono.

---

## 7. Guardrails Anti-Regressione
- **Esilio Logica Matematica**: Tutta la logica di calcolo dei KPI aziendali e della topologia spaziale Gantt risiede nel Python. Il Frontend (e `GanttLayoutEngine`) parsa ed esegue esclusivamente binding visuale.
- **Integrità del Piano & Draft Mode**: La griglia Gantt standard è consultiva e non consente Drag & Drop ad-hoc arbitrario. Eventuali alterazioni manuali sono vincolate alla modalità controllata **Draft Mode** con validazione delle finestre temporali, bilanciamento del numero di giorni scambiati e commit esplicito tramite `DraftingState`.
- **Rendering Canvas ad Alte Prestazioni**: La matrice visiva Gantt adotta il rendering unificato su Canvas ([`GanttCanvasChart`](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/widgets/gantt/gantt_canvas_chart.dart) e `gantt_tasks_painter.dart`) protetto da `RepaintBoundary`. Vietato l'uso di widget albero annidati per le singole celle e il `context.watch` sulle leaf della griglia scrollabile per prevenire frame drop e rebuild a cascata.
- **Divieto Assoluto di Styling Inline**: È severamente proibito inserire colori hardcoded (`Color(...)`, `Colors.x`), dimensioni di padding ad-hoc (`EdgeInsets.all(...)` con numeri magici), raggi di curvatura non tokenizzati o definizioni `TextStyle` isolate nei file widget. Ogni componente deve usare esclusivamente `AppColors`, `AppSpacings`, `AppRadii`, `AppTypography` o estendere `AppModalWindow`, `AppStandardButton`, `AppSectionCard`.
- **ID Sanitization**: Rimozione suffissi logici del solver (es. il pregresso `_B`) confinata a `task.id.normalizedTaskId` a uso strettamente UI.

---

## 8. UI Hotspots Critici
- **`lib/screens/planner_orchestrator.dart` / `planner_screen.dart`**: Coordinatore di alto livello UI, deve ascoltare esclusivamente macro-stati limitando rebuild dell'albero.
- **`lib/widgets/gantt/gantt_canvas_chart.dart` & `gantt_chart.dart`**: Layer grafico sensibile (Viewport Virtualizzato + CustomPainter). Necessita di rigorosa separazione logica per frame drop prevention sia in visualizzazione che durante le selezioni interattive di Draft Mode.
- **`lib/widgets/panels/solution_quality_button.dart` & `details_panel.dart`**: Superficie di ispezione diagnostica infeasibility (`solverDiagnostics`) e metriche di qualità piano post-solving.
- **`lib/widgets/dialogs/task_management_dialog.dart`**: Modale complessa di editing vincoli, punto di riferimento per l'utilizzo di `AppModalWindow`, `AppStandardButton` e `AppSectionCard`.


