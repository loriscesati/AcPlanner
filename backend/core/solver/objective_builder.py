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
    @staticmethod
    def _get_setting_val(obj, key, default):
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

    def __init__(self, ctx: SolverContext):
        self.ctx = ctx
        s = ctx.request.settings
        from models import SolverConstantsRegistry
        constants = SolverConstantsRegistry
        self.SCALE_FACTOR = constants.SCALE_FACTOR

        self.weights = {
            "COMPLETION_BONUS":          self.scale_weight(self._get_setting_val(s, 'completion_bonus',           SOLVER_SETTINGS_REGISTRY['completion_bonus']['default'])),
            "HOURLY_BASE":               self.scale_weight(self._get_setting_val(s, 'hourly_base',                SOLVER_SETTINGS_REGISTRY['hourly_base']['default'])),
            "WEEK_HOMOGENEITY_PENALTY":  self.scale_weight(self._get_setting_val(s, 'weight_week_homogeneity_penalty', SOLVER_SETTINGS_REGISTRY['weight_week_homogeneity_penalty']['default'])),
            "WEIGHT_DELAY_PENALTY":      self.scale_weight(self._get_setting_val(s, 'weight_delay_penalty',       SOLVER_SETTINGS_REGISTRY['weight_delay_penalty']['default'])),
            "PERFECT_FIT_BONUS":         self.scale_weight(self._get_setting_val(s, 'weightperfectfitbonus',      SOLVER_SETTINGS_REGISTRY['weightperfectfitbonus']['default'])),
            "MULTI_BLOCK_PENALTY":       self.scale_weight(self._get_setting_val(s, 'weight_multi_block_penalty', SOLVER_SETTINGS_REGISTRY['weight_multi_block_penalty']['default'])),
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
        
        # Calibrazione pesi
        self.weights["COMPLETION_BONUS"] = int(self.weights["COMPLETION_BONUS"] * constants.COMPLETION_BONUS_MULTIPLIER * base_penalty_factor)
        self.weights["HOURLY_BASE"] = int(self.weights["HOURLY_BASE"] * constants.HOURLY_BASE_MULTIPLIER * base_penalty_factor)
        
        if self.weights["WEIGHT_DELAY_PENALTY"] < 0:
            divisor = time_delay_multiplier if time_delay_multiplier > 0 else 1.0
            reduced_delay = int((self.weights["WEIGHT_DELAY_PENALTY"] * base_penalty_factor) / divisor)
            self.weights["WEIGHT_DELAY_PENALTY"] = reduced_delay if reduced_delay != 0 else -1
            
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
        
        assert self.weights["WEIGHT_DELAY_PENALTY"] <= 0, "La penalità di ritardo deve essere negativa o zero."

    def build(self):
        from models import SolverConstantsRegistry
        constants = SolverConstantsRegistry
        s = self.ctx.request.settings
        start_date = self.ctx.start_date
        first_month_days = calendar.monthrange(start_date.year, start_date.month)[1]
        bias = s.front_loading_bias

        multi_block_penalty_raw = self._get_setting_val(s, 'weight_multi_block_penalty', SOLVER_SETTINGS_REGISTRY['weight_multi_block_penalty']['default'])
        
        print("\n" + "="*60)
        print(" [OBJECTIVE] CONFIGURAZIONE FUNZIONE OBIETTIVO (Raw vs Scaled)")
        print("="*60)
        print(f"  - COMPLETION_BONUS:         Raw: {self.weights['COMPLETION_BONUS']*1000.0:10.0f} | Scaled: {self.weights['COMPLETION_BONUS']:10d}")
        print(f"  - MULTI_BLOCK_PENALTY:      Raw: {multi_block_penalty_raw:10.0f} | Scaled: {self.scale_weight(multi_block_penalty_raw):10d}")
        print(f"  - HOURLY_BASE:              Raw: {self.weights['HOURLY_BASE']*1000.0:10.0f} | Scaled: {self.weights['HOURLY_BASE']:10d}")
        print(f"  - WEEK_HOMOGENEITY_PENALTY:  Raw: {self.weights['WEEK_HOMOGENEITY_PENALTY']*1000.0:10.0f} | Scaled: {self.weights['WEEK_HOMOGENEITY_PENALTY']:10d}")
        print(f"  - WEIGHT_DELAY_PENALTY:      Raw: {self.weights['WEIGHT_DELAY_PENALTY']*1000.0:10.0f} | Scaled: {self.weights['WEIGHT_DELAY_PENALTY']:10d}")
        print(f"  - PERFECT_FIT_BONUS:         Raw: {self.weights['PERFECT_FIT_BONUS']*1000.0:10.0f} | Scaled: {self.weights['PERFECT_FIT_BONUS']:10d}")
        print(f"  - Front Loading Bias:       {bias:.2f}x")
        print("="*60 + "\n", flush=True)

        logger.info(
            "[OBJECTIVE] Costruzione completata:\n"
            f"  - COMPLETION_BONUS:         {self.weights['COMPLETION_BONUS']}\n"
            f"  - MULTI_BLOCK_PENALTY(base): {self.scale_weight(multi_block_penalty_raw)}\n"
            f"  - HOURLY_BASE:              {self.weights['HOURLY_BASE']}\n"
            f"  - WEEK_HOMOGENEITY_PENALTY: {self.weights['WEEK_HOMOGENEITY_PENALTY']}\n"
            f"  - WEIGHT_DELAY_PENALTY:     {self.weights['WEIGHT_DELAY_PENALTY']}"
        )

        self.ctx.task_multi_block_weights = {}
        self.ctx.task_gap_day_weights = {}

        terms = []
        self.ctx.objective_terms = {
            "obj_completion": [],
            "obj_compaction": [],
            "obj_delay": [],
            "obj_perfect_fit": [],
            "obj_preferred_start": [],
            "obj_multiblock": [],
            "obj_cross_month_split": [],
            "obj_hourly_base": [],
            "obj_homogeneity_w": [],
            "obj_homogeneity_sm": [],
            "obj_split_gap": []
        }

        # 1. COMPLETION_BONUS & DELAY
        # ─────────────────────────────────────────────
        h_max = self.ctx.request.settings.H_max
        if not hasattr(self.ctx, 'w_starts'):
            self.ctx.w_starts = self.ctx.start_cal_vars

        for t_idx, task in enumerate(self.ctx.request.tasks):
            is_completed = self.ctx.is_completed[t_idx]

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
            
            # Calcolo penalità dinamica di frammentazione (es. 40% del bonus di completamento)
            # per evitare che il solutore frammenti sempre per convenienza
            base_mbp = self.weights["MULTI_BLOCK_PENALTY"]
            if base_mbp < 0:
                dynamic_mbp = int(bonus_con_taglia * -0.40)
                # Sceglie la penalità più severa tra quella calcolata e quella di base
                # e la blocca a -2.000.000.000 per evitare overflow a 32-bit.
                dynamic_mbp = max(min(dynamic_mbp, base_mbp), -2000000000)
            else:
                dynamic_mbp = base_mbp
            
            self.ctx.task_multi_block_weights[t_idx] = dynamic_mbp
            self.ctx.task_gap_day_weights[t_idx] = dynamic_mbp // 5

            if t_idx in self.ctx.active_A2_vars:
                active_A2_var = self.ctx.active_A2_vars[t_idx]
                terms.append(active_A2_var * dynamic_mbp)
                self.ctx.objective_terms["obj_multiblock"].append(active_A2_var * dynamic_mbp)
            
            # Decadimento Temporale: da 1.5x (inizio Mese 1) a 1.0x (fine Mese 2) basato sulla data di FINE effettiva (w_end)
            w_end = self.ctx.workable_end_vars[t_idx]
            bonus_max = int(bonus_con_taglia * bias)
            decay_per_day = int((bonus_con_taglia * (bias - 1.0)) / max(1, self.ctx.horizon_days))

            terms.append(is_completed * bonus_max)
            terms.append(w_end * (-decay_per_day))
            self.ctx.objective_terms["obj_completion"].append(is_completed * bonus_max - w_end * decay_per_day)
            
            pt = self.ctx.get_processed_task(task)
            end_cal = self.ctx.end_cal_vars.get(t_idx)
            if end_cal is None:
                raise ValueError(f"[MODEL-BUILD-NULL-OPERAND] task={task.ID_Task} field=end_cal is None")
            
            if pt.due_cal_idx is not None:
                due_val = pt.due_cal_idx
                delay_var = self.ctx.model.NewIntVar(0, self.ctx.horizon_days, f'delay_{t_idx}')
                self.ctx.model.Add(delay_var >= end_cal - due_val)
                self.ctx.model.Add(delay_var >= 0)
                
                size_weight = pt.size_weight_j if pt.size_weight_j is not None else float(task_size)
                applied_weight = int(size_weight * self.weights["WEIGHT_DELAY_PENALTY"])
                
                terms.append(delay_var * applied_weight)
                self.ctx.objective_terms["obj_delay"].append(delay_var * applied_weight)

            # --- Preferred Start Penalty ---
            if not task.IsFixed and pt.preferred_cal_idx is not None:
                pref_dev = self.ctx.model.NewIntVar(0, self.ctx.horizon_days, f'pref_dev_{t_idx}')
                self.ctx.model.AddAbsEquality(pref_dev, self.ctx.w_starts[t_idx] - pt.preferred_cal_idx)
                raw_delay_weight = self._get_setting_val(
                    s, 'weight_delay_penalty', SOLVER_SETTINGS_REGISTRY['weight_delay_penalty']['default']
                )
                pref_weight = abs(self.scale_weight(raw_delay_weight))
                if pref_weight == 0:
                    pref_weight = abs(self.weights.get("WEIGHT_DELAY_PENALTY", 1))
                pen = pref_weight * pref_dev
                terms.append(-pen)
                self.ctx.objective_terms["obj_preferred_start"].append(-pen)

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

            # --- Cross-Month Split Penalty ---
            cms_var = getattr(self.ctx, 'cross_month_split_vars', {}).get(t_idx)
            if cms_var is not None:
                heavy_cross_penalty = int(bonus_con_taglia * constants.CROSS_MONTH_SPLIT_PENALTY_MULTIPLIER)
                terms.append(cms_var * (-heavy_cross_penalty))
                self.ctx.objective_terms["obj_cross_month_split"].append(cms_var * (-heavy_cross_penalty))

                gap_var = getattr(self.ctx, 'gap_duration_vars', {}).get(t_idx)
                if gap_var is not None and not isinstance(gap_var, int):
                    cms_gap = self.ctx.model.NewIntVar(0, self.ctx.horizon_days * constants.CROSS_MONTH_GAP_PENALTY_WEIGHT, f'cms_gap_{t_idx}')
                    self.ctx.model.Add(cms_gap == gap_var * constants.CROSS_MONTH_GAP_PENALTY_WEIGHT).OnlyEnforceIf(cms_var)
                    self.ctx.model.Add(cms_gap == 0).OnlyEnforceIf(cms_var.Not())
                    terms.append(-cms_gap)
                    self.ctx.objective_terms["obj_cross_month_split"].append(-cms_gap)

        # ─────────────────────────────────────────────
        # 2. MULTI_BLOCK_PENALTY & GAP DURATION
        # ─────────────────────────────────────────────
        for t_idx, bp_var in self.ctx.block_penalty_vars.items():
            if not isinstance(bp_var, int):
                multi_block_weight = self.ctx.task_multi_block_weights.get(t_idx, self.weights["MULTI_BLOCK_PENALTY"])
                terms.append(bp_var * multi_block_weight)
                self.ctx.objective_terms["obj_multiblock"].append(bp_var * multi_block_weight)
        
        gap_duration_vars = getattr(self.ctx, 'gap_duration_vars', {})
        for t_idx, gap_var in gap_duration_vars.items():
            if not isinstance(gap_var, int):
                gap_day_weight = self.ctx.task_gap_day_weights.get(t_idx, self.weights["MULTI_BLOCK_PENALTY"] // 5)
                terms.append(gap_var * gap_day_weight)
                self.ctx.objective_terms["obj_multiblock"].append(gap_var * gap_day_weight)

        # Penalità Quadratica sui Giorni Lavorativi di Buco (Opzione 3B)
        quad_gap_weight = getattr(constants, 'QUADRATIC_GAP_PENALTY_WEIGHT', 5000)
        quad_gap_vars = getattr(self.ctx, 'quad_gap_vars', {})
        for t_idx, qg_var in quad_gap_vars.items():
            if not isinstance(qg_var, int):
                terms.append(qg_var * (-quad_gap_weight))
                self.ctx.objective_terms["obj_multiblock"].append(qg_var * (-quad_gap_weight))

        # Super-Penalità Esponenziale Globale (Modello 1: -|(N^tot)^M| espresso con valore assoluto negativo e cap anti-overflow)
        global_exp_mult = getattr(self.ctx, 'global_exp_mult_var', None)
        if global_exp_mult is not None:
            all_qg_vars = [v for v in quad_gap_vars.values() if not isinstance(v, int)]
            if all_qg_vars:
                total_quad_gap = self.ctx.model.NewIntVar(0, 100000000, 'total_quad_gap')
                self.ctx.model.Add(total_quad_gap == cp_model.LinearExpr.Sum(all_qg_vars))
                global_exp_penalty = self.ctx.model.NewIntVar(0, 2000000000, 'global_exp_penalty')
                self.ctx.model.AddMultiplicationEquality(global_exp_penalty, [global_exp_mult, total_quad_gap])
                # Garantito Valore Assoluto Negativo (-|penalità|)
                terms.append(global_exp_penalty * (-quad_gap_weight))
                self.ctx.objective_terms["obj_multiblock"].append(global_exp_penalty * (-quad_gap_weight))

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
        split_gap_weight = self.scale_weight(self._get_setting_val(s, 'weight_multi_block_penalty', SOLVER_SETTINGS_REGISTRY['weight_multi_block_penalty']['default']))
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

        # Sanity Check: coerenza termine obj_preferred_start
        expected_pref_count = sum(
            1 for task in self.ctx.request.tasks
            if not task.IsFixed and self.ctx.get_processed_task(task).preferred_cal_idx is not None
        )
        assert len(self.ctx.objective_terms["obj_preferred_start"]) == expected_pref_count, (
            f"[SANITY-CHECK] len(obj_preferred_start)={len(self.ctx.objective_terms['obj_preferred_start'])} != expected={expected_pref_count}"
        )

