import datetime
import logging
import traceback
from typing import List, Optional, Tuple
from ortools.sat.python import cp_model
from core.logger import get_logger
from core.solver.context import SolverContext
from core.config import settings

logger = get_logger('MODEL')

class ModelBuilder:
    """
    Gestisce la creazione delle variabili e l'aggiunta dei vincoli al modello CP-SAT.
    """
    def __init__(self, ctx: SolverContext):
        self.ctx = ctx
        self.ORTOOLS_MAX_INT = 2_000_000_000

    def build(self):
        """Crea variabili e vincoli locali e globali."""
        self._create_variables_and_constraints()
        self._add_global_constraints()

    def _create_variables_and_constraints(self):
        logger.debug(f"[TRACE_STEP_1.1] Inizio creazione variabili per {len(self.ctx.request.tasks)} task...")
        
        h_max_scaled = int(self.ctx.request.settings.H_max * self.ctx.scale)
        n_max = self.ctx.request.settings.N_max
        buffer = self.ctx.request.settings.Buffer_Time

        try:
            for t_idx, task in enumerate(self.ctx.request.tasks):
                if t_idx % 10 == 0: logger.debug(f"[TRACE_STEP_1.2] Creazione variabili task {t_idx}/{len(self.ctx.request.tasks)}...")
                
                w_scaled = max(0, int(task.W_j * buffer * self.ctx.scale))
                travel_h_scaled = int((task.Travel_Time or 0) * self.ctx.scale)
                self.ctx.is_completed[t_idx] = self.ctx.model.NewBoolVar(f'completed_{t_idx}')
                
                fixed_day = self._get_fixed_day_offset(task)
                task_total_vars = []
                daily_work_bools = []

                for d in range(self.ctx.fence_day_index, self.ctx.horizon_days):
                    curr_date = self.ctx.start_date + datetime.timedelta(days=d)
                    day_n_limit, day_h_limit = self.ctx.get_daily_limits(curr_date, h_max_scaled, n_max)
                    
                    name_working = f'working_{t_idx}_{d}'
                    working_today = self.ctx.model.NewBoolVar(name_working)
                    self.ctx.task_working_on_day[(t_idx, d)] = working_today
                    daily_work_bools.append(working_today)

                    if day_n_limit == 0:
                        self.ctx.model.Add(working_today == 0)
                        continue

                    if fixed_day is not None:
                        deviation = task.Max_Deviation_j or 0
                        if d < fixed_day - deviation or d > fixed_day + deviation:
                            self.ctx.model.Add(working_today == 0)
                            continue

                    local_n_limit = task.N_max_local_j if task.N_max_local_j is not None else 10
                    safe_nmax = max(1, int(min(local_n_limit, day_n_limit, 10)))

                    day_task_tech_bools = []
                    mod = self.ctx.get_modifier(curr_date)
                    if mod and mod.chiusura_aziendale:
                        self.ctx.model.Add(working_today == 0)
                        continue

                    techs_unavailable = (mod.tecnico_indisponibile if mod else 0) + (mod.demo if mod else 0)
                    techs_available_today = max(0, day_n_limit - techs_unavailable)

                    for tech_idx in range(n_max):
                        if tech_idx >= techs_available_today:
                            continue

                        name_on = f'on_{t_idx}_{tech_idx}_{d}'
                        is_on = self.ctx.model.NewBoolVar(name_on)
                        
                        lb = 0
                        ub = max(lb, min(int(day_h_limit), int(w_scaled), self.ORTOOLS_MAX_INT))
                        
                        name_h = f'h_{t_idx}_{tech_idx}_{d}'
                        h = self.ctx.model.NewIntVar(lb, ub, name_h)
                        
                        self.ctx.model.Add(h == 0).OnlyEnforceIf(is_on.Not())
                        self.ctx.model.Add(h >= int(1.0 * self.ctx.scale)).OnlyEnforceIf(is_on)
                        self.ctx.model.Add(h + travel_h_scaled <= day_h_limit).OnlyEnforceIf(is_on)
                        
                        self.ctx.tech_task_assigned[(t_idx, tech_idx, d)] = is_on
                        self.ctx.tech_task_hours[(t_idx, tech_idx, d)] = h
                        task_total_vars.append(h)
                        day_task_tech_bools.append(is_on)
                    
                    if day_task_tech_bools:
                        self.ctx.model.AddMaxEquality(working_today, day_task_tech_bools)
                        self.ctx.model.Add(cp_model.LinearExpr.Sum(day_task_tech_bools) <= safe_nmax)
                    else:
                        self.ctx.model.Add(working_today == 0)
                
                self.ctx.task_daily_bools[t_idx] = daily_work_bools
                total_hours = cp_model.LinearExpr.Sum(task_total_vars)
                self.ctx.model.Add(total_hours <= w_scaled)
                self.ctx.model.Add(total_hours == w_scaled).OnlyEnforceIf(self.ctx.is_completed[t_idx])

                # Logica Stuck/SNF
                completion_threshold = self.ctx.request.settings.threshold_completion_threshold
                threshold_val = max(0, int(w_scaled * completion_threshold))
                is_stuck = self.ctx.model.NewBoolVar(f'stuck_{t_idx}')
                self.ctx.model.Add(total_hours >= threshold_val).OnlyEnforceIf(is_stuck)
                self.ctx.model.Add(is_stuck == 0).OnlyEnforceIf(self.ctx.is_completed[t_idx])
                self.ctx.model.Add(total_hours <= threshold_val - 1).OnlyEnforceIf([is_stuck.Not(), self.ctx.is_completed[t_idx].Not()])
                self.ctx.stuck_penalties[t_idx] = is_stuck

                if self.ctx.workable_days:
                    last_day = self.ctx.workable_days[-1]
                    if last_day >= self.ctx.fence_day_index:
                        self.ctx.model.Add(is_stuck == 0).OnlyEnforceIf(self.ctx.task_working_on_day[(t_idx, last_day)])

                is_started = self.ctx.model.NewBoolVar(f'started_{t_idx}')
                self.ctx.model.Add(total_hours >= 1).OnlyEnforceIf(is_started)
                self.ctx.model.Add(total_hours == 0).OnlyEnforceIf(is_started.Not())
                self.ctx.task_is_started[t_idx] = is_started

                if task.W_j < self.ctx.request.settings.threshold_medium_task_limit:
                    is_snf = self.ctx.model.NewBoolVar(f'snf_{t_idx}')
                    self.ctx.model.Add(is_snf == 1).OnlyEnforceIf([is_started, self.ctx.is_completed[t_idx].Not()])
                    self.ctx.model.Add(is_snf == 0).OnlyEnforceIf(is_started.Not())
                    self.ctx.model.Add(is_snf == 0).OnlyEnforceIf(self.ctx.is_completed[t_idx])
                    self.ctx.stuck_penalties[f'snf_{t_idx}'] = is_snf

                if task.W_j < self.ctx.request.settings.threshold_small_task_limit:
                    self._add_preemption_lock_constraint(t_idx, daily_work_bools)
                if task.Preemption_Lock:
                    self._add_preemption_lock_constraint(t_idx, daily_work_bools)

            logger.debug("[TRACE_STEP_1.2] Creazione variabili completata con successo")
        except Exception as e:
            logger.error(f"[TRACE_STEP_1_ERROR] Errore fatale: {e}")
            logger.error(traceback.format_exc())
            raise e

    def _add_global_constraints(self):
        logger.debug("[TRACE_STEP_2] Inizio aggiunta vincoli globali...")
        n_max = self.ctx.request.settings.N_max
        n_vans = self.ctx.request.settings.N_vans
        h_max_scaled = int(self.ctx.request.settings.H_max * self.ctx.scale)
        travel_between = int((self.ctx.request.settings.Travel_Between_Tasks or 0) * self.ctx.scale)

        for d in self.ctx.workable_days:
            curr_date = self.ctx.start_date + datetime.timedelta(days=d)
            _, day_h_limit = self.ctx.get_daily_limits(curr_date, h_max_scaled, n_max)
            
            for tech_idx in range(n_max):
                tasks_today = [self.ctx.tech_task_assigned[(t_idx, tech_idx, d)] 
                               for t_idx in range(len(self.ctx.request.tasks))
                               if (t_idx, tech_idx, d) in self.ctx.tech_task_assigned]
                if not tasks_today: continue

                num_tasks = cp_model.LinearExpr.Sum(tasks_today)
                switches = self.ctx.model.NewIntVar(0, int(settings.MAX_SWITCHES_PER_DAY), f'sw_{tech_idx}_{d}')
                self.ctx.model.Add(switches >= num_tasks - 1)
                
                work_h_vars = [self.ctx.tech_task_hours[(t_idx, tech_idx, d)] 
                               for t_idx in range(len(self.ctx.request.tasks))
                               if (t_idx, tech_idx, d) in self.ctx.tech_task_hours]
                if work_h_vars:
                    total_work = cp_model.LinearExpr.Sum(work_h_vars)
                    if self.ctx.request.settings.allow_multiple_tasks_per_day:
                        self.ctx.model.Add(total_work + switches * travel_between <= int(day_h_limit))
                    else:
                        self.ctx.model.Add(total_work <= int(day_h_limit))
                        self.ctx.model.Add(num_tasks <= 1)

        for d in self.ctx.workable_days:
            curr_date = self.ctx.start_date + datetime.timedelta(days=d)
            mod = self.ctx.get_modifier(curr_date)
            meccanico = mod.meccanico if mod else 0
            demo = mod.demo if mod else 0
            available_vans = max(0, int(n_vans - meccanico - demo))
            
            active_today = [self.ctx.task_working_on_day[(t_idx, d)] 
                            for t_idx in range(len(self.ctx.request.tasks)) 
                            if (t_idx, d) in self.ctx.task_working_on_day]
            if active_today:
                self.ctx.model.Add(cp_model.LinearExpr.Sum(active_today) <= available_vans)

        if settings.GLOBAL_SYMMETRY_BREAKING:
            monthly_hours = []
            for tech_idx in range(n_max):
                tech_h_vars = [self.ctx.tech_task_hours[(t_idx, tech_idx, d)]
                               for t_idx in range(len(self.ctx.request.tasks))
                               for d in self.ctx.workable_days
                               if (t_idx, tech_idx, d) in self.ctx.tech_task_hours]
                monthly_hours.append(cp_model.LinearExpr.Sum(tech_h_vars) if tech_h_vars else 0)
            for tech_idx in range(n_max - 1):
                self.ctx.model.Add(monthly_hours[tech_idx] >= monthly_hours[tech_idx + 1])

            # Symmetry breaking su task identici e liberi (approccio leggero)
            tasks_list = self.ctx.request.tasks
            groups = {}
            for t_idx, task in enumerate(tasks_list):
                if (not task.IsFixed and
                    not task.Preemption_Lock and
                    task.preferredStartDate is None and
                    task.Due_Date is None):
                    key = round(task.W_j, 2)
                    groups.setdefault(key, []).append(t_idx)

            num_sym_constraints = 0
            for wj_key, group in groups.items():
                if len(group) < 2:
                    continue
                for i in range(len(group) - 1):
                    t_a = group[i]
                    t_b = group[i + 1]
                    # Weighted sum: task che lavora prima ha somma ponderata MINORE
                    # sum(d * working_on_day[t, d]) per d in workable_days
                    # Se t_a inizia prima di t_b → weighted_sum_a <= weighted_sum_b
                    vars_a = [(self.ctx.task_working_on_day[(t_a, d)], d)
                              for d in self.ctx.workable_days
                              if (t_a, d) in self.ctx.task_working_on_day]
                    vars_b = [(self.ctx.task_working_on_day[(t_b, d)], d)
                              for d in self.ctx.workable_days
                              if (t_b, d) in self.ctx.task_working_on_day]
                    if not vars_a or not vars_b:
                        continue
                    weighted_a = cp_model.LinearExpr.WeightedSum(
                        [v for v, _ in vars_a], [w for _, w in vars_a])
                    weighted_b = cp_model.LinearExpr.WeightedSum(
                        [v for v, _ in vars_b], [w for _, w in vars_b])
                    self.ctx.model.Add(weighted_a <= weighted_b)
                    num_sym_constraints += 1

            logger.debug(f'[SYMMETRY_BREAK] task_groups='
                         f'{len([g for g in groups.values() if len(g)>1])} '
                         f'constraints={num_sym_constraints}')


    def _add_preemption_lock_constraint(self, t_idx, daily_bools):
        workable = self.ctx.workable_days
        if len(workable) < 2: return
        for i in range(1, len(workable) - 1):
            prev, curr, nxt = workable[i-1], workable[i], workable[i+1]
            self.ctx.model.Add(daily_bools[curr] >= daily_bools[prev] + daily_bools[nxt] - 1)
        starts = []
        for i, d_idx in enumerate(workable):
            is_start = self.ctx.model.NewBoolVar(f'start_signal_{t_idx}_{d_idx}')
            prev_val = daily_bools[i-1] if i > 0 else 0
            self.ctx.model.Add(is_start >= daily_bools[i] - prev_val)
            starts.append(is_start)
        if starts: self.ctx.model.Add(cp_model.LinearExpr.Sum(starts) <= 1)

    def _get_fixed_day_offset(self, task):
        if task.IsFixed and task.StartDate_User_j:
            try:
                fixed_dt = datetime.datetime.fromisoformat(task.StartDate_User_j.split('T')[0])
                return (fixed_dt - self.ctx.start_date).days
            except: pass
        return None
