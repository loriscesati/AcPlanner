import datetime
import logging
import traceback
from typing import List, Tuple, Optional
from ortools.sat.python import cp_model
from core.logger import get_logger
from core.solver.context import SolverContext
from models import TaskInput

logger = get_logger('OBJECTIVE')

_SOFT_PIN_PENALTY = -3000
_STUCK_PENALTY_MULTIPLIER = 0.8
_UNDERFILL_SOFT_PENALTY = -1000
_UNDERFILL_HARD_PENALTY = -10000

class ObjectiveBuilder:
    """
    Costruisce la funzione obiettivo gerarchica (Tier 1-5).
    """
    def __init__(self, ctx: SolverContext):
        self.ctx = ctx
        self.weights = {
            "COMPLETION_BONUS": ctx.request.settings.weight_completion_bonus,
            "STUCK_PENALTY": ctx.request.settings.weight_stuck_penalty,
            "SPAN_PENALTY": ctx.request.settings.weight_span_penalty,
            "TECH_STABILITY_BONUS": ctx.request.settings.weight_tech_stability_bonus,
            "HOURLY_BASE": ctx.request.settings.weight_hourly_base,
            "EARLY_FINISH_FACTOR": ctx.request.settings.weight_early_finish_factor,
            "PRIORITY_BOOST_FACTOR": ctx.request.settings.weight_priority_boost_factor,
            "DELAY_PENALTY": ctx.request.settings.weight_delay_penalty,
            "PARALLELISM_BONUS": ctx.request.settings.weight_parallelism_bonus,
            "TRAVEL_MALUS": ctx.request.settings.weight_travel_malus,
            "CONTINUITY_BONUS": ctx.request.settings.weight_continuity_bonus,
            "FRAGMENTATION_PENALTY": ctx.request.settings.weight_fragmentation_penalty,
            "UNDERFILL_PENALTY": ctx.request.settings.weight_underfill_penalty
        }

    def build(self):
        """Assembla la funzione obiettivo."""
        objective_terms = []
        is_completed_vars = list(self.ctx.is_completed.values())
        
        logger.debug(f"[SOLVER] Building Objective with Weights: {self.weights}")
        
        self._add_tier_1_completion(objective_terms)
        self._add_tier_2_deadlines_and_pins(objective_terms)
        self._add_tier_3_quality(objective_terms)
        self._add_tier_4_logistics(objective_terms)
        self._add_tier_5_underfill(objective_terms)
        
        # Hints e Strategia
        self._apply_search_hints()
        self.ctx.model.AddDecisionStrategy(is_completed_vars, cp_model.CHOOSE_FIRST, cp_model.SELECT_MAX_VALUE)
        
        self.ctx.model.Maximize(cp_model.LinearExpr.Sum(objective_terms))

    def _add_tier_1_completion(self, terms):
        for t_idx, task in enumerate(self.ctx.request.tasks):
            bonus = self.weights["COMPLETION_BONUS"]
            self.ctx.business_kpis["n_comp"].append(self.ctx.is_completed[t_idx])
            terms.append(self.ctx.is_completed[t_idx] * bonus)
            self.ctx.obj_components["comp"].append((self.ctx.is_completed[t_idx], bonus))
            
            if t_idx in self.ctx.stuck_penalties:
                stuck_var = self.ctx.stuck_penalties[t_idx]
                penalty = self.weights["STUCK_PENALTY"]
                terms.append(stuck_var * penalty)
                self.ctx.obj_components["stuck"].append((stuck_var, penalty))
                self.ctx.business_kpis["n_stuck"].append(stuck_var)
            
            if f'snf_{t_idx}' in self.ctx.stuck_penalties:
                snf_var = self.ctx.stuck_penalties[f'snf_{t_idx}']
                penalty = int(self.weights["STUCK_PENALTY"] * _STUCK_PENALTY_MULTIPLIER)
                terms.append(snf_var * penalty)
                self.ctx.obj_components["snf"].append((snf_var, penalty))
                self.ctx.business_kpis["n_snf"].append(snf_var)

    def _add_tier_2_deadlines_and_pins(self, terms):
        for t_idx, task in enumerate(self.ctx.request.tasks):
            # Soft Pin
            if task.preferredStartDate and not task.IsFixed:
                pref_day = (task.preferredStartDate - self.ctx.start_date.date()).days
                if 0 <= pref_day < self.ctx.horizon_days:
                    penalty_vars = [self.ctx.tech_task_hours[(t_idx, tech_idx, d)]
                                    for tech_idx in range(self.ctx.request.settings.N_max)
                                    for d in range(self.ctx.fence_day_index, pref_day)
                                    if (t_idx, tech_idx, d) in self.ctx.tech_task_hours]
                    if penalty_vars:
                        weight = _SOFT_PIN_PENALTY
                        terms.append(cp_model.LinearExpr.Sum(penalty_vars) * weight)
                        self.ctx.obj_components["pin"].append((cp_model.LinearExpr.Sum(penalty_vars), weight))

            # Deadlines & Priority
            due_day = self._get_due_day_offset(task)
            priority_boost = task.Local_Priority_Boost or 0.0
            
            h_vars = [self.ctx.tech_task_hours[(t_idx, tech_idx, d)]
                      for tech_idx in range(self.ctx.request.settings.N_max)
                      for d in range(self.ctx.horizon_days)
                      if (t_idx, tech_idx, d) in self.ctx.tech_task_hours]
            
            if h_vars:
                # Priority
                prio_w = int(priority_boost * self.weights["PRIORITY_BOOST_FACTOR"])
                if prio_w != 0:
                    terms.append(cp_model.LinearExpr.Sum(h_vars) * prio_w)
                    for v in h_vars: self.ctx.obj_components["comp"].append((v, prio_w))
                
                # Delay
                if due_day is not None:
                    delay_vars = [self.ctx.tech_task_hours[(t_idx, tech_idx, d)]
                                  for tech_idx in range(self.ctx.request.settings.N_max)
                                  for d in range(due_day + 1, self.ctx.horizon_days)
                                  if (t_idx, tech_idx, d) in self.ctx.tech_task_hours]
                    if delay_vars:
                        weight = -self.weights["DELAY_PENALTY"]
                        terms.append(cp_model.LinearExpr.Sum(delay_vars) * weight)
                        for v in delay_vars:
                            self.ctx.obj_components["delay"].append((v, weight))
                            self.ctx.business_kpis["h_delay"].append(v)

            # Early Finish
            for d in range(self.ctx.horizon_days):
                early_w = (self.ctx.horizon_days - d) * self.weights["EARLY_FINISH_FACTOR"]
                day_h_vars = [self.ctx.tech_task_hours[(t_idx, tech_idx, d)]
                              for tech_idx in range(self.ctx.request.settings.N_max)
                              if (t_idx, tech_idx, d) in self.ctx.tech_task_hours]
                if day_h_vars:
                    terms.append(cp_model.LinearExpr.Sum(day_h_vars) * early_w)
                    for v in day_h_vars: self.ctx.obj_components["early"].append((v, early_w))

    def _add_tier_3_quality(self, terms):
        for t_idx, task in enumerate(self.ctx.request.tasks):
            # Continuità
            cont_vars = []
            for i in range(1, len(self.ctx.business_days)):
                d_prev, d_curr = self.ctx.business_days[i-1], self.ctx.business_days[i]
                if (t_idx, d_prev) in self.ctx.task_working_on_day and (t_idx, d_curr) in self.ctx.task_working_on_day:
                    active = self.ctx.model.NewBoolVar(f'cont_{t_idx}_{d_curr}')
                    self.ctx.model.AddMinEquality(active, [self.ctx.task_working_on_day[(t_idx, d_prev)], self.ctx.task_working_on_day[(t_idx, d_curr)]])
                    cont_vars.append(active)
            if cont_vars:
                weight = self.weights["CONTINUITY_BONUS"]
                terms.append(cp_model.LinearExpr.Sum(cont_vars) * weight)
                for v in cont_vars: self.ctx.obj_components["cont"].append((v, weight))

            # Stabilità
            stab_vars = []
            for tech_idx in range(self.ctx.request.settings.N_max):
                for i in range(1, len(self.ctx.business_days)):
                    d_prev, d_curr = self.ctx.business_days[i-1], self.ctx.business_days[i]
                    if (t_idx, tech_idx, d_prev) in self.ctx.tech_task_assigned and (t_idx, tech_idx, d_curr) in self.ctx.tech_task_assigned:
                        stab = self.ctx.model.NewBoolVar(f'stab_{t_idx}_{tech_idx}_{d_curr}')
                        self.ctx.model.AddMinEquality(stab, [self.ctx.tech_task_assigned[(t_idx, tech_idx, d_prev)], self.ctx.tech_task_assigned[(t_idx, tech_idx, d_curr)]])
                        stab_vars.append(stab)
            if stab_vars:
                weight = self.weights["TECH_STABILITY_BONUS"]
                terms.append(cp_model.LinearExpr.Sum(stab_vars) * weight)
                for v in stab_vars: self.ctx.obj_components["stab"].append((v, weight))

            # Span
            is_started = self.ctx.task_is_started[t_idx]
            start_day = self.ctx.model.NewIntVar(0, self.ctx.horizon_days, f'start_{t_idx}')
            end_day = self.ctx.model.NewIntVar(0, self.ctx.horizon_days, f'end_{t_idx}')
            for d in range(self.ctx.horizon_days):
                if (t_idx, d) in self.ctx.task_working_on_day:
                    v = self.ctx.task_working_on_day[(t_idx, d)]
                    self.ctx.model.Add(start_day <= d).OnlyEnforceIf(v)
                    self.ctx.model.Add(end_day >= d).OnlyEnforceIf(v)
            span = self.ctx.model.NewIntVar(0, self.ctx.horizon_days, f'span_{t_idx}')
            self.ctx.model.Add(span == end_day - start_day).OnlyEnforceIf(is_started)
            self.ctx.model.Add(span == 0).OnlyEnforceIf(is_started.Not())
            weight = self.weights["SPAN_PENALTY"]
            terms.append(span * weight)
            self.ctx.obj_components["span"].append((span, weight))

    def _add_tier_4_logistics(self, terms):
        for t_idx, task in enumerate(self.ctx.request.tasks):
            h_vars = [self.ctx.tech_task_hours[(t_idx, tech_idx, d)]
                      for tech_idx in range(self.ctx.request.settings.N_max)
                      for d in range(self.ctx.horizon_days)
                      if (t_idx, tech_idx, d) in self.ctx.tech_task_hours]
            if h_vars:
                weight = self.weights["HOURLY_BASE"]
                terms.append(cp_model.LinearExpr.Sum(h_vars) * weight)
                for v in h_vars: self.ctx.obj_components["base"].append((v, weight))
            
            on_vars = [self.ctx.tech_task_assigned[(t_idx, tech_idx, d)]
                       for tech_idx in range(self.ctx.request.settings.N_max)
                       for d in range(self.ctx.horizon_days)
                       if (t_idx, tech_idx, d) in self.ctx.tech_task_assigned]
            if on_vars:
                # Parallelism
                weight = self.weights["PARALLELISM_BONUS"]
                terms.append(cp_model.LinearExpr.Sum(on_vars) * weight)
                for v in on_vars: self.ctx.obj_components["parallel"].append((v, weight))
                # Travel Malus
                travel_h_scaled = int((task.Travel_Time or 0) * self.ctx.scale)
                if travel_h_scaled > 0 and self.ctx.request.settings.allow_multiple_tasks_per_day:
                    weight = self.weights["TRAVEL_MALUS"]
                    terms.append(cp_model.LinearExpr.Sum(on_vars) * (travel_h_scaled * weight))
                    for v in on_vars: self.ctx.obj_components["travel"].append((v, travel_h_scaled * weight))

            # Frammentazione
            active_vars = [self.ctx.task_working_on_day[(t_idx, d)]
                           for d in range(self.ctx.horizon_days)
                           if (t_idx, d) in self.ctx.task_working_on_day]
            if active_vars:
                num_days = self.ctx.model.NewIntVar(0, self.ctx.horizon_days, f'ndays_{t_idx}')
                self.ctx.model.Add(num_days == cp_model.LinearExpr.Sum(active_vars))
                weight = self.weights["FRAGMENTATION_PENALTY"]
                terms.append(num_days * weight)
                self.ctx.obj_components["frag"].append((num_days, weight))
                is_frag = self.ctx.model.NewBoolVar(f'is_frag_{t_idx}')
                self.ctx.model.Add(num_days >= 4).OnlyEnforceIf(is_frag)
                self.ctx.model.Add(num_days <= 3).OnlyEnforceIf(is_frag.Not())
                self.ctx.business_kpis["n_frag"].append(is_frag)

    def _add_tier_5_underfill(self, terms):
        # 1. Definizione Terminal Days
        for t_idx in range(len(self.ctx.request.tasks)):
            for d in range(self.ctx.horizon_days):
                is_term = self.ctx.model.NewBoolVar(f'is_term_{t_idx}_{d}')
                if (t_idx, d) in self.ctx.task_working_on_day:
                    future = [self.ctx.task_working_on_day[(t_idx, d_prime)] for d_prime in range(d + 1, self.ctx.horizon_days) if (t_idx, d_prime) in self.ctx.task_working_on_day]
                    if not future: self.ctx.model.Add(is_term == self.ctx.task_working_on_day[(t_idx, d)])
                    else:
                        has_f = self.ctx.model.NewBoolVar(f'hf_{t_idx}_{d}')
                        self.ctx.model.AddMaxEquality(has_f, future)
                        self.ctx.model.AddMinEquality(is_term, [self.ctx.task_working_on_day[(t_idx, d)], has_f.Not()])
                else: self.ctx.model.Add(is_term == 0)
                self.ctx.is_terminal_day[(t_idx, d)] = is_term

        # 2. Calcolo Underfill
        h_max_scaled = int(self.ctx.request.settings.H_max * self.ctx.scale)
        n_max = self.ctx.request.settings.N_max
        all_term, all_nonterm = [], []
        for d in range(self.ctx.horizon_days):
            date_obj = self.ctx.start_date + datetime.timedelta(days=d)
            _, day_h_limit = self.ctx.get_daily_limits(date_obj, h_max_scaled, n_max)
            if day_h_limit == 0: continue
            for tech_idx in range(n_max):
                active_vars = [self.ctx.tech_task_assigned[(t_idx, tech_idx, d)] for t_idx in range(len(self.ctx.request.tasks)) if (t_idx, tech_idx, d) in self.ctx.tech_task_assigned]
                if not active_vars: continue
                is_active = self.ctx.model.NewBoolVar(f'tech_act_{tech_idx}_{d}')
                self.ctx.model.AddMaxEquality(is_active, active_vars)
                h_vars = [self.ctx.tech_task_hours[(t_idx, tech_idx, d)] for t_idx in range(len(self.ctx.request.tasks)) if (t_idx, tech_idx, d) in self.ctx.tech_task_hours]
                total_h = cp_model.LinearExpr.Sum(h_vars) if h_vars else 0
                underfill = self.ctx.model.NewIntVar(0, int(day_h_limit), f'under_{tech_idx}_{d}')
                self.ctx.model.Add(underfill == day_h_limit - total_h).OnlyEnforceIf(is_active)
                self.ctx.model.Add(underfill == 0).OnlyEnforceIf(is_active.Not())
                self.ctx.underfill_vars[(tech_idx, d)] = underfill
                
                term_tasks = []
                for t_idx in range(len(self.ctx.request.tasks)):
                    if (t_idx, tech_idx, d) in self.ctx.tech_task_assigned:
                        v = self.ctx.model.NewBoolVar(f'ta_{t_idx}_{tech_idx}_{d}')
                        self.ctx.model.AddMinEquality(v, [self.ctx.tech_task_assigned[(t_idx, tech_idx, d)], self.ctx.is_terminal_day[(t_idx, d)]])
                        term_tasks.append(v)
                has_term = self.ctx.model.NewBoolVar(f'ht_{tech_idx}_{d}')
                if term_tasks: self.ctx.model.AddMaxEquality(has_term, term_tasks)
                else: self.ctx.model.Add(has_term == 0)
                self.ctx.has_terminal_task_vars[(tech_idx, d)] = has_term
                
                tu = self.ctx.model.NewIntVar(0, int(day_h_limit), f'tu_{tech_idx}_{d}')
                ntu = self.ctx.model.NewIntVar(0, int(day_h_limit), f'ntu_{tech_idx}_{d}')
                self.ctx.model.Add(tu == underfill).OnlyEnforceIf(has_term)
                self.ctx.model.Add(tu == 0).OnlyEnforceIf(has_term.Not())
                self.ctx.model.Add(ntu == underfill).OnlyEnforceIf(has_term.Not())
                self.ctx.model.Add(ntu == 0).OnlyEnforceIf(has_term)
                self.ctx.terminal_underfill_vars[(tech_idx, d)] = tu
                self.ctx.nonterminal_underfill_vars[(tech_idx, d)] = ntu
                all_term.append(tu); all_nonterm.append(ntu)
                
                is_u = self.ctx.model.NewBoolVar(f'iu_{tech_idx}_{d}')
                self.ctx.model.Add(underfill >= 2 * self.ctx.scale + 1).OnlyEnforceIf(is_u)
                self.ctx.model.Add(underfill <= 2 * self.ctx.scale).OnlyEnforceIf(is_u.Not())
                self.ctx.business_kpis["n_under"].append(is_u)

        w_term, w_nonterm = _UNDERFILL_SOFT_PENALTY, _UNDERFILL_HARD_PENALTY
        if all_term:
            terms.append(cp_model.LinearExpr.Sum(all_term) * w_term)
            for v in all_term: self.ctx.obj_components["under_term"].append((v, w_term))
        if all_nonterm:
            terms.append(cp_model.LinearExpr.Sum(all_nonterm) * w_nonterm)
            for v in all_nonterm: self.ctx.obj_components["under_nonterm"].append((v, w_nonterm))

    def _apply_search_hints(self):
        for t_idx, task in enumerate(self.ctx.request.tasks):
            due_day = self._get_due_day_offset(task)
            if due_day is not None:
                self.ctx.model.AddHint(self.ctx.is_completed[t_idx], 1)
                for d in range(min(due_day + 1, self.ctx.horizon_days)):
                    if (t_idx, d) in self.ctx.task_working_on_day:
                        self.ctx.model.AddHint(self.ctx.task_working_on_day[(t_idx, d)], 1)

    def _get_due_day_offset(self, task: TaskInput) -> Optional[int]:
        if task.Due_Date:
            try:
                due_dt = datetime.datetime.fromisoformat(task.Due_Date.split('T')[0])
                return (due_dt - self.ctx.start_date).days
            except: pass
        return None
