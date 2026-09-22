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
        self._create_variables_and_constraints()
        self._create_block_metrics()
        self._create_week_homogeneity_vars()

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
        self.ctx.start_A2_vars = {}
        self.ctx.end_A2_vars = {}
        self.ctx.active_A2_vars = {}
        self.ctx.interval_A2_vars = {}
        self.ctx.start_A3_vars = {}
        self.ctx.end_A3_vars = {}
        self.ctx.active_A3_vars = {}
        self.ctx.interval_A3_vars = {}
        self.ctx.task_demands = {}
        self.ctx.gap_duration_vars = {}
        
        # --- PRECOMPUTO SATURAZIONE MATEMATICA PER CONSENSO ALLA FRAMMENTAZIONE ---
        W = len(sorted_workable)
        fixed_capacity_usage = {w: 0 for w in range(W)}
        for t2_idx, t2 in enumerate(self.ctx.request.tasks):
            if getattr(t2, 'IsFixed', False) and getattr(t2, 'StartDate_User_j', None):
                t2_pt = self.ctx.get_processed_task(t2)
                if t2_pt.fixed_cal_idx is not None:
                    try:
                        start_w = sorted_workable.index(t2_pt.fixed_cal_idx)
                        profile2 = self.ctx.task_profiles_v2[t2.ID_Task]
                        cap_A = 0
                        if profile2.days_pieni > 0:
                            if t2.custom_vector is not None:
                                valid_vector = [x for x in t2.custom_vector if x > 0]
                                cap_A = valid_vector[0] if valid_vector else 1
                            else:
                                cap_A = t2.get_cap_tecnici(h_max)
                                if cap_A <= 0: cap_A = 1
                        demands = {'A': cap_A, 'B': profile2.tecnici_residuo if profile2.has_residuo else 0}
                        for i in range(profile2.days_pieni):
                            if start_w + i < W:
                                fixed_capacity_usage[start_w + i] += demands['A']
                        if profile2.has_residuo and start_w + profile2.days_pieni < W:
                            fixed_capacity_usage[start_w + profile2.days_pieni] += demands['B']
                    except ValueError:
                        pass
        # -------------------------------------------------------------------------

        for t_idx, task in enumerate(self.ctx.request.tasks):
            pt = self.ctx.get_processed_task(task)
            if pt is None:
                raise ValueError(
                    f"[MODEL-BUILDER-HARDENING] task_id={task.ID_Task} "
                    f"field=ProcessedTask owner=SolverContext.processed_tasks "
                    f"function=ModelBuilder._create_variables_and_constraints"
                )
            profile = self.ctx.task_profiles_v2.get(task.ID_Task)
            if profile is None:
                raise ValueError(
                    f"[MODEL-BUILDER-HARDENING] task_id={task.ID_Task} "
                    f"field=TaskWorkProfile owner=SolverContext.task_profiles_v2 "
                    f"function=ModelBuilder._create_variables_and_constraints"
                )
            
            # --- Variabile di completamento ---
            is_completed = model.NewBoolVar(f'completed_{t_idx}')
            self.ctx.is_completed[t_idx] = is_completed
            
            # Se la data di inizio è fissa, o è una trasferta fissa, il task DEVE essere completato (Hard Constraint)
            if task.IsFixed:
                model.Add(is_completed == 1)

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
            self.ctx.task_vectors[t_idx] = vector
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
            fleet_ratio = SolverConstantsRegistry.CONST_FLEET_RATIO_DEFAULT
            cap_A_vans = (cap_A + fleet_ratio - 1) // fleet_ratio if cap_A > 0 else 0
            cap_B_vans = (cap_B + fleet_ratio - 1) // fleet_ratio if cap_B > 0 else 0

            # workable_days indices are 0..W-1 where W = len(sorted_workable)
            W = len(sorted_workable)
            sorted_workable_extended = list(sorted_workable) + [horizon_days]

            # --- BLOCCHI DI LAVORO FLESSIBILI (A1, A2 e B residuo) ---
            # Per evitare INFEASIBLE quando ci sono cantieri fissi, i giorni pieni (days_pieni)
            # possono essere suddivisi in 2 sotto-blocchi (A1 e A2) a lunghezza variabile,
            # più il blocco A3 (residuo).
            w_start_A1 = model.NewIntVar(0, W, f'w_start_A1_{t_idx}')
            w_end_A1 = model.NewIntVar(0, W, f'w_end_A1_{t_idx}')
            len_A1 = model.NewIntVar(0, max(1, days_pieni), f'len_A1_{t_idx}')
            active_A1 = model.NewBoolVar(f'active_A1_{t_idx}')

            w_start_A2 = model.NewIntVar(0, W, f'w_start_A2_{t_idx}')
            w_end_A2 = model.NewIntVar(0, W, f'w_end_A2_{t_idx}')
            len_A2 = model.NewIntVar(0, max(1, days_pieni), f'len_A2_{t_idx}')
            active_A2 = model.NewBoolVar(f'active_A2_{t_idx}')
            
            w_start_A3 = model.NewIntVar(0, W, f'w_start_A3_{t_idx}')
            w_end_A3 = model.NewIntVar(0, W, f'w_end_A3_{t_idx}')
            active_A3 = model.NewBoolVar(f'active_A3_{t_idx}')

            can_fragment = (
                task.custom_vector is None and
                not getattr(task, 'IsFixed', False) and
                not getattr(task, 'Is_Trasferta', False)
            )

            logger.debug(f"[PREEMPTION] task={getattr(task, 'ID', task.ID_Task)} IsFixed={getattr(task, 'IsFixed', False)} can_fragment={can_fragment}")

            if getattr(task, 'IsFixed', False):
                assert can_fragment == False, f"Violazione vincolo anti-frammentazione: task {getattr(task, 'ID', task.ID_Task)} ha IsFixed=True ma can_fragment=True"

            if days_pieni > 0:
                model.Add(len_A1 > 0).OnlyEnforceIf(active_A1)
                model.Add(len_A1 == 0).OnlyEnforceIf(active_A1.Not())
                model.Add(len_A2 > 0).OnlyEnforceIf(active_A2)
                model.Add(len_A2 == 0).OnlyEnforceIf(active_A2.Not())

                model.Add(len_A1 + len_A2 == days_pieni).OnlyEnforceIf(is_completed)
                model.Add(len_A1 + len_A2 == 0).OnlyEnforceIf(is_completed.Not())

                # A1 parte per primo quando il cantiere è attivo
                model.Add(active_A1 == is_completed)

                # Frammentazione (A2): disattivata solo per cantieri con inibitori espliciti (vettore custom, preemption lock, trasferta)
                if not can_fragment:
                    model.Add(active_A2 == 0)

                interval_A1 = model.NewOptionalIntervalVar(
                    w_start_A1, len_A1, w_end_A1, active_A1, f'interval_A1_{t_idx}'
                )
                self.ctx.start_A_vars[t_idx] = w_start_A1
                self.ctx.end_A_vars[t_idx] = w_end_A1
                self.ctx.interval_A_vars[t_idx] = interval_A1

                interval_A2 = model.NewOptionalIntervalVar(
                    w_start_A2, len_A2, w_end_A2, active_A2, f'interval_A2_{t_idx}'
                )
                self.ctx.start_A2_vars[t_idx] = w_start_A2
                self.ctx.end_A2_vars[t_idx] = w_end_A2
                self.ctx.active_A2_vars[t_idx] = active_A2
                self.ctx.interval_A2_vars[t_idx] = interval_A2

                # Sequenza A1 -> A2 (1 sola frammentazione max)
                model.Add(w_start_A2 >= w_end_A1).OnlyEnforceIf([active_A1, active_A2])
                model.Add(w_start_A2 == 0).OnlyEnforceIf(active_A2.Not())
                model.Add(w_end_A2 == 0).OnlyEnforceIf(active_A2.Not())
            else:
                model.Add(len_A1 == 0)
                model.Add(len_A2 == 0)
                model.Add(active_A1 == 0)
                model.Add(active_A2 == 0)
                model.Add(w_start_A1 == 0)
                model.Add(w_end_A1 == 0)
                model.Add(w_start_A2 == 0)
                model.Add(w_end_A2 == 0)

            # --- BLOCCO A3: Residuo ---
            if has_residuo:
                model.Add(active_A3 == is_completed)
                interval_A3 = model.NewOptionalIntervalVar(
                    w_start_A3, 
                    1, # Durata residuo = 1 giorno workable
                    w_end_A3, 
                    active_A3, 
                    f'interval_A3_{t_idx}'
                )
                self.ctx.start_A3_vars[t_idx] = w_start_A3
                self.ctx.end_A3_vars[t_idx] = w_end_A3
                self.ctx.active_A3_vars[t_idx] = active_A3
                self.ctx.interval_A3_vars[t_idx] = interval_A3
                
                if days_pieni > 0:
                    model.Add(w_start_A3 >= w_end_A2).OnlyEnforceIf([active_A2, active_A3])
                    model.Add(w_start_A3 >= w_end_A1).OnlyEnforceIf([active_A1, active_A2.Not(), active_A3])
            else:
                model.Add(active_A3 == 0)
                model.Add(w_start_A3 == 0)
                model.Add(w_end_A3 == 0)

            # --- Definizione intervallo complessivo su asse workable ---
            w_start = model.NewIntVar(0, W, f'w_start_{t_idx}')
            w_end = model.NewIntVar(0, W, f'w_end_{t_idx}')
            
            if days_pieni > 0:
                model.Add(w_start == w_start_A1)
                if has_residuo:
                    model.Add(w_end == w_end_A3)
                else:
                    model.Add(w_end == w_end_A2).OnlyEnforceIf(active_A2)
                    model.Add(w_end == w_end_A1).OnlyEnforceIf(active_A2.Not())
            else:
                if has_residuo:
                    model.Add(w_start == w_start_A3)
                    model.Add(w_end == w_end_A3)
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
            logger.info(f"[MODEL-BUILD-PHASE] ENTER phase=fixed_start_constraint_build task={task.ID_Task}")
            pt = self.ctx.get_processed_task(task)
            if task.IsFixed:
                if pt.fixed_cal_idx is None:
                    logger.error(f"[MODEL-BUILD-NULL-OPERAND] field=pt.fixed_cal_idx task={task.ID_Task} val1=None val2={task.Max_Deviation_j}")
                    raise ValueError(f"[MODEL-BUILD-NULL-OPERAND] task={task.ID_Task} field=pt.fixed_cal_idx is None for IsFixed=True")

                max_dev = task.Max_Deviation_j
                if max_dev is None:
                    logger.info(f"[MODEL-BUILD-FIELD] field=task.Max_Deviation_j task={task.ID_Task} val=None -> defaulting max_dev=0")
                    max_dev = 0

                fixed_idx = pt.fixed_cal_idx
                exact = (max_dev == 0)
                min_start = max(0, fixed_idx - max_dev)
                max_start = min(horizon_days, fixed_idx + max_dev)

                asm_fixed = model.NewBoolVar(f'asm_fixed_date_{t_idx}')
                model.AddAssumptions([asm_fixed])
                self.ctx.assumption_map[asm_fixed.Index()] = {
                    "group": "fixed_date",
                    "task_id": task.ID_Task,
                    "description": f"Data fissa {task.StartDate_User_j.split('T')[0]} (dev max {max_dev})"
                }

                if exact:
                    model.Add(start_cal == fixed_idx).OnlyEnforceIf([is_completed, asm_fixed])
                else:
                    model.Add(start_cal >= min_start).OnlyEnforceIf([is_completed, asm_fixed])
                    model.Add(start_cal <= max_start).OnlyEnforceIf([is_completed, asm_fixed])
            logger.info(f"[MODEL-BUILD-PHASE] EXIT phase=fixed_start_constraint_build task={task.ID_Task}")

            # AWAY TASK HARD CONSTRAINT (Trasferte)
            if getattr(task, 'Is_Trasferta', False):
                pt = self.ctx.get_processed_task(task)
                if pt is None:
                    raise ValueError(f"[MODEL-BUILDER-HARDENING] task_id={task.ID_Task} owner=SolverContext.processed_tasks function=ModelBuilder._create_variables_and_constraints field=pt")
                allowed_starts = pt.allowed_away_start_days if pt.allowed_away_start_days is not None else []
                asm_travel = model.NewBoolVar(f'asm_travel_{t_idx}')
                model.AddAssumptions([asm_travel])
                self.ctx.assumption_map[asm_travel.Index()] = {
                    "group": "travel",
                    "task_id": task.ID_Task,
                    "description": f"Finestre trasferta per cantiere {task.ID_Task}"
                }

                if not allowed_starts:
                    model.Add(is_completed == 0).OnlyEnforceIf(asm_travel)
                else:
                    start_at_vars = []
                    for as_idx in allowed_starts:
                        start_var = model.NewBoolVar(f'away_start_{t_idx}_{as_idx}')
                        start_at_vars.append(start_var)
                        model.Add(start_cal == as_idx).OnlyEnforceIf(start_var)

                    model.Add(cp_model.LinearExpr.Sum(start_at_vars) == is_completed).OnlyEnforceIf(asm_travel)

            # --- Collegamento alla griglia giornaliera workable ---
            daily_work_bools = [0] * horizon_days
            w_in_A1_vars = []
            w_in_A2_vars = []
            w_in_A3_vars = []

            for w_idx, d in enumerate(sorted_workable):
                w_in_A1 = model.NewBoolVar(f'w_in_A1_{t_idx}_{w_idx}')
                if days_pieni > 0:
                    b_after_start_A1 = model.NewBoolVar(f'b_after_start_A1_{t_idx}_{w_idx}')
                    b_before_end_A1 = model.NewBoolVar(f'b_before_end_A1_{t_idx}_{w_idx}')
                    model.Add(w_start_A1 <= w_idx).OnlyEnforceIf(b_after_start_A1)
                    model.Add(w_start_A1 > w_idx).OnlyEnforceIf(b_after_start_A1.Not())
                    model.Add(w_end_A1 > w_idx).OnlyEnforceIf(b_before_end_A1)
                    model.Add(w_end_A1 <= w_idx).OnlyEnforceIf(b_before_end_A1.Not())

                    model.Add(w_in_A1 == 1).OnlyEnforceIf([active_A1, b_after_start_A1, b_before_end_A1])
                    model.Add(w_in_A1 == 0).OnlyEnforceIf(active_A1.Not())
                    model.Add(w_in_A1 == 0).OnlyEnforceIf(b_after_start_A1.Not())
                    model.Add(w_in_A1 == 0).OnlyEnforceIf(b_before_end_A1.Not())
                else:
                    model.Add(w_in_A1 == 0)
                w_in_A1_vars.append(w_in_A1)

                w_in_A2 = model.NewBoolVar(f'w_in_A2_{t_idx}_{w_idx}')
                if days_pieni > 0:
                    b_after_start_A2 = model.NewBoolVar(f'b_after_start_A2_{t_idx}_{w_idx}')
                    b_before_end_A2 = model.NewBoolVar(f'b_before_end_A2_{t_idx}_{w_idx}')
                    model.Add(w_start_A2 <= w_idx).OnlyEnforceIf(b_after_start_A2)
                    model.Add(w_start_A2 > w_idx).OnlyEnforceIf(b_after_start_A2.Not())
                    model.Add(w_end_A2 > w_idx).OnlyEnforceIf(b_before_end_A2)
                    model.Add(w_end_A2 <= w_idx).OnlyEnforceIf(b_before_end_A2.Not())

                    model.Add(w_in_A2 == 1).OnlyEnforceIf([active_A2, b_after_start_A2, b_before_end_A2])
                    model.Add(w_in_A2 == 0).OnlyEnforceIf(active_A2.Not())
                    model.Add(w_in_A2 == 0).OnlyEnforceIf(b_after_start_A2.Not())
                    model.Add(w_in_A2 == 0).OnlyEnforceIf(b_before_end_A2.Not())
                else:
                    model.Add(w_in_A2 == 0)
                w_in_A2_vars.append(w_in_A2)

                w_in_A3 = model.NewBoolVar(f'w_in_A3_{t_idx}_{w_idx}')
                if has_residuo:
                    w_start_A3 = self.ctx.start_A3_vars[t_idx]
                    w_end_A3 = self.ctx.end_A3_vars[t_idx]
                    b_after_start_A3 = model.NewBoolVar(f'b_after_start_A3_{t_idx}_{w_idx}')
                    b_before_end_A3 = model.NewBoolVar(f'b_before_end_A3_{t_idx}_{w_idx}')
                    model.Add(w_start_A3 <= w_idx).OnlyEnforceIf(b_after_start_A3)
                    model.Add(w_start_A3 > w_idx).OnlyEnforceIf(b_after_start_A3.Not())
                    model.Add(w_end_A3 > w_idx).OnlyEnforceIf(b_before_end_A3)
                    model.Add(w_end_A3 <= w_idx).OnlyEnforceIf(b_before_end_A3.Not())

                    model.Add(w_in_A3 == 1).OnlyEnforceIf([is_completed, b_after_start_A3, b_before_end_A3])
                    model.Add(w_in_A3 == 0).OnlyEnforceIf(is_completed.Not())
                    model.Add(w_in_A3 == 0).OnlyEnforceIf(b_after_start_A3.Not())
                    model.Add(w_in_A3 == 0).OnlyEnforceIf(b_before_end_A3.Not())
                else:
                    model.Add(w_in_A3 == 0)
                w_in_A3_vars.append(w_in_A3)

                working_today = model.NewBoolVar(f'work_{t_idx}_{d}')
                model.Add(working_today == w_in_A1 + w_in_A2 + w_in_A3)

                self.ctx.task_working_on_day[(t_idx, d)] = working_today
                daily_work_bools[d] = working_today

                if task.custom_vector is not None:
                    # Se il task ha un vettore custom, la frammentazione è disabilitata.
                    # Il task è un blocco contiguo di dimensione D, a partire da w_start_A1.
                    vector = self.ctx.task_vectors[t_idx]
                    D_vec = len(vector)
                    
                    # Estendiamo il vettore con uno 0 (indice D_vec)
                    extended_vector_techs = vector + [0]
                    
                    from models import SolverConstantsRegistry
                    fleet_ratio = SolverConstantsRegistry.CONST_FLEET_RATIO_DEFAULT
                    extended_vector_vans = [(x + fleet_ratio - 1) // fleet_ratio if x > 0 else 0 for x in extended_vector_techs]

                    max_techs = max(vector) if vector else 0
                    max_vans = max(extended_vector_vans)
                    
                    assigned_techs_var = model.NewIntVar(0, max_techs, f'techs_{t_idx}_{d}')
                    assigned_vans_var = model.NewIntVar(0, max_vans, f'vans_{t_idx}_{d}')

                    safe_idx = model.NewIntVar(0, D_vec, f'safe_idx_{t_idx}_{d}')
                    
                    # Se lavora, l'indice nel vettore è (w_idx - w_start_A1)
                    model.Add(safe_idx == w_idx - w_start_A1).OnlyEnforceIf(working_today)
                    
                    # Se non lavora, puntiamo allo 0 in fondo all'array esteso
                    model.Add(safe_idx == D_vec).OnlyEnforceIf(working_today.Not())

                    model.AddElement(safe_idx, extended_vector_techs, assigned_techs_var)
                    model.AddElement(safe_idx, extended_vector_vans, assigned_vans_var)
                else:
                    assigned_techs_var = model.NewIntVar(0, max(cap_A, cap_B), f'techs_{t_idx}_{d}')
                    model.Add(assigned_techs_var == (w_in_A1 + w_in_A2) * cap_A + w_in_A3 * cap_B)

                    assigned_vans_var = model.NewIntVar(0, max(cap_A_vans, cap_B_vans), f'vans_{t_idx}_{d}')
                    model.Add(assigned_vans_var == (w_in_A1 + w_in_A2) * cap_A_vans + w_in_A3 * cap_B_vans)

                self.ctx.assigned_techs[(t_idx, d)] = assigned_techs_var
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
                model.Add(cp_model.LinearExpr.Sum(w_in_A1_vars) == len_A1)
                model.Add(cp_model.LinearExpr.Sum(w_in_A2_vars) == len_A2)
            else:
                model.Add(cp_model.LinearExpr.Sum(w_in_A1_vars) == 0)
                model.Add(cp_model.LinearExpr.Sum(w_in_A2_vars) == 0)

            if has_residuo:
                model.Add(cp_model.LinearExpr.Sum(w_in_A3_vars) == 1).OnlyEnforceIf(is_completed)
                model.Add(cp_model.LinearExpr.Sum(w_in_A3_vars) == 0).OnlyEnforceIf(is_completed.Not())
            else:
                model.Add(cp_model.LinearExpr.Sum(w_in_A3_vars) == 0)

            # Per i giorni non workable, forziamo tutto a zero (Pruning Costante)
            for d in range(horizon_days):
                if d not in self.ctx.workable_days_set:
                    self.ctx.task_working_on_day[(t_idx, d)] = 0
                    self.ctx.assigned_techs[(t_idx, d)] = 0
                    self.ctx.assigned_vans[(t_idx, d)] = 0
                    self.ctx.task_daily_hours[(t_idx, d)] = 0
                    daily_work_bools[d] = 0

            self.ctx.task_daily_bools[t_idx] = daily_work_bools

        # --- GESTIONE CAPACITÀ GLOBALE (VINCOLI HARD INVIOLABILI) ---
        n_max = self.ctx.request.settings.N_max
        h_max_scaled = int(self.ctx.request.settings.H_max * self.ctx.scale)

        tech_constraints_count = 0
        for d in sorted(self.ctx.workable_days_set):
            techs_today = [
                self.ctx.assigned_techs[(t_idx, d)]
                for t_idx in range(len(self.ctx.request.tasks))
                if (t_idx, d) in self.ctx.assigned_techs
            ]
            
            curr_date = self.ctx.start_date + datetime.timedelta(days=d)
            day_n_lim, _ = self.ctx.get_daily_limits(curr_date, h_max_scaled, n_max)
            
            if techs_today:
                # VINCOLO HARD RIGIDO: In nessun giorno la somma dei tecnici assegnati può superare day_n_lim
                self.ctx.model.Add(cp_model.LinearExpr.Sum(techs_today) <= day_n_lim)
                tech_constraints_count += 1

        logger.info(
            f"[TECH-CAPACITY] Vincolo hard tecnici aggiunto per {tech_constraints_count} giorni, "
            f"max_capacity={n_max}"
        )

        # --- GESTIONE CAPACITÀ FURGONI (VINCOLI HARD INVIOLABILI) ---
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

            curr_date = self.ctx.start_date + datetime.timedelta(days=d)
            mod = self.ctx.get_modifier(curr_date)
            demo_count = mod.demo if (mod and mod.demo) else 0
            meccanico_count = mod.meccanico if (mod and mod.meccanico) else 0
            day_vans_limit = max(0, n_vans - demo_count - meccanico_count)

            if vans_today or fixed_today_vans > 0:
                # VINCOLO HARD RIGIDO: In nessun giorno la somma dei furgoni usati può superare day_vans_limit
                self.ctx.model.Add(cp_model.LinearExpr.Sum(vans_today) + fixed_today_vans <= day_vans_limit)
                van_constraints_count += 1
                
        logger.info(
            f"[VAN-CAPACITY] Vincolo hard furgoni aggiunto per {van_constraints_count} giorni, "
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
                
                asm_split = model.NewBoolVar(f'asm_split_{base}')
                model.AddAssumptions([asm_split])
                self.ctx.assumption_map[asm_split.Index()] = {
                    "group": "preemption_and_continuity",
                    "task_id": base,
                    "description": f"Vincolo di sequenza e contiguita split manuale ({id_a} -> {id_b})"
                }

                model.Add(is_completed_b <= is_completed_a).OnlyEnforceIf(asm_split)
                model.Add(w_start_b >= w_end_a + 1).OnlyEnforceIf([is_completed_b, asm_split])
                model.Add(w_start_b <= w_end_a + 8).OnlyEnforceIf([is_completed_b, asm_split])
                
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
        model = self.ctx.model
        W = len(self.ctx.workable_days_set)

        for t_idx, task in enumerate(self.ctx.request.tasks):
            profile = self.ctx.task_profiles_v2[task.ID_Task]
            days_pieni = profile.days_pieni
            has_residuo = profile.has_residuo
            is_completed = self.ctx.is_completed[t_idx]

            is_frag_A = model.NewBoolVar(f'is_frag_A_{t_idx}')
            is_frag_B = model.NewBoolVar(f'is_frag_B_{t_idx}')

            if task.custom_vector is not None:
                model.Add(is_frag_A == 0)
                model.Add(is_frag_B == 0)

            gap_dur_A = model.NewIntVar(0, W, f'gap_dur_A_{t_idx}')
            gap_dur_B = model.NewIntVar(0, W, f'gap_dur_B_{t_idx}')

            if days_pieni > 0:
                w_start_A1 = self.ctx.start_A_vars[t_idx]
                w_end_A1 = self.ctx.end_A_vars[t_idx]
                w_start_A2 = self.ctx.start_A2_vars[t_idx]
                w_end_A2 = self.ctx.end_A2_vars[t_idx]
                active_A2 = self.ctx.active_A2_vars[t_idx]

                model.Add(w_start_A2 > w_end_A1).OnlyEnforceIf([is_completed, active_A2, is_frag_A])
                model.Add(w_start_A2 == w_end_A1).OnlyEnforceIf([is_completed, active_A2, is_frag_A.Not()])
                model.Add(is_frag_A == 0).OnlyEnforceIf(active_A2.Not())

                model.Add(gap_dur_A == w_start_A2 - w_end_A1).OnlyEnforceIf([is_completed, active_A2, is_frag_A])
                model.Add(gap_dur_A == 0).OnlyEnforceIf(is_frag_A.Not())

                if has_residuo:
                    w_start_A3 = self.ctx.start_A3_vars[t_idx]
                    model.Add(w_start_A3 > w_end_A2).OnlyEnforceIf([is_completed, active_A2, is_frag_B])
                    model.Add(w_start_A3 == w_end_A2).OnlyEnforceIf([is_completed, active_A2, is_frag_B.Not()])
                    model.Add(w_start_A3 > w_end_A1).OnlyEnforceIf([is_completed, active_A2.Not(), is_frag_B])
                    model.Add(w_start_A3 == w_end_A1).OnlyEnforceIf([is_completed, active_A2.Not(), is_frag_B.Not()])
                    model.Add(is_frag_B == 0).OnlyEnforceIf(is_completed.Not())

                    model.Add(gap_dur_B == w_start_A3 - w_end_A2).OnlyEnforceIf([is_completed, active_A2, is_frag_B])
                    model.Add(gap_dur_B == w_start_A3 - w_end_A1).OnlyEnforceIf([is_completed, active_A2.Not(), is_frag_B])
                    model.Add(gap_dur_B == 0).OnlyEnforceIf(is_frag_B.Not())
                else:
                    model.Add(is_frag_B == 0)
                    model.Add(gap_dur_B == 0)
            elif has_residuo:
                model.Add(is_frag_A == 0)
                model.Add(is_frag_B == 0)
                model.Add(gap_dur_A == 0)
                model.Add(gap_dur_B == 0)
            else:
                model.Add(is_frag_A == 0)
                model.Add(is_frag_B == 0)
                model.Add(gap_dur_A == 0)
                model.Add(gap_dur_B == 0)

            total_frag = model.NewIntVar(0, 2, f'total_frag_{t_idx}')
            model.Add(total_frag == is_frag_A + is_frag_B)
            self.ctx.block_penalty_vars[t_idx] = total_frag

            total_gap_days = model.NewIntVar(0, W * 2, f'total_gap_days_{t_idx}')
            model.Add(total_gap_days == gap_dur_A + gap_dur_B)
            self.ctx.gap_duration_vars[t_idx] = total_gap_days

            # --- OPZIONE 3B: Penalità Quadratica su Giorni Lavorativi di Buco (LUT) ---
            max_gap = W * 2
            quad_lut = [g * g for g in range(max_gap + 1)]
            quad_gap_val = model.NewIntVar(0, max_gap * max_gap, f'quad_gap_val_{t_idx}')
            model.AddElement(total_gap_days, quad_lut, quad_gap_val)
            self.ctx.quad_gap_vars[t_idx] = quad_gap_val

            num_blocks = model.NewIntVar(0, 3, f'num_blocks_{t_idx}')
            model.Add(num_blocks == is_completed + total_frag)
            self.ctx.num_blocks[t_idx] = num_blocks

            # --- RILEVAMENTO SPEZZAMENTO CROSS-MESE ---
            import calendar
            first_month_days = calendar.monthrange(self.ctx.start_date.year, self.ctx.start_date.month)[1]

            starts_m1 = model.NewBoolVar(f'starts_m1_{t_idx}')
            ends_m2 = model.NewBoolVar(f'ends_m2_{t_idx}')
            has_frag = model.NewBoolVar(f'has_frag_{t_idx}')

            start_cal = self.ctx.start_cal_vars[t_idx]
            end_cal = self.ctx.end_cal_vars[t_idx]

            model.Add(start_cal < first_month_days).OnlyEnforceIf(starts_m1)
            model.Add(start_cal >= first_month_days).OnlyEnforceIf(starts_m1.Not())

            model.Add(end_cal > first_month_days).OnlyEnforceIf(ends_m2)
            model.Add(end_cal <= first_month_days).OnlyEnforceIf(ends_m2.Not())

            model.Add(total_frag > 0).OnlyEnforceIf(has_frag)
            model.Add(total_frag == 0).OnlyEnforceIf(has_frag.Not())

            cross_month_split = model.NewBoolVar(f'cross_month_split_{t_idx}')
            model.AddBoolAnd([has_frag, starts_m1, ends_m2]).OnlyEnforceIf(cross_month_split)
            model.AddBoolOr([has_frag.Not(), starts_m1.Not(), ends_m2.Not()]).OnlyEnforceIf(cross_month_split.Not())

            self.ctx.cross_month_split_vars[t_idx] = cross_month_split

        # --- MODELLO 1: CONTATORE GLOBALE FRAMMENTAZIONE CON MOLTIPLICATORE ESPONENZIALE CAPPATO ---
        from models import SolverConstantsRegistry
        cap_max = SolverConstantsRegistry.GLOBAL_EXPONENTIAL_SPLIT_CAP
        num_tasks = len(self.ctx.request.tasks)

        # 1. Contatore globale dei cantieri spezzati (M)
        frag_bools = []
        for t_idx in range(num_tasks):
            frag_b = model.NewBoolVar(f'is_task_frag_{t_idx}')
            total_frag_t = self.ctx.block_penalty_vars[t_idx]
            model.Add(total_frag_t > 0).OnlyEnforceIf(frag_b)
            model.Add(total_frag_t == 0).OnlyEnforceIf(frag_b.Not())
            frag_bools.append(frag_b)

        total_frag_tasks_var = model.NewIntVar(0, num_tasks, 'total_frag_tasks_var')
        model.Add(total_frag_tasks_var == cp_model.LinearExpr.Sum(frag_bools))
        self.ctx.total_frag_tasks_var = total_frag_tasks_var

        # 2. LUT Esponenziale per M (garantito valore assoluto negativo & cap anti-overflow)
        exp_lut = [0]
        for m in range(1, num_tasks + 1):
            val = min(cap_max, 10 ** (m - 1))
            exp_lut.append(val)

        global_exp_mult_var = model.NewIntVar(0, cap_max, 'global_exp_mult_var')
        model.AddElement(total_frag_tasks_var, exp_lut, global_exp_mult_var)
        self.ctx.global_exp_mult_var = global_exp_mult_var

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
                pt = self.ctx.get_processed_task(task)
                min_week_day = min(day_indices)
                max_week_day = max(day_indices)
                
                cannot_be_active = False
                if pt.due_cal_idx is not None and pt.due_cal_idx < min_week_day:
                    cannot_be_active = True
                if task.IsFixed and pt.fixed_cal_idx is not None and pt.fixed_cal_idx > max_week_day:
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

            task_sizes = [self.ctx.get_processed_task(t).size_weight_j for t in self.ctx.request.tasks]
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
