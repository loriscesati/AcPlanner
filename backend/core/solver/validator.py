import datetime
import logging
from typing import List, Dict, Any
from models import OptimizationRequest, SolverConstantsRegistry
from core.solver.context import SolverContext
from core.solver.trasferta_validator import validate_trasferta_task

logger = logging.getLogger(__name__)

def validate_tasks(tasks, settings_obj, scale):
    ORTOOLS_MAX_INT = 2_000_000_000
    for task in tasks:
        wj_scaled = int(task.W_j * scale)
        if wj_scaled > ORTOOLS_MAX_INT: return False
    return True

class SolverValidator:
    def __init__(self, ctx: SolverContext):
        self.ctx = ctx

    def run_precheck_validation(self) -> List[str]:
        """
        Esegue controlli deterministici trasversali prima di invocare il solver.
        Distingue esplicitamente la semantica di avvio obbligatorio (fixed_start) dalla fine dei lavori.
        L'avvio fissa la data di inizio del cantiere, che prosegue nei successivi giorni lavorativi
        dell'orizzonte (anche a cavallo tra il primo ed il secondo mese).
        """
        errors = []
        tasks = self.ctx.request.tasks
        start_date = self.ctx.start_date
        horizon_days = self.ctx.horizon_days
        end_date = start_date + datetime.timedelta(days=horizon_days)
        h_max = self.ctx.request.settings.H_max
        n_max = self.ctx.request.settings.N_max
        n_vans = self.ctx.request.settings.N_vans
        h_max_scaled = int(h_max * self.ctx.scale)

        fleet_ratio = SolverConstantsRegistry.CONST_FLEET_RATIO_DEFAULT

        if hasattr(self.ctx, 'precheck_errors') and self.ctx.precheck_errors:
            errors.extend(self.ctx.precheck_errors)

        # 1. Deadline precedente a data inizio/fissa (solo per vincoli hard)
        for t in tasks:
            pt = self.ctx.get_processed_task(t)
            is_hard_due = getattr(t, 'is_hard_deadline', False) or getattr(t, 'IsHardDeadline', False)
            if t.IsFixed and is_hard_due and t.Due_Date and t.StartDate_User_j:
                try:
                    due_dt = datetime.datetime.strptime(t.Due_Date.split('T')[0], "%Y-%m-%d").date()
                    start_dt = datetime.datetime.strptime(t.StartDate_User_j.split('T')[0], "%Y-%m-%d").date()
                    if due_dt < start_dt:
                        errors.append(
                            f"PRECHECK_INVALID [fixed_start]: Task {t.ID_Task}: "
                            f"deadline hard ({t.Due_Date.split('T')[0]}) precede la data di avvio obbligatorio ({t.StartDate_User_j.split('T')[0]})."
                        )
                except Exception as ex:
                    logger.error(f"[VALIDATOR-DATE-ERROR] task={t.ID_Task} Due_Date={t.Due_Date} StartDate={t.StartDate_User_j} error={ex}")

        # 2. Controllo capacità e giorni lavorativi disponibili dall'avvio fino a fine orizzonte/deadline
        for t in tasks:
            pt = self.ctx.get_processed_task(t)
            is_fixed_hard = t.IsFixed and pt.fixed_cal_idx is not None
            start_idx = pt.fixed_cal_idx if is_fixed_hard else 0
            
            is_hard_due = getattr(t, 'is_hard_deadline', False) or getattr(t, 'IsHardDeadline', False)
            due_idx = pt.due_cal_idx if (is_hard_due and pt.due_cal_idx is not None) else (horizon_days - 1)
            
            workable_in_window = [d for d in self.ctx.workable_days if start_idx <= d <= due_idx]
            
            if is_fixed_hard:
                req_vec = self._get_task_workforce_vector(t, h_max)
                req_days = len(req_vec)
                max_dev = t.Max_Deviation_j or 0
                min_start_idx = max(0, pt.fixed_cal_idx - max_dev)
                
                # I giorni lavorativi utili sono calcolati DALL'AVVIO FINO ALLA FINE DELL'ORIZZONTE (o deadline hard)
                workable_from_start = [d for d in self.ctx.workable_days if min_start_idx <= d <= due_idx]
                if len(workable_from_start) < req_days:
                    start_str = t.StartDate_User_j.split('T')[0] if t.StartDate_User_j else str(start_idx)
                    horizon_end_str = (start_date + datetime.timedelta(days=due_idx)).strftime('%Y-%m-%d')
                    deadline_info = f" (deadline hard: {t.Due_Date.split('T')[0]})" if (is_hard_due and t.Due_Date) else ""
                    errors.append(
                        f"PRECHECK_INVALID [fixed_start]: Task {t.ID_Task}: "
                        f"avvio obbligatorio {start_str} richiede {req_days} giorni lavorativi "
                        f"ma solo {len(workable_from_start)} giorni lavorativi sono disponibili dall'avvio alla fine dell'orizzonte [{start_str} .. {horizon_end_str}]{deadline_info} (regola hard: fixed_start)."
                    )
            elif not workable_in_window:
                start_str = (start_date + datetime.timedelta(days=start_idx)).strftime('%Y-%m-%d')
                due_str = (start_date + datetime.timedelta(days=due_idx)).strftime('%Y-%m-%d')
                errors.append(
                    f"PRECHECK_INVALID [task_window]: Task {t.ID_Task}: "
                    f"zero giorni lavorativi disponibili nella finestra [{start_str} .. {due_str}]."
                )
            else:
                req_techs = t.get_cap_tecnici(h_max)
                if getattr(t, 'custom_vector', None) is not None:
                    vv = [x for x in t.custom_vector if x > 0]
                    if vv: req_techs = max(vv)

                max_cap_in_win = 0.0
                for d in workable_in_window:
                    curr_dt = start_date + datetime.timedelta(days=d)
                    n_lim, h_lim_scaled = self.ctx.get_daily_limits(curr_dt, h_max_scaled, n_max)
                    eff_techs = min(req_techs, n_lim)
                    max_cap_in_win += eff_techs * (h_lim_scaled / self.ctx.scale)

                if t.W_j > max_cap_in_win + 1e-5:
                    errors.append(
                        f"PRECHECK_INVALID [assignment_coverage]: Task {t.ID_Task}: "
                        f"ore richieste ({t.W_j:.1f}h) superiori alla capacita massima ottenibile nella finestra ({max_cap_in_win:.1f}h su {len(workable_in_window)} giorni lavorativi)."
                    )

        # 4. Tecnici richiesti > massimo aziendale & 5. Requisito furgoni > N_vans
        for t in tasks:
            req_techs = t.get_cap_tecnici(h_max)
            if getattr(t, 'custom_vector', None) is not None:
                vv = [x for x in t.custom_vector if x > 0]
                if vv: req_techs = max(vv)
            
            if req_techs > n_max:
                errors.append(
                    f"PRECHECK_INVALID [workforce_and_vans]: Task {t.ID_Task}: "
                    f"tecnici richiesti ({req_techs}) superiori al massimo aziendale consentito ({n_max})."
                )
            
            cap_vans = (req_techs + fleet_ratio - 1) // fleet_ratio if req_techs > 0 else 0
            if cap_vans > n_vans:
                errors.append(
                    f"PRECHECK_INVALID [workforce_and_vans]: Task {t.ID_Task}: "
                    f"furgoni richiesti ({cap_vans}) superiori alla disponibilita massima ({n_vans})."
                )

        # 6. Fixed start date su giorno non lavorativo o giorno a capacità nulla (solo IsFixed=True)
        for t in tasks:
            if t.IsFixed and t.StartDate_User_j:
                try:
                    fixed_dt = datetime.datetime.strptime(t.StartDate_User_j.split('T')[0], "%Y-%m-%d")
                    cal_idx = (fixed_dt - start_date).days
                    max_dev = t.Max_Deviation_j or 0
                    min_dev_idx = max(0, cal_idx - max_dev)
                    max_dev_idx = min(horizon_days - 1, cal_idx + max_dev)
                    workable_dev = [d for d in self.ctx.workable_days if min_dev_idx <= d <= max_dev_idx]
                    if not workable_dev:
                        errors.append(
                            f"PRECHECK_INVALID [fixed_start]: Task {t.ID_Task}: "
                            f"avvio obbligatorio {t.StartDate_User_j.split('T')[0]} (dev max {max_dev}) cade su giorni non lavorativi o a capacita nulla (regola hard: fixed_start)."
                        )
                except Exception as ex:
                    logger.error(f"[VALIDATOR-DATE-ERROR] task={t.ID_Task} StartDate_User_j={t.StartDate_User_j} error={ex}")

        # 7. Task escluso dal preprocessing ma con vincolo obbligatorio di avvio
        excluded_tasks = getattr(self.ctx, 'excluded_tasks', [])
        for tid, reason in excluded_tasks:
            raw_task = next((rt for rt in self.ctx.request.tasks if rt.ID_Task == tid), None)
            if raw_task and raw_task.IsFixed and raw_task.StartDate_User_j:
                errors.append(
                    f"PRECHECK_INVALID [fixed_start]: Task {tid}: "
                    f"task escluso dal preprocessing ({reason}) ma presenta vincolo di avvio obbligatorio ({raw_task.StartDate_User_j.split('T')[0]})."
                )

        # 8. Combinazioni incompatibili per preemption/trasferta con avvio obbligatorio
        for t in tasks:
            if t.IsFixed and (getattr(t, 'PreemptionLock_j', False) or getattr(t, 'Is_Trasferta', False)):
                pt = self.ctx.get_processed_task(t)
                req_vec = self._get_task_workforce_vector(t, h_max)
                req_days = len(req_vec)
                start_idx = pt.fixed_cal_idx if pt.fixed_cal_idx is not None else 0
                due_idx = pt.due_cal_idx if (getattr(t, 'is_hard_deadline', False) and pt.due_cal_idx is not None) else (horizon_days - 1)
                workable_in_win = [d for d in self.ctx.workable_days if start_idx <= d <= due_idx]
                
                if workable_in_win:
                    max_consec = 0
                    curr_consec = 0
                    for i in range(len(workable_in_win)):
                        if i == 0 or workable_in_win[i] == workable_in_win[i-1] + 1:
                            curr_consec += 1
                        else:
                            curr_consec = 1
                        max_consec = max(max_consec, curr_consec)
                    if req_days > max_consec:
                        errors.append(
                            f"PRECHECK_INVALID [preemption_and_continuity]: Task {t.ID_Task}: "
                            f"richiede {req_days} giorni consecutivi ma la massima sequenza lavorativa contigua dall'avvio e di {max_consec} giorni."
                        )

        # Controlli addizionali per cantieri in trasferta
        for t in tasks:
            if getattr(t, 'Is_Trasferta', False) and t.IsFixed:
                res = validate_trasferta_task(t, self.ctx.request.settings, self.ctx.workable_days_set, start_date, horizon_days)
                if not res["feasible"]:
                    blocking = res["blocking_days"]
                    errors.append(
                        f"PRECHECK_INVALID [travel]: Task {t.ID_Task}: "
                        f"trasferta richiede {res['required_consecutive_days']} giorni consecutivi ma le finestre sono bloccate dai giorni {blocking}."
                    )

        return errors

    def _get_task_workforce_vector(self, t, h_max) -> List[int]:
        if getattr(t, 'custom_vector', None) is not None:
            valid_vector = [x for x in t.custom_vector if x > 0]
            if valid_vector:
                return valid_vector
        cap = t.get_cap_tecnici(h_max)
        if cap <= 0:
            cap = 2
        days_pieni = int(t.W_j // (cap * h_max))
        ore_residue = t.W_j % (cap * h_max)
        vec = [cap] * days_pieni
        if ore_residue > 1e-5:
            import math
            calc_tec = int(math.ceil(ore_residue / h_max))
            tec_res = max(3, calc_tec) if cap >= 4 else cap
            vec.append(tec_res)
        if not vec:
            vec = [cap]
        return vec

    def generate_infeasibility_hints(self, solver_obj, status) -> List[str]:
        hints = []
        status_name = solver_obj.StatusName(status) if hasattr(solver_obj, "StatusName") else str(status)
        if status_name not in ["INFEASIBLE", "MODEL_INVALID"]:
            return hints

        logger.debug("[DIAGNOSTIC] Analisi infeasibilita modello CP-SAT...")

        try:
            if hasattr(solver_obj, "SufficientAssumptionsForInfeasibility"):
                core_literals = solver_obj.SufficientAssumptionsForInfeasibility()
                if core_literals:
                    groups_seen = set()
                    tasks_seen = set()
                    lines = [
                        "\n" + "═" * 60,
                        " 🚨 UNSAT CORE DIAGNOSTIC REPORT (OR-Tools CP-SAT)",
                        "═" * 60,
                    ]
                    for lit in core_literals:
                        info = self.ctx.assumption_map.get(lit)
                        if not info:
                            info = self.ctx.assumption_map.get(abs(lit))
                        if info:
                            groups_seen.add(info["group"])
                            tasks_seen.add(info["task_id"])
                            msg = f"UNSAT_CORE [{info['group']}]: Task {info['task_id']} - {info['description']}"
                            lines.append(f"  • {msg}")
                            hints.append(msg)
                        else:
                            lines.append(f"  • [Literal {lit}]: Infeasibility constraint literal {lit}")
                    
                    lines.append("═" * 60)
                    lines.append(f"  - Gruppi di vincoli coinvolti: {', '.join(sorted(groups_seen))}")
                    lines.append(f"  - Task ID coinvolti:           {', '.join(sorted(tasks_seen))}")
                    lines.append("═" * 60 + "\n")
                    
                    report_msg = "\n".join(lines)
                    logger.warning(report_msg)
                    print(report_msg, flush=True)
        except Exception as e:
            logger.warning(f"[UNSAT_CORE] Impossibile estrarre UNSAT core dalle assunzioni: {e}")

        tasks = self.ctx.request.tasks
        start_date = self.ctx.start_date
        horizon_days = self.ctx.horizon_days
        h_max = self.ctx.request.settings.H_max
        n_max = self.ctx.request.settings.N_max
        n_vans = self.ctx.request.settings.N_vans
        mods_map = {m.date: m for m in getattr(self.ctx.request, 'capacity_modifiers', [])}

        date_usage = {}
        for t in tasks:
            if t.IsFixed and t.StartDate_User_j:
                req_vec = self._get_task_workforce_vector(t, h_max)
                try:
                    start_dt = datetime.datetime.strptime(t.StartDate_User_j.split('T')[0], "%Y-%m-%d")
                except Exception as ex:
                    logger.error(f"[VALIDATOR-DATE-ERROR] task={t.ID_Task} StartDate_User_j={t.StartDate_User_j} error={ex}")
                    continue

                curr_dt = start_dt
                days_needed = len(req_vec)
                d_count = 0
                while d_count < days_needed:
                    dt_str = curr_dt.strftime("%Y-%m-%d")
                    mod = mods_map.get(dt_str)
                    is_weekend = curr_dt.weekday() >= 5
                    is_closed = mod.chiusura_aziendale if mod else False
                    has_overtime = bool(mod and mod.straordinario and mod.straordinario.num_tecnici > 0)

                    if is_closed:
                        is_workable = has_overtime
                        if is_workable:
                            logger.debug("[INFEASIBILITY_DAY] mode=closed_overtime consumed=true")
                    elif is_weekend:
                        is_workable = has_overtime
                    else:
                        is_workable = True

                    if is_workable:
                        techs_day = req_vec[d_count]
                        if dt_str not in date_usage:
                            date_usage[dt_str] = {'techs': 0, 'vans': 0, 'tasks': []}
                        date_usage[dt_str]['techs'] += techs_day
                        date_usage[dt_str]['vans'] += 1
                        date_usage[dt_str]['tasks'].append(t.ID_Task)
                        d_count += 1
                    curr_dt += datetime.timedelta(days=1)

        for dt_str, usage in sorted(date_usage.items()):
            mod = mods_map.get(dt_str)
            assenti = (mod.tecnico_indisponibile if mod else 0)
            in_demo = (mod.demo if mod else 0)

            try:
                dt_obj = datetime.datetime.strptime(dt_str, "%Y-%m-%d")
                avail_techs, _ = self.ctx.get_daily_limits(dt_obj, int(h_max * self.ctx.scale), n_max)
            except Exception:
                logger.exception("[INFEASIBILITY_CAPACITY_ERROR]")
                raise

            if mod and mod.chiusura_aziendale and mod.straordinario:
                logger.debug(f"[INFEASIBILITY_CAPACITY] mode=closed_overtime available={avail_techs} required={usage['techs']}")

            if usage['vans'] > n_vans:
                hints.append(
                    f"Errore Furgoni il {dt_str}: {usage['vans']} cantieri con avvio fisso ({', '.join(usage['tasks'])}) "
                    f"richiedono contemporaneamente un furgone, superando la disponibilita massima di {n_vans} furgoni."
                )

            if usage['techs'] > avail_techs:
                hints.append(
                    f"Errore Capacita il {dt_str}: i cantieri con avvio fisso ({', '.join(usage['tasks'])}) "
                    f"richiedono {usage['techs']} tecnici, ma la capacita disponibile e di soli {avail_techs} tecnici "
                    f"({assenti} assenti, {in_demo} in demo)."
                )

        return hints
