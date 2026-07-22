import os
import json
import datetime
import glob

def find_app_data_scenarios():
    appdata = os.environ.get("APPDATA")
    if not appdata:
        print("APPDATA non trovata.")
        return

    # Cerca la directory dell'applicazione AcPlanner in Roaming
    search_path = os.path.join(appdata, "**", "scenarios", "*.json")
    print(f"Ricerca file scenario in: {search_path} ...")
    files = glob.glob(search_path, recursive=True)
    
    if not files:
        # Prova anche in Local
        localappdata = os.environ.get("LOCALAPPDATA")
        if localappdata:
            search_path_local = os.path.join(localappdata, "**", "scenarios", "*.json")
            files = glob.glob(search_path_local, recursive=True)

    if not files:
        print("Nessun file scenario .json trovato nelle directory AppData.")
        return

    for file_path in files:
        print(f"\nAnalisi File Scenario: {os.path.basename(file_path)}")
        try:
            with open(file_path, 'r', encoding='utf-8') as f:
                data = json.load(f)
            
            # Estrazione ore totali richieste
            tasks = data.get("tasks", [])
            total_wj = sum(float(t.get("W_j", 0.0) or 0.0) for t in tasks)
            
            # Estrazione settings
            settings = data.get("settings", {})
            h_max = float(settings.get("h_max", 8.0) or 8.0)
            n_max = int(settings.get("n_max", 4) or 4)
            
            # Calcolo capacità teorica mensile
            # Cerchiamo l'orizzonte temporale
            start_date_str = data.get("startDate")
            if not start_date_str:
                print(" startDate non trovata nello scenario.")
                continue
            
            # Il formato di startDate può essere '2605' (YYMM)
            try:
                year = 2000 + int(start_date_str[:2])
                month = int(start_date_str[2:])
                start_date = datetime.date(year, month, 1)
            except Exception:
                start_date = datetime.date.today()
            
            # Orizzonte fisso di 60 giorni o fine mese
            import calendar
            days_in_month = calendar.monthrange(start_date.year, start_date.month)[1]
            horizon_days = days_in_month * 2 # Or 60
            
            # Carichiamo modificatori di capacità
            modifiers_list = data.get("capacityModifiers", [])
            modifiers = {}
            for mod in modifiers_list:
                try:
                    date_val = datetime.datetime.strptime(mod["date"].split('T')[0], "%Y-%m-%d").date()
                    modifiers[date_val] = mod
                except Exception:
                    pass

            total_capacity = 0.0
            scale = 1000.0
            h_max_scaled = int(h_max * scale)
            
            for d in range(horizon_days):
                curr_date = start_date + datetime.timedelta(days=d)
                
                # Calcolo n_lim, h_lim_scaled speculare a SolverContext
                mod = modifiers.get(curr_date)
                
                cap = 0.0
                if mod:
                    # Se c'è straordinario pianificato
                    straordinario = mod.get("straordinario")
                    chiusura = mod.get("chiusuraAziendale", False)
                    tecnico_indisp = int(mod.get("tecnicoIndisponibile", 0) or 0)
                    demo = int(mod.get("demo", 0) or 0)
                    
                    if straordinario:
                        num_tec = int(straordinario.get("numTecnici", 0) or 0)
                        ore_tec = float(straordinario.get("oreMaxTecnico", h_max) or h_max)
                        cap = num_tec * ore_tec
                    elif chiusura:
                        cap = 0.0
                    else:
                        effective_n = max(0, n_max - tecnico_indisp - demo)
                        cap = effective_n * h_max
                else:
                    # Default: chiusura weekend
                    if curr_date.weekday() in (5, 6): # Sabato, Domenica
                        cap = 0.0
                    else:
                        cap = n_max * h_max
                
                total_capacity += cap

            print(f"  - Cantieri totali:          {len(tasks)}")
            print(f"  - Ore totali richieste:     {total_wj:.1f} ore")
            print(f"  - Capacità teorica totale:  {total_capacity:.1f} ore")
            print(f"  - Deficit Teorico:          {total_wj - total_capacity:.1f} ore")
            print(f"  - Rapporto (Carico/Cap):    {total_wj / total_capacity * 100.0:.2f}%" if total_capacity > 0 else "N/A")
            
        except Exception as e:
            print(f"Errore durante l'analisi del file {file_path}: {e}")

if __name__ == "__main__":
    find_app_data_scenarios()
