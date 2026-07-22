import datetime
from ortools.sat.python import cp_model
from core.logger import get_logger
from core.solver.context import SolverContext

logger = get_logger('MODEL')

from core.solver.preprocessor import extract_split_info

class ModelBuilder:
    """
    Versione Minimalista: variabili e vincoli core per pianificazione cantieri.
    Soft constraints (per objective_builder):
      1. Premio completamento lavoro (is_completed)
      2. Penalità di frammentazione (block_penalty_vars, LUT cubica)
      3. Penalità disomogeneità settimanale (week_score_vars nel ctx)
    """
    def __init__(self, ctx: SolverContext):
        self.ctx = ctx

    def build(self):
        # Install monkeypatch for selected_window logging
        original_solve = cp_model.CpSolver.Solve
        def patched_solve(solver_self, cp_model_instance, response_callback=None):
            status = original_solve(solver_self, cp_model_instance, response_callback)
            if status in (cp_model.OPTIMAL, cp_model.FEASIBLE):
                for t_idx, task in enumerate(self.ctx.request.tasks):
                    if getattr(task, 'Is_Trasferta', False):
                        is_comp = solver_self.Value(self.ctx.is_completed[t_idx])
                        if is_comp:
                            start_val = solver_self.Value(self.ctx.start_cal_vars[t_idx])
                            end_val = solver_self.Value(self.ctx.end_cal_vars[t_idx])
                            window_start_dt = self.ctx.start_date + datetime.timedelta(days=start_val)
                            window_end_dt = self.ctx.start_date + datetime.timedelta(days=end_val - 1)
                            window_str = f"{window_start_dt.strftime('%Y-%m-%d')}..{window_end_dt.strftime('%Y-%m-%d')}"
                            logger.info(f"[AWAY-HARD] task={task.ID_Task} selected_window={window_str}")
                        else:
                            logger.info(f"[AWAY-HARD] task={task.ID_Task} selected_window=not_scheduled")
            return status
        cp_model.CpSolver.Solve = patched_solve

        self._create_variables_and_constraints()
        self._create_block_metrics()
        self._create_week_homogeneity_vars()

        # Sanity Check: Verifica helper split unico (nessuna implementazione divergente)
        import core.solver.preprocessor as prep_module
        assert extract_split_info is prep_module.extract_split_info, "Sanity Check Fallito: due implementazioni di split helper divergenti!"

        # Sanity Check: Verifica che il vincolo sia sull'asse workable (non calendar)
        import inspect
        src = inspect.getsource(self._create_variables_and_constraints)
        idx = src.find("Vincolo sequenziale per manual splits")
        if idx != -1:
            split_block = src[idx:]
            assert "start_cal_vars" not in split_block, "Sanity Check Fallito: vincolo split ancorato a start_cal_vars (layer calendar)!"
            assert "end_cal_vars" not in split_block, "Sanity Check Fallito: vincolo split ancorato a end_cal_vars (layer calendar)!"

        # Euristica: riempimento cronologico
        all_start_vars = list(self.ctx.workable_start_vars.values())
        if all_start_vars:
            self.ctx.model.AddDecisionStrategy(
                all_start_vars,
                cp_model.CHOOSE_LOWEST_MIN,
                cp_model.SELECT_MIN_VALUE
            )

        logger.info("[MODEL] Modello Minimal costruito.")

    def _create_variables_and_constraints(self):
        h_max = self.ctx.request.settings.H_max
        horizon_days = self.ctx.horizon_days
        model = self.ctx.model

        self.ctx.start_cal_vars = {}
        self.ctx.end_cal_vars = {}
        self.ctx.workable_start_vars = {}
        self.ctx.workable_end_vars = {}
        self.ctx.task_daily_bools = {}

        sorted_workable = sorted(self.ctx.workable_days_set)

        self.ctx.start_A_vars = {}
        self.ctx.end_A_vars = {}
        self.ctx.interval_A_vars = {}
        self.ctx.start_B_vars = {}
        self.ctx.end_B_vars = {}
        self.ctx.interval_B_vars = {}
        self.ctx.task_demands = {}

        for t_idx, task in enumerate(self.ctx.request.tasks):
            profile = self.ctx.task_profiles_v2[task.ID_Task]
            
            # --- Variabile di completamento ---
            is_completed = model.NewBoolVar(f'completed_{t_idx}')
            self.ctx.is_completed[t_idx] = is_completed

            days_pieni = profile.days_pieni
            has_residuo = profile.has_residuo
            tecnici_residuo = profile.tecnici_residuo if has_residuo else 0

            # Risolviamo il vettore dei tecnici per SSOT
            if task.custom_vector is not None:
                valid_vector = [x for x in task.custom_vector if x > 0]
                vector = valid_vector if valid_vector else [1]
            else:
                cap_std = task.get_cap_tecnici(h_max)
                if cap_std <= 0:
                    cap_std = 1
                vector = [cap_std] * days_pieni
                if has_residuo:
                    vector.append(tecnici_residuo)
            
            D = len(vector)
            self.ctx.task_durations[t_idx] = D
            if D == 0:
                # Cantiere già completato / vuoto
                model.Add(is_completed == 1)
                start_cal = model.NewIntVar(0, horizon_days, f'start_cal_{t_idx}')
                end_cal = model.NewIntVar(0, horizon_days, f'end_cal_{t_idx}')
                model.Add(start_cal == 0)
                model.Add(end_cal == 0)
                self.ctx.start_cal_vars[t_idx] = start_cal
                self.ctx.end_cal_vars[t_idx] = end_cal
                
                w_start = model.NewIntVar(0, len(sorted_workable), f'w_start_{t_idx}')
                w_end = model.NewIntVar(0, len(sorted_workable), f'w_end_{t_idx}')
                model.Add(w_start == 0)
                model.Add(w_end == 0)
                self.ctx.workable_start_vars[t_idx] = w_start
                self.ctx.workable_end_vars[t_idx] = w_end
                self.ctx.task_demands[t_idx] = {'A': 0, 'B': 0}
                
                for d in range(horizon_days):
                    wb = model.NewBoolVar(f'work_{t_idx}_{d}')
                    model.Add(wb == 0)
                    self.ctx.task_working_on_day[(t_idx, d)] = wb
                    self.ctx.assigned_techs[(t_idx, d)] = 0
                    self.ctx.assigned_vans[(t_idx, d)] = 0
                    self.ctx.task_daily_hours[(t_idx, d)] = 0
                self.ctx.task_daily_bools[t_idx] = [
                    self.ctx.task_working_on_day[(t_idx, d)] for d in range(horizon_days)
                ]
                continue

            cap_A = vector[0] if days_pieni > 0 else 0
            cap_B = tecnici_residuo if has_residuo else 0
            self.ctx.task_demands[t_idx] = {'A': cap_A, 'B': cap_B}
            
            from models import SolverConstantsRegistry
            fleet_ratio = SolverConstantsRegistry().CONST_FLEET_RATIO_DEFAULT
            cap_A_vans = (cap_A + fleet_ratio - 1) // fleet_ratio if cap_A > 0 else 0
            cap_B_vans = (cap_B + fleet_ratio - 1) // fleet_ratio if cap_B > 0 else 0

            # workable_days indices are 0..W-1 where W = len(sorted_workable)
            W = len(sorted_workable)
            sorted_workable_extended = list(sorted_workable) + [horizon_days]

            # --- BLOCCO A: Giorni Pieni ---
            w_start_A = model.NewIntVar(0, W, f'w_start_A_{t_idx}')
            w_end_A = model.NewIntVar(0, W, f'w_end_A_{t_idx}')
            
            if days_pieni > 0:
                interval_A = model.NewOptionalIntervalVar(
                    w_start_A, 
                    days_pieni, 
                    w_end_A, 
                    is_completed, 
                    f'interval_A_{t_idx}'
                )
                self.ctx.start_A_vars[t_idx] = w_start_A
                self.ctx.end_A_vars[t_idx] = w_end_A
                self.ctx.interval_A_vars[t_idx] = interval_A
            else:
                model.Add(w_start_A == 0)
                model.Add(w_end_A == 0)

            # --- BLOCCO B: Residuo ---
            w_start_B = model.NewIntVar(0, W, f'w_start_B_{t_idx}')
            w_end_B = model.NewIntVar(0, W, f'w_end_B_{t_idx}')
            
            if has_residuo:
                interval_B = model.NewOptionalIntervalVar(
                    w_start_B, 
                    1, # Durata residuo = 1 giorno workable
                    w_end_B, 
                    is_completed, 
                    f'interval_B_{t_idx}'
                )
                self.ctx.start_B_vars[t_idx] = w_start_B
                self.ctx.end_B_vars[t_idx] = w_end_B
                self.ctx.interval_B_vars[t_idx] = interval_B
                
                # Contiguità flessibile: il blocco B deve iniziare dopo la fine di A, 
                # ma può esserci un gap massimo di 1 giorno lavorativo workable.
                if days_pieni > 0:
                    model.Add(w_start_B >= w_end_A).OnlyEnforceIf(is_completed)
                    model.Add(w_start_B <= w_end_A + 1).OnlyEnforceIf(is_completed)
            else:
                model.Add(w_start_B == 0)
                model.Add(w_end_B == 0)

            # --- Definizione intervallo complessivo su asse workable ---
            w_start = model.NewIntVar(0, W, f'w_start_{t_idx}')
            w_end = model.NewIntVar(0, W, f'w_end_{t_idx}')
            
            if days_pieni > 0:
                model.Add(w_start == w_start_A)
                if has_residuo:
                    model.Add(w_end == w_end_B)
                else:
                    model.Add(w_end == w_end_A)
            else:
                if has_residuo:
                    model.Add(w_start == w_start_B)
                    model.Add(w_end == w_end_B)
                else:
                    model.Add(w_start == 0)
                    model.Add(w_end == 0)

            self.ctx.workable_start_vars[t_idx] = w_start
            self.ctx.workable_end_vars[t_idx] = w_end

            # --- Mappatura su Asse Calendar ---
            # Mappiamo start_cal ed end_cal (necessari per scadenze e objective builder)
            w_start_for_cal = model.NewIntVar(0, W, f'w_start_cal_{t_idx}')
            w_end_minus_1 = model.NewIntVar(0, W, f'w_end_m1_{t_idx}')
            
            model.Add(w_end_minus_1 == w_end - 1).OnlyEnforceIf(is_completed)
            model.Add(w_end_minus_1 == W).OnlyEnforceIf(is_completed.Not())

            model.Add(w_start_for_cal == w_start).OnlyEnforceIf(is_completed)
            model.Add(w_start_for_cal == W).OnlyEnforceIf(is_completed.Not())

            start_cal = model.NewIntVar(0, horizon_days, f'start_cal_{t_idx}')
            end_cal = model.NewIntVar(0, horizon_days, f'end_cal_{t_idx}')

            model.AddElement(w_start_for_cal, sorted_workable_extended, start_cal)

            end_cal_lookup = model.NewIntVar(0, horizon_days, f'end_cal_lookup_{t_idx}')
            model.AddElement(w_end_minus_1, sorted_workable_extended, end_cal_lookup)

            model.Add(end_cal == end_cal_lookup + 1).OnlyEnforceIf(is_completed)
            model.Add(end_cal == 0).OnlyEnforceIf(is_completed.Not())

            self.ctx.start_cal_vars[t_idx] = start_cal
            self.ctx.end_cal_vars[t_idx] = end_cal

            # Vincolo hard di Data Inizio Forzata (Fixed Start)
            if task.IsFixed and task.fixed_cal_idx is not None:
                max_dev = task.Max_Deviation_j or 0
                exact = (max_dev == 0)
                min_start = max(0, task.fixed_cal_idx - max_dev)
                max_start = min(horizon_days, task.fixed_cal_idx + max_dev)

                if exact:
                    model.Add(start_cal == task.fixed_cal_idx).OnlyEnforceIf(is_completed)
                else:
                    model.Add(start_cal >= min_start).OnlyEnforceIf(is_completed)
                    model.Add(start_cal <= max_start).OnlyEnforceIf(is_completed)

            # AWAY TASK HARD CONSTRAINT (Trasferte)
            if getattr(task, 'Is_Trasferta', False):
                allowed_starts = getattr(task, 'allowed_away_start_days', [])
                if not allowed_starts:
                    model.Add(is_completed == 0)
                else:
                    start_at_vars = []
                    for as_idx in allowed_starts:
                        start_var = model.NewBoolVar(f'away_start_{t_idx}_{as_idx}')
                        start_at_vars.append(start_var)
                        model.Add(start_cal == as_idx).OnlyEnforceIf(start_var)

                    model.Add(cp_model.LinearExpr.Sum(start_at_vars) == is_completed)

            # --- Collegamento alla griglia giornaliera workable ---
            daily_work_bools = [0] * horizon_days
            w_in_A_vars = []
            w_in_B_vars = []

            for w_idx, d in enumerate(sorted_workable):
                w_in_A = model.NewBoolVar(f'w_in_A_{t_idx}_{w_idx}')
                if days_pieni > 0:
                    model.Add(w_start_A <= w_idx).OnlyEnforceIf(w_in_A)
                    model.Add(w_end_A > w_idx).OnlyEnforceIf(w_in_A)
                else:
                    model.Add(w_in_A == 0)
                w_in_A_vars.append(w_in_A)

                w_in_B = model.NewBoolVar(f'w_in_B_{t_idx}_{w_idx}')
                if has_residuo:
                    model.Add(w_start_B <= w_idx).OnlyEnforceIf(w_in_B)
                    model.Add(w_end_B > w_idx).OnlyEnforceIf(w_in_B)
                else:
                    model.Add(w_in_B == 0)
                w_in_B_vars.append(w_in_B)

                working_today = model.NewBoolVar(f'work_{t_idx}_{d}')
                model.Add(working_today == w_in_A + w_in_B)

                self.ctx.task_working_on_day[(t_idx, d)] = working_today
                daily_work_bools[d] = working_today

                assigned_techs_var = model.NewIntVar(0, max(cap_A, cap_B), f'techs_{t_idx}_{d}')
                model.Add(assigned_techs_var == w_in_A * cap_A + w_in_B * cap_B)
                self.ctx.assigned_techs[(t_idx, d)] = assigned_techs_var

                assigned_vans_var = model.NewIntVar(0, max(cap_A_vans, cap_B_vans), f'vans_{t_idx}_{d}')
                model.Add(assigned_vans_var == w_in_A * cap_A_vans + w_in_B * cap_B_vans)
                self.ctx.assigned_vans[(t_idx, d)] = assigned_vans_var

                curr_date = self.ctx.start_date + datetime.timedelta(days=d)
                _, day_h_lim = self.ctx.get_daily_limits(
                    curr_date,
                    int(h_max * self.ctx.scale),
                    self.ctx.request.settings.N_max
                )
                self.ctx.task_daily_hours[(t_idx, d)] = assigned_techs_var * day_h_lim

            # Forza consistenza tra la somma dei booleani e la durata/completamento dei blocchi
            if days_pieni > 0:
                model.Add(cp_model.LinearExpr.Sum(w_in_A_vars) == days_pieni).OnlyEnforceIf(is_completed)
                model.Add(cp_model.LinearExpr.Sum(w_in_A_vars) == 0).OnlyEnforceIf(is_completed.Not())
            else:
                model.Add(cp_model.LinearExpr.Sum(w_in_A_vars) == 0)

            if has_residuo:
                model.Add(cp_model.LinearExpr.Sum(w_in_B_vars) == 1).OnlyEnforceIf(is_completed)
                model.Add(cp_model.LinearExpr.Sum(w_in_B_vars) == 0).OnlyEnforceIf(is_completed.Not())
            else:
                model.Add(cp_model.LinearExpr.Sum(w_in_B_vars) == 0)

            # Per i giorni non workable, forziamo tutto a zero (Pruning Costante)
            for d in range(horizon_days):
                if d not in self.ctx.workable_days_set:
                    self.ctx.task_working_on_day[(t_idx, d)] = 0
                    self.ctx.assigned_techs[(t_idx, d)] = 0
                    self.ctx.assigned_vans[(t_idx, d)] = 0
                    self.ctx.task_daily_hours[(t_idx, d)] = 0
                    daily_work_bools[d] = 0

            self.ctx.task_daily_bools[t_idx] = daily_work_bools

            

        # --- EDGE-FINDING: GESTIONE CAPACITÀ GLOBALE CON GHOST INTERVALS SU ASSE WORKABLE ---
        all_intervals = []
        all_demands = []

        n_max = self.ctx.request.settings.N_max
        h_max_scaled = int(self.ctx.request.settings.H_max * self.ctx.scale)

        # 1. Raccolta degli intervalli dei cantieri reali (su asse workable)
        for t_idx, task in enumerate(self.ctx.request.tasks):
            profile = self.ctx.task_profiles_v2[task.ID_Task]
            cap_A = self.ctx.task_demands[t_idx]['A']
            cap_B = self.ctx.task_demands[t_idx]['B']

            if profile.days_pieni > 0 and t_idx in self.ctx.interval_A_vars:
                all_intervals.append(self.ctx.interval_A_vars[t_idx])
                all_demands.append(cap_A)

            if profile.has_residuo and t_idx in self.ctx.interval_B_vars:
                all_intervals.append(self.ctx.interval_B_vars[t_idx])
                all_demands.append(cap_B)

        # 2. Generazione dei Ghost Intervals per compensare i giorni a capacità ridotta (su asse workable)
        for w_idx, d in enumerate(sorted_workable):
            curr_date = self.ctx.start_date + datetime.timedelta(days=d)
            day_n_lim, _ = self.ctx.get_daily_limits(curr_date, h_max_scaled, n_max)
            
            mancanti = max(0, int(n_max - day_n_lim))
            
            if mancanti > 0:
                dummy_start = self.ctx.model.NewConstant(w_idx)
                dummy_end = self.ctx.model.NewConstant(w_idx + 1)
                dummy_int = self.ctx.model.NewIntervalVar(dummy_start, 1, dummy_end, f'dummy_ghost_w_{w_idx}')
                
                all_intervals.append(dummy_int)
                all_demands.append(mancanti)

        # 3. Applicazione del vincolo cumulativo globale
        if all_intervals:
            self.ctx.model.AddCumulative(all_intervals, all_demands, n_max)

        # --- Vincolo hard di capacità furgoni (Linearizzazione giornaliera) ---
        # Ciascun cantiere occupa furgoni in base al numero di tecnici assegnati: (tecnici + 2) // 3
        # Inoltre, la flotta disponibile viene ridotta per ciascun giorno in base a demo e furgoni in officina (meccanico)
        n_vans = self.ctx.request.settings.N_vans
        van_constraints_count = 0

        for d in sorted(self.ctx.workable_days_set):
            vans_today = [
                self.ctx.assigned_vans[(t_idx, d)]
                for t_idx in range(len(self.ctx.request.tasks))
                if (t_idx, d) in self.ctx.assigned_vans 
                and not isinstance(self.ctx.assigned_vans[(t_idx, d)], int)
            ]

            # Furgoni per eventuali task fissati o pre-assegnati (costanti intere)
            fixed_today_vans = sum(
                (self.ctx.assigned_vans[(t_idx, d)] if isinstance(self.ctx.assigned_vans[(t_idx, d)], int) else 0)
                for t_idx in range(len(self.ctx.request.tasks))
                if (t_idx, d) in self.ctx.assigned_vans
            )

            # Recuperiamo la capacità furgoni limitata del giorno d (escludendo demo e meccanico)
            curr_date = self.ctx.start_date + datetime.timedelta(days=d)
            mod = self.ctx.get_modifier(curr_date)
            demo_count = mod.demo if (mod and mod.demo) else 0
            meccanico_count = mod.meccanico if (mod and mod.meccanico) else 0
            day_vans_limit = max(0, n_vans - demo_count - meccanico_count)

            if vans_today or fixed_today_vans > 0:
                self.ctx.model.Add(cp_model.LinearExpr.Sum(vans_today) + fixed_today_vans <= day_vans_limit)
                van_constraints_count += 1
                
        logger.info(
            "[VAN-CAPACITY] Vincolo hard furgoni aggiunto: "
            f"{van_constraints_count} equazioni lineari giornaliere, "
            f"capacity_limit={n_vans}"
        )

        # --- Vincolo sequenziale per manual splits ---
        from collections import defaultdict
        splits = defaultdict(dict)
        for t_idx, task in enumerate(self.ctx.request.tasks):
            info = extract_split_info(task.ID_Task)
            if info:
                base, part = info
                splits[base][part] = (t_idx, task.ID_Task)

        for base, parts in sorted(splits.items()):
            part_a = parts.get('A')
            part_b = parts.get('B')
            
            if part_a and part_b:
                t_idx_a, id_a = part_a
                t_idx_b, id_b = part_b
                
                is_completed_a = self.ctx.is_completed[t_idx_a]
                is_completed_b = self.ctx.is_completed[t_idx_b]
                w_start_b = self.ctx.workable_start_vars[t_idx_b]
                w_end_a = self.ctx.workable_end_vars[t_idx_a]
                
                model.Add(is_completed_b <= is_completed_a)
                # Contiguità flessibile sull'asse workable:
                # B deve iniziare dopo la fine di A, con gap controllato da split_gap.
                model.Add(w_start_b >= w_end_a + 1).OnlyEnforceIf(is_completed_b)
                # Limite hard massimo del gap per evitare deriva temporale (es. max 7 giorni workable)
                model.Add(w_start_b <= w_end_a + 8).OnlyEnforceIf(is_completed_b)
                
                # Variabile di gap
                split_gap = model.NewIntVar(0, 7, f'split_gap_{base}')
                model.Add(split_gap == w_start_b - (w_end_a + 1)).OnlyEnforceIf(is_completed_b)
                model.Add(split_gap == 0).OnlyEnforceIf(is_completed_b.Not())
                self.ctx.split_gaps[base] = split_gap
                
                msg_base = f"[SPLIT-SEQ] base_task={base}"
                msg_parts = f"[SPLIT-SEQ] part_a={id_a} part_b={id_b}"
                msg_axis = f"[SPLIT-SEQ] time_axis=workable"
                msg_created = f"[SPLIT-SEQ] precedence_constraint_created=true"
                msg_dir = f"[SPLIT-SEQ] precedence_direction=A_BEFORE_B_WITH_GAP_LIMIT_7"
                msg_owner = f"[SPLIT-SEQ] helper_owner=model_builder.py"
                msg_status = f"[SPLIT-SEQ] final_status=OK"
                
                logger.info(f"{msg_base} | {msg_parts} | time_axis=workable | contiguity=flexible_gap_limit_7 | precedence_created=True")
            else:
                id_a = part_a[1] if part_a else "None"
                id_b = part_b[1] if part_b else "None"
                
                msg_base = f"[SPLIT-SEQ] base_task={base}"
                msg_parts = f"[SPLIT-SEQ] part_a={id_a} part_b={id_b}"
                
                logger.warning(f"{msg_base} | Incomplete split pair: {msg_parts}")

        # --- Decision Strategy per forzare il riempimento cronologico ---
        all_start_vars = list(self.ctx.workable_start_vars.values())
        if all_start_vars:
            self.ctx.model.AddDecisionStrategy(
                all_start_vars,
                cp_model.CHOOSE_LOWEST_MIN,
                cp_model.SELECT_MIN_VALUE
            )

        # Priorità: prima i task con scadenza più vicina (o più pesanti), poi tutto il resto
        self.ctx.model.AddDecisionStrategy(
            list(self.ctx.is_completed.values()),
            cp_model.CHOOSE_HIGHEST_MAX,
            cp_model.SELECT_MAX_VALUE
        )

    def _create_block_metrics(self):
        self.ctx.block_penalty_vars = {}
        for t_idx in range(len(self.ctx.request.tasks)):
            self.ctx.block_penalty_vars[t_idx] = 0
            self.ctx.num_blocks[t_idx] = self.ctx.is_completed[t_idx]

    def _create_week_homogeneity_vars(self):
        """
        Calcola per ogni settimana la deviazione della taglia media dei cantieri attivi
        rispetto alla media globale delle taglie di tutti i cantieri richiesti.
        La taglia di un cantiere è definita come la somma degli elementi del suo vettore squadre.
        """
        start_date = self.ctx.start_date
        first_month = start_date.month
        first_year = start_date.year
        fence = self.ctx.fence_day_index
        h_max = self.ctx.request.settings.H_max

        # Raggruppa i giorni workable del primo mese per settimana ISO
        weeks = {}
        for d in self.ctx.workable_days_set:
            curr_date = start_date + datetime.timedelta(days=d)
            if curr_date.month != first_month or curr_date.year != first_year:
                continue
            if d < fence:
                continue
            iso_year, iso_week, _ = curr_date.isocalendar()
            weeks.setdefault((iso_year, iso_week), []).append(d)

        self.ctx.week_score_vars = []
        if len(weeks) < 2:
            return

        # 1. Calcola la taglia (somma del vettore) per ciascun cantiere sfruttando i dati centralizzati
        task_sizes = []
        for t_idx, task in enumerate(self.ctx.request.tasks):
            profile = self.ctx.task_profiles_v2[task.ID_Task]
            cap_A = self.ctx.task_demands[t_idx]['A']
            cap_B = self.ctx.task_demands[t_idx]['B']
            
            # La taglia totale è (capacità blocco A * giorni pieni) + capacità residua
            total_size = (cap_A * profile.days_pieni) + cap_B
            task_sizes.append(total_size)

        n_tasks = len(self.ctx.request.tasks)
        sum_sizes = sum(task_sizes)
        
        # 2. Calcola lo scostamento intero riscalato per ciascun task:
        # scaled_diff = taglia * n_tasks - somma_totale_taglie
        scaled_diffs = [task_sizes[i] * n_tasks - sum_sizes for i in range(n_tasks)]
        max_possible_deviation = max(1, sum(abs(d) for d in scaled_diffs))

        # Salva max_possible_deviation nel context per dimensionare le variabili in objective_builder
        self.ctx.max_homogeneity_deviation = max_possible_deviation

        # 3. Costruisci la variabile di deviazione per ciascuna settimana
        for w_idx, (wk, day_indices) in enumerate(sorted(weeks.items())):
            iso_year, iso_week = wk
            week_work_per_task = []
            w_diff_values = []
            week_task_indices = []

            for t_idx, task in enumerate(self.ctx.request.tasks):
                # Pruning preventivo: se la settimana inizia dopo la scadenza del cantiere,
                # o se il cantiere (fixed) inizia dopo la fine della settimana, non può essere attivo.
                min_week_day = min(day_indices)
                max_week_day = max(day_indices)
                
                cannot_be_active = False
                if task.due_cal_idx is not None and task.due_cal_idx < min_week_day:
                    cannot_be_active = True
                if task.IsFixed and task.fixed_cal_idx is not None and task.fixed_cal_idx > max_week_day:
                    cannot_be_active = True
                    
                work_bools = [
                    self.ctx.task_working_on_day[(t_idx, d)]
                    for d in day_indices
                    if (t_idx, d) in self.ctx.task_working_on_day
                    and not isinstance(self.ctx.task_working_on_day[(t_idx, d)], int)
                ]
                
                if cannot_be_active or not work_bools:
                    continue

                active = self.ctx.model.NewBoolVar(f'wact_{w_idx}_{t_idx}')
                self.ctx.model.AddMaxEquality(active, work_bools)
                week_work_per_task.append(active)
                w_diff_values.append(scaled_diffs[t_idx])
                week_task_indices.append(t_idx)

            if not week_work_per_task:
                continue

            week_score = self.ctx.model.NewIntVar(-max_possible_deviation, max_possible_deviation, f'wscore_{w_idx}')
            self.ctx.model.Add(
                week_score == cp_model.LinearExpr.Sum(
                    [active * diff for active, diff in zip(week_work_per_task, w_diff_values)]
                )
            )
            self.ctx.week_score_vars.append(week_score)

            task_sizes = [t.size_weight_j for t in self.ctx.request.tasks]
            week_total_size = sum(task_sizes[t_idx] for t_idx in week_task_indices)
            week_mean_size = week_total_size / len(week_task_indices)

            from core.solver.debug_reporter import report_week_mean
            report_week_mean(
                w_idx=w_idx,
                iso_year=iso_year,
                iso_week=iso_week,
                active_tasks_count=len(week_task_indices),
                week_mean_size=week_mean_size
            )

        logger.info(f"[MODEL] Week homogeneity basata su scostamento vettori: {len(self.ctx.week_score_vars)} settimane.")
