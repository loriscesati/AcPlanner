# Pull Request Checklist - AcPlanner

Questa checklist deve essere completata e allegata a ogni nuova Pull Request (PR) per garantire che l'architettura non venga compromessa e per prevenire la reintroduzione di logiche duplicate o disallineamenti di stato.

---

## 📋 Checklist di Controllo Architetturale

### 1. Prevenzione della Duplicazione (DRY)
- [ ] Il nuovo codice introduce calcoli matematici su KPI, saturazione o disponibilità?
  * *Se SI, queste logiche sono state delegate interamente a [KpiEngine](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/services/kpi_engine.dart)?*
- [ ] Vengono formattate date, ID task o stringhe complesse in modo locale?
  * *Se SI, è stata riutilizzata un'estensione o helper di [date_utils.dart](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/core/date_utils.dart)?*
- [ ] Ci sono nuovi calcoli di vettori di capacità o forza lavoro?
  * *Se SI, è stato riutilizzato il metodo centralizzato `calculateRequiredWorkforceVector` in `TaskModel`?*

### 2. Gestione dello Stato & Eventi
- [ ] I nuovi componenti della UI leggono lo stato tramite reattività pulita (`context.select`, `context.watch`) ed evitano rebuild di massa di elementi non correlati?
- [ ] In caso di aggiornamenti incrociati degli State, si è evitato l'uso di ProxyProvider a favore delle reazioni esplicite gestite da [AppEventManager](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/core/app_event_manager.dart) tramite [AppEventBus](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/lib/core/event_bus.dart)?
- [ ] L'aggiornamento di uno Stato innesca la corretta emissione dell'evento (`DataStateUpdatedEvent`, `AppConfigUpdatedEvent`, etc.) all'interno del metodo `notifyListeners()` dell'owner?

### 3. Prestazioni di Rendering (Gantt Grid)
- [ ] Se si modifica il Gantt o il rendering della griglia: si è evitato l'inserimento di `context.watch` interni a funzioni o widget di cella (`TableViewCell`)?
- [ ] Lo scorrimento orizzontale o verticale della griglia invalida il `CustomPaint` o costringe il widget tree a essere ricostruito?
  * *Verificare che `RepaintBoundary` sia posizionato correttamente e il CustomPaint sia registrato come `child` immutabile rispetto alle animazioni di scroll.*
- [ ] Il layout engine lavora su un input immutabile (`GanttInputModel`) e viene rieseguito solo quando cambiano realmente i dati strutturali?

---

## 🛑 Regola di Approvazione
Le PR che violano la mappa degli **Owner Canonici di Responsabilità** ([owner_canonici.md](file:///c:/Users/loris/Documents/Programmazione/Babbo/AcPlanner/docs/owner_canonici.md)) o che reintroducono logiche di calcolo duplicate non verranno approvate fino al completo allineamento.
