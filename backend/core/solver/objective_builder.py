import datetime
from ortools.sat.python import cp_model
from core.logger import get_logger
from core.solver.context import SolverContext
import calendar


from models import SOLVER_SETTINGS_REGISTRY

logger = get_logger('OBJECTIVE')

class ObjectiveBuilder:
    """
    ObjectiveBuilder con 5 pilastri configurabili da settings:
      1. COMPLETION_BONUS & COMPACTION_PENALTY
      2. MULTI_BLOCK_PENALTY (LUT cubica precalcolata in ModelBuilder)
      3. HOURLY_BASE (Saturazione ore lavorate)
      4. WEEK_HOMOGENEITY_PENALTY & SECOND_MONTH_HOMOGENEITY_PENALTY
      5. WEIGHT_DELAY_PENALTY (Penalità ritardo pesata)
    """
    def __init__(self, ctx: SolverContext):
        self.ctx = ctx
        s = ctx.request.settings
        from models import SolverConstantsRegistry
        constants = SolverConstantsRegistry()
        self.SCALE_FACTOR = constants.SCALE_FACTOR
        
        def get_setting_val(obj, key, default):
            if isinstance(obj, dict):
                if key in obj:
                    return obj[key]
                alt = "weight_perfect_fit_bonus" if key == "weightperfectfitbonus" else ("weightperfectfitbonus" if key == "weight_perfect_fit_bonus" else key)
                return obj.get(alt, default)
            val = getattr(obj, key, None)
            if val is None and key == "weightperfectfitbonus":
                val = getattr(obj, "weight_perfect_fit_bonus", None)
            elif val is None and key == "weight_perfect_fit_bonus":
                val = getattr(obj, "weightperfectfitbonus", None)
            return val if val is not None else default

        self.weights = {
            "COMPLETION_BONUS":          self.scale_weight(get_setting_val(s, 'completion_bonus',           SOLVER_SETTINGS_REGISTRY['completion_bonus']['default'])),
            "HOURLY_BASE":               self.scale_weight(get_setting_val(s, 'hourly_base',                SOLVER_SETTINGS_REGISTRY['hourly_base']['default'])),
            "COMPACTION_PENALTY":        self.scale_weight(get_setting_val(s, 'compaction_penalty',         SOLVER_SETTINGS_REGISTRY['compaction_penalty']['default'])),
            "WEEK_HOMOGENEITY_PENALTY":  self.scale_weight(get_setting_val(s, 'weight_week_homogeneity_penalty', SOLVER_SETTINGS_REGISTRY['weight_week_homogeneity_penalty']['default'])),
            "WEIGHT_DELAY_PENALTY":      self.scale_weight(get_setting_val(s, 'weight_delay_penalty',       SOLVER_SETTINGS_REGISTRY['weight_delay_penalty']['default'])),
            "PERFECT_FIT_BONUS":         self.scale_weight(get_setting_val(s, 'weightperfectfitbonus',      SOLVER_SETTINGS_REGISTRY['weightperfectfitbonus']['default'])),
        }
        
        # Recupero mappa penalty_factors da settings (se non fornita usa fallback)
        pf = getattr(s, 'penalty_factors', None) or {}
        base_penalty_factor = pf.get("base_penalty_factor", 1.0)
        time_delay_multiplier = pf.get("time_delay_multiplier", constants.DELAY_PENALTY_DIVISOR)
        
        # Tracciamento nei metadati della risposta API/contesto
        self.ctx.applied_penalty_factors = {
            "base_penalty_factor": base_penalty_factor,
            "time_delay_multiplier": time_delay_multiplier
        }
        
        # Calibrazione dei pesi tramite SolverConstantsRegistry e penalty_factors
        self.weights["COMPLETION_BONUS"] = int(self.weights["COMPLETION_BONUS"] * constants.COMPLETION_BONUS_MULTIPLIER * base_penalty_factor)
        self.weights["HOURLY_BASE"] = int(self.weights["HOURLY_BASE"] * constants.HOURLY_BASE_MULTIPLIER * base_penalty_factor)
        
        # Riduzione soft della penalità di ritardo basata su time_delay_multiplier
        if self.weights["WEIGHT_DELAY_PENALTY"] < 0:
            divisor = time_delay_multiplier if time_delay_multiplier > 0 else 1.0
            reduced_delay = int((self.weights["WEIGHT_DELAY_PENALTY"] * base_penalty_factor) / divisor)
            self.weights["WEIGHT_DELAY_PENALTY"] = reduced_delay if reduced_delay != 0 else -1
            
        # Riduzione della penalità di compattamento
        if self.weights["COMPACTION_PENALTY"] < 0:
            reduced_comp = int((self.weights["COMPACTION_PENALTY"] * base_penalty_factor) / constants.COMPACTION_PENALTY_DIVISOR)
            self.weights["COMPACTION_PENALTY"] = reduced_comp if reduced_comp != 0 else -1
            
        self._check_guardrails()
    
    def scale_weight(self, val: float) -> int:
        if val == 0:
            return 0
        scaled = int(val / self.SCALE_FACTOR)
        if scaled == 0:
            return 1 if val > 0 else -1
        return scaled

    def _check_guardrails(self):
        if self.weights.get("PERFECT_FIT_BONUS", 0) > 0:
            logger.info("[OBJECTIVEPERFECTFITBONUSENABLED] Perfect fit bonus is active with weight: %d", self.weights["PERFECT_FIT_BONUS"])
        
        # Guardrail pesi
        assert self.weights["WEIGHT_DELAY_PENALTY"] <= 0, "La penalità di ritardo deve essere negativa o zero."
        max_possible_delay_cost = 30 * 4 * abs(self.weights["WEIGHT_DELAY_PENALTY"])
        min_completion_value = 4 * self.weights["COMPLETION_BONUS"]
        if max_possible_delay_cost >= min_completion_value:
            logger.warning("[OBJECTIVE_WEIGHT_GUARDRAIL] La penalità di ritardo è troppo elevata e potrebbe dominare il bonus di completamento.")
        else:
            logger.info("[OBJECTIVE_WEIGHT_GUARDRAIL_OK] Rapporto pesi completamento/ritardo sicuro.")

    def build(self):
        # In build(self), prima del loop principale
        start_date = self.ctx.start_date
        first_month_days = calendar.monthrange(start_date.year, start_date.month)[1]
        # 'first_month_days' è il numero di giorni nel primo mese. 
        # Assumendo che i giorni siano 0-indexed in workable_days, 
        # la soglia è semplicemente il numero di giorni del primo mese.
        bias = self.ctx.request.settings.front_loading_bias

        multi_block_penalty_raw = getattr(self.ctx.request.settings, 'weight_multi_block_penalty', SOLVER_SETTINGS_REGISTRY['weight_multi_block_penalty']['default'])
        
        print("\n" + "═"*60)
        print(" 🎯 CONFIGURAZIONE FUNZIONE OBIETTIVO (Raw vs Scaled)")
        print("═"*60)
        print(f"  - COMPLETION_BONUS:         Raw: {self.weights['COMPLETION_BONUS']*1000.0:10.0f} | Scaled: {self.weights['COMPLETION_BONUS']:10d}")
        print(f"  - MULTI_BLOCK_PENALTY:      Raw: {multi_block_penalty_raw:10.0f} | Scaled: {self.scale_weight(multi_block_penalty_raw):10d}")
        print(f"  - HOURLY_BASE:              Raw: {self.weights['HOURLY_BASE']*1000.0:10.0f} | Scaled: {self.weights['HOURLY_BASE']:10d}")
        print(f"  - WEEK_HOMOGENEITY_PENALTY:  Raw: {self.weights['WEEK_HOMOGENEITY_PENALTY']*1000.0:10.0f} | Scaled: {self.weights['WEEK_HOMOGENEITY_PENALTY']:10d}")
        print(f"  - WEIGHT_DELAY_PENALTY:      Raw: {self.weights['WEIGHT_DELAY_PENALTY']*1000.0:10.0f} | Scaled: {self.weights['WEIGHT_DELAY_PENALTY']:10d}")
        print(f"  - PERFECT_FIT_BONUS:         Raw: {self.weights['PERFECT_FIT_BONUS']*1000.0:10.0f} | Scaled: {self.weights['PERFECT_FIT_BONUS']:10d}")
        print(f"  - COMPACTION_PENALTY:       Raw: {self.weights['COMPACTION_PENALTY']*1000.0:10.0f} | Scaled: {self.weights['COMPACTION_PENALTY']:10d}")
        print(f"  - Front Loading Bias:       {bias:.2f}x")
        print("═"*60 + "\n", flush=True)

        logger.info(
            "[OBJECTIVE] Costruzione completata con i seguenti pesi:\n"
            f"  - COMPLETION_BONUS:         {self.weights['COMPLETION_BONUS']}\n"
            f"  - COMPACTION_PENALTY:       {self.weights['COMPACTION_PENALTY']}\n"
            f"  - MULTI_BLOCK_PENALTY:      {self.scale_weight(multi_block_penalty_raw)}\n"
            f"  - HOURLY_BASE:              {self.weights['HOURLY_BASE']}\n"
            f"  - WEEK_HOMOGENEITY_PENALTY: {self.weights['WEEK_HOMOGENEITY_PENALTY']}\n"
            f"  - WEIGHT_DELAY_PENALTY:     {self.weights['WEIGHT_DELAY_PENALTY']}"
        )

        terms = []
        self.ctx.objective_terms = {
            "obj_completion": [],
            "obj_compaction": [],
            "obj_delay": [],
            "obj_perfect_fit": [],
            "obj_preferred_start": [],
            "obj_multiblock": [],
            "obj_hourly_base": [],
            "obj_homogeneity_w": [],
            "obj_homogeneity_sm": [],
            "obj_split_gap": []
        }

        # 1. COMPLETION_BONUS & COMPACTION
        # ─────────────────────────────────────────────
        h_max = self.ctx.request.settings.H_max
        for t_idx, task in enumerate(self.ctx.request.tasks):
            is_completed = self.ctx.is_completed[t_idx]

            # Risoluzione del vettore dei tecnici (identica a ModelBuilder per SSOT)
            if task.custom_vector is not None:
                valid_vector = [x for x in task.custom_vector if x > 0]
                vector = valid_vector if valid_vector else [1]
            else:
                profile = self.ctx.task_profiles_v2[task.ID_Task]
                cap = task.get_cap_tecnici(h_max)
                if cap <= 0:
                    cap = 1
                vector = [cap] * profile.days_pieni
                if profile.has_residuo:
                    vector.append(profile.tecnici_residuo)
            
            task_size = sum(vector)
            bonus_con_taglia = self.weights["COMPLETION_BONUS"] * task_size
            
            terms.append(is_completed * bonus_con_taglia)
            self.ctx.objective_terms["obj_completion"].append(is_completed * bonus_con_taglia)
            
            end_cal = self.ctx.end_cal_vars.get(t_idx)
            if end_cal is not None:
                terms.append(end_cal * self.weights["COMPACTION_PENALTY"])
                self.ctx.objective_terms["obj_compaction"].append(end_cal * self.weights["COMPACTION_PENALTY"])
                
                # Penalità lineare di ritardo pesata per taglia cantiere
                if task.due_cal_idx is not None:
                    delay_var = self.ctx.model.NewIntVar(0, self.ctx.horizon_days, f'delay_{t_idx}')
                    self.ctx.model.Add(delay_var >= end_cal - task.due_cal_idx)
                    self.ctx.model.Add(delay_var >= 0)
                    
                    size_weight = task.size_weight_j if task.size_weight_j is not None else float(task_size)
                    applied_weight = int(size_weight * self.weights["WEIGHT_DELAY_PENALTY"])
                    
                    logger.debug(
                        f"[WEIGHTED-DELAY] task={task.ID_Task} delayVar=delay_{t_idx} "
                        f"sizeWeight={size_weight} appliedWeight={applied_weight}"
                    )
                    terms.append(delay_var * applied_weight)
                    self.ctx.objective_terms["obj_delay"].append(delay_var * applied_weight)

            # --- Perfect Fit Bonus ---
            if self.weights["PERFECT_FIT_BONUS"] > 0:
                D = self.ctx.task_durations.get(t_idx, 0)
                perfect_fit_bool = self.ctx.model.NewBoolVar(f'perfect_fit_{t_idx}')
                
                if D > 0:
                    start_cal = self.ctx.start_cal_vars[t_idx]
                    end_cal = self.ctx.end_cal_vars[t_idx]
                    
                    span_cal = self.ctx.model.NewIntVar(0, self.ctx.horizon_days, f'span_cal_{t_idx}')
                    self.ctx.model.Add(span_cal == end_cal - start_cal)
                    
                    is_exact_duration = self.ctx.model.NewBoolVar(f'is_exact_{t_idx}')
                    self.ctx.model.Add(span_cal == D).OnlyEnforceIf(is_exact_duration)
                    self.ctx.model.Add(span_cal != D).OnlyEnforceIf(is_exact_duration.Not())

                    self.ctx.model.Add(perfect_fit_bool == 1).OnlyEnforceIf([is_completed, is_exact_duration])
                    self.ctx.model.Add(perfect_fit_bool == 0).OnlyEnforceIf(is_completed.Not())
                    self.ctx.model.Add(perfect_fit_bool == 0).OnlyEnforceIf(is_exact_duration.Not())
                else:
                    self.ctx.model.Add(perfect_fit_bool == is_completed)
                
                terms.append(perfect_fit_bool * self.weights["PERFECT_FIT_BONUS"])
                self.ctx.objective_terms["obj_perfect_fit"].append(perfect_fit_bool * self.weights["PERFECT_FIT_BONUS"])
                self.ctx.perfect_fit_vars[t_idx] = perfect_fit_bool
                logger.debug("[OBJECTIVEPERFECTFITCHECK] task=%s eligible=1", task.ID_Task)
            else:
                logger.debug("[OBJECTIVEPERFECTFITCHECK] task=%s eligible=0", task.ID_Task)

            # --- Preferred Start Date Penalty (Soft constraint when IsFixed is false) ---
            start_cal = self.ctx.start_cal_vars.get(t_idx)
            if not task.IsFixed and task.fixed_cal_idx is not None and start_cal is not None:
                deviation = self.ctx.model.NewIntVar(0, self.ctx.horizon_days, f'pref_start_dev_{t_idx}')
                self.ctx.model.Add(deviation >= start_cal - task.fixed_cal_idx).OnlyEnforceIf(is_completed)
                self.ctx.model.Add(deviation >= task.fixed_cal_idx - start_cal).OnlyEnforceIf(is_completed)
                self.ctx.model.Add(deviation == 0).OnlyEnforceIf(is_completed.Not())
                
                pref_start_penalty = -self.scale_weight(getattr(self.ctx.request.settings, 'time_penalty_weight', SOLVER_SETTINGS_REGISTRY['time_penalty_weight']['default']))
                terms.append(deviation * pref_start_penalty)
                self.ctx.objective_terms["obj_preferred_start"].append(deviation * pref_start_penalty)

        # ─────────────────────────────────────────────
        # 2. MULTI_BLOCK_PENALTY
        # ─────────────────────────────────────────────
        for t_idx, bp_var in self.ctx.block_penalty_vars.items():
            if not isinstance(bp_var, int):
                terms.append(bp_var)
                self.ctx.objective_terms["obj_multiblock"].append(bp_var)

        # ─────────────────────────────────────────────
        # 3. HOURLY_BASE (Saturazione)
        # ─────────────────────────────────────────────
        hourly_base_weight = self.weights["HOURLY_BASE"]
        for (t_idx, d), hrs_var in self.ctx.task_daily_hours.items():
            if not isinstance(hrs_var, int):
                is_in_first_month = (d < first_month_days)
                multiplier = bias if is_in_first_month else 1.0
                terms.append(hrs_var * int(hourly_base_weight * multiplier))
                self.ctx.objective_terms["obj_hourly_base"].append(hrs_var * int(hourly_base_weight * multiplier))

        # ─────────────────────────────────────────────
        # 4. WEEK_HOMOGENEITY_PENALTY (Deviazione taglie)
        # ─────────────────────────────────────────────
        week_score_vars = getattr(self.ctx, 'week_score_vars', [])
        N = len(week_score_vars)
        if N >= 2:
            # Calcolo di sum_sizes a fini di logging coerente
            task_sizes = []
            for task in self.ctx.request.tasks:
                profile = self.ctx.task_profiles_v2[task.ID_Task]
                cap = task.get_cap_tecnici(h_max)
                if cap <= 0: cap = 1
                vector = [cap] * profile.days_pieni
                if profile.has_residuo:
                    vector.append(profile.tecnici_residuo)
                task_sizes.append(sum(vector))
            sum_sizes = sum(task_sizes)
            mean_size_val = sum_sizes / max(1, len(self.ctx.request.tasks))

            max_possible_deviation = getattr(self.ctx, 'max_homogeneity_deviation', 1)
            abs_devs = []
            for w_idx, w_var in enumerate(week_score_vars):
                abs_wdiff = self.ctx.model.NewIntVar(0, max_possible_deviation, f'abs_wdiff_{w_idx}')
                self.ctx.model.Add(abs_wdiff >= w_var)
                self.ctx.model.Add(abs_wdiff >= -w_var)
                abs_devs.append(abs_wdiff)
                
                # Log M1 convertito in debug per ridurre l'I/O ad alta frequenza
                logger.debug(
                    f"[HOMOGENEITY-M1] week={w_idx} activeTasks={len(self.ctx.request.tasks)} "
                    f"meanSize={mean_size_val:.2f} penaltyTerm={self.weights['WEEK_HOMOGENEITY_PENALTY']}"
                )

            terms.append(cp_model.LinearExpr.Sum(abs_devs) * self.weights["WEEK_HOMOGENEITY_PENALTY"])
            self.ctx.objective_terms["obj_homogeneity_w"].append(cp_model.LinearExpr.Sum(abs_devs) * self.weights["WEEK_HOMOGENEITY_PENALTY"])

        # ─────────────────────────────────────────────
        # 5. SECOND_MONTH_HOMOGENEITY_PENALTY (Mensile Aggregato)
        # ─────────────────────────────────────────────
        start_date = self.ctx.start_date
        first_month_days = calendar.monthrange(start_date.year, start_date.month)[1]
        second_month_days = [d for d in self.ctx.workable_days if d >= first_month_days]
        second_month_mean_ref = getattr(self.ctx, 'second_month_mean_size', 0.0)

        if second_month_mean_ref > 0.0 and second_month_days:
            second_month_active_vars = []
            second_month_diffs = []
            for t_idx, task in enumerate(self.ctx.request.tasks):
                work_bools = [
                    self.ctx.task_working_on_day[(t_idx, d)]
                    for d in second_month_days
                    if (t_idx, d) in self.ctx.task_working_on_day
                    and not isinstance(self.ctx.task_working_on_day[(t_idx, d)], int)
                ]
                if not work_bools:
                    continue

                # Calcolo taglia task
                profile = self.ctx.task_profiles_v2[task.ID_Task]
                cap = task.get_cap_tecnici(h_max)
                if cap <= 0: cap = 1
                vector = [cap] * profile.days_pieni
                if profile.has_residuo:
                    vector.append(profile.tecnici_residuo)
                task_size = sum(vector)

                diff_val = int(round((task_size - second_month_mean_ref) * 100))
                active = self.ctx.model.NewBoolVar(f'sm_act_{t_idx}')
                self.ctx.model.AddMaxEquality(active, work_bools)
                second_month_active_vars.append(active)
                second_month_diffs.append(diff_val)

            if second_month_active_vars:
                max_dev_sm = sum(abs(v) for v in second_month_diffs)
                if max_dev_sm > 0:
                    sm_score = self.ctx.model.NewIntVar(-max_dev_sm, max_dev_sm, 'sm_score')
                    self.ctx.model.Add(
                        sm_score == cp_model.LinearExpr.Sum(
                            [active * diff for active, diff in zip(second_month_active_vars, second_month_diffs)]
                        )
                    )

                    abs_sm_score = self.ctx.model.NewIntVar(0, max_dev_sm, 'abs_sm_score')
                    self.ctx.model.Add(abs_sm_score >= sm_score)
                    self.ctx.model.Add(abs_sm_score >= -sm_score)

                    sm_weight = self.weights["WEEK_HOMOGENEITY_PENALTY"] // 4
                    m1_max = len(week_score_vars) * max_possible_deviation * abs(self.weights["WEEK_HOMOGENEITY_PENALTY"])
                    m2_max = max_dev_sm * abs(sm_weight)
                    
                    ratio = m2_max / m1_max if m1_max > 0 else 0.0
                    status = "OK"
                    
                    # Guardrail 1: M2 non deve dominare M1
                    if ratio > 0.5 and sm_weight != 0:
                        adjusted_sm_weight = int(sm_weight * (0.4 / ratio))
                        if adjusted_sm_weight == 0:
                            adjusted_sm_weight = -1 if sm_weight < 0 else 1
                        logger.warning(
                            f"[HOMOGENEITY-GUARDRAIL] M2 max contribution ({m2_max}) dominates M1 ({m1_max}). "
                            f"Scaling sm_weight from {sm_weight} to {adjusted_sm_weight}."
                        )
                        sm_weight = adjusted_sm_weight
                        m2_max = max_dev_sm * abs(sm_weight)
                        ratio = m2_max / m1_max if m1_max > 0 else 0.0
                        status = "WARNING"
                        
                    # Guardrail 2: Omogeneità complessiva non deve superare il completion bonus
                    total_max_homogeneity = m1_max + m2_max
                    total_completion_bonus = sum_sizes * self.weights["COMPLETION_BONUS"]
                    if total_max_homogeneity >= total_completion_bonus:
                        logger.warning(
                            f"[HOMOGENEITY-GUARDRAIL] Total homogeneity penalty ({total_max_homogeneity}) "
                            f"exceeds completion bonus ({total_completion_bonus})."
                        )
                        status = "WARNING"
                        
                    logger.debug(
                        f"[HOMOGENEITY-GUARDRAIL] m1Contribution={m1_max} m2Contribution={m2_max} "
                        f"ratio={ratio:.2f} status={status}"
                    )
                    
                    terms.append(abs_sm_score * sm_weight)
                    self.ctx.objective_terms["obj_homogeneity_sm"].append(abs_sm_score * sm_weight)

                    logger.debug(
                        f"[HOMOGENEITY-M2] residualTasks={len(second_month_active_vars)} "
                        f"monthlyMeanRef={second_month_mean_ref:.2f} penaltyTerm={sm_weight}"
                    )
                else:
                    logger.debug(f"[HOMOGENEITY-M2] residualTasks=0 monthlyMeanRef={second_month_mean_ref:.2f} penaltyTerm=0")
                    logger.debug("[HOMOGENEITY-GUARDRAIL] m1Contribution=0 m2Contribution=0 ratio=0.00 status=OK")
            else:
                logger.debug(f"[HOMOGENEITY-M2] residualTasks=0 monthlyMeanRef={second_month_mean_ref:.2f} penaltyTerm=0")
                logger.debug("[HOMOGENEITY-GUARDRAIL] m1Contribution=0 m2Contribution=0 ratio=0.00 status=OK")
        else:
            logger.debug(f"[HOMOGENEITY-M2] residualTasks=0 monthlyMeanRef={second_month_mean_ref:.2f} penaltyTerm=0")
            logger.debug("[HOMOGENEITY-GUARDRAIL] m1Contribution=0 m2Contribution=0 ratio=0.00 status=OK")

        # ─────────────────────────────────────────────
        # 6. SPLIT_GAP_PENALTY
        # ─────────────────────────────────────────────
        split_gap_weight = self.scale_weight(getattr(self.ctx.request.settings, 'weight_multi_block_penalty', SOLVER_SETTINGS_REGISTRY['weight_multi_block_penalty']['default']))
        split_gaps = getattr(self.ctx, 'split_gaps', {})
        for base, gap_var in split_gaps.items():
            if not isinstance(gap_var, int):
                terms.append(gap_var * split_gap_weight)
                self.ctx.objective_terms["obj_split_gap"].append(gap_var * split_gap_weight)
                logger.debug(f"[SPLIT-GAP-PENALTY] base={base} penalty={split_gap_weight}")

        self.ctx.w_end_vars = self.ctx.workable_end_vars
        self.ctx.original_objective = -cp_model.LinearExpr.Sum(terms)
        self.ctx.model.Minimize(self.ctx.original_objective + cp_model.LinearExpr.Sum([self.ctx.w_end_vars[t] * 10 for t in range(len(self.ctx.request.tasks))]))
        logger.info("[OBJECTIVE] Obiettivo impostato.")

