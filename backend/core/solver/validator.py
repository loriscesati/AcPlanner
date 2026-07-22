import datetime
import logging
from typing import List
from models import OptimizationRequest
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
        errors = []
        tasks = self.ctx.request.tasks
        start_date = self.ctx.start_date
        horizon_days = self.ctx.horizon_days
        end_date = start_date + datetime.timedelta(days=horizon_days)
        
        # 1. Fixed tasks outside horizon (Logical blocking error)
        for t in tasks:
            if t.IsFixed and t.StartDate_User_j:
                try:
                    fixed_date = datetime.datetime.strptime(t.StartDate_User_j.split('T')[0], "%Y-%m-%d").date()
                    if fixed_date < start_date.date() or fixed_date >= end_date.date():
                        errors.append(f"Cantiere {t.ID_Task}: data fissa {t.StartDate_User_j} fuori orizzonte ({start_date.strftime('%Y-%m-%d')} - {(end_date - datetime.timedelta(days=1)).strftime('%Y-%m-%d')})")
                except Exception:
                    pass

        # 2. Total workload vs capacity (Non-blocking warning)
        total_wj = sum(t.W_j for t in tasks)
        h_max = self.ctx.request.settings.H_max
        n_max = self.ctx.request.settings.N_max
        total_capacity = 0.0
        h_max_scaled = int(h_max * self.ctx.scale)
        
        for d in range(horizon_days):
            curr_date = start_date + datetime.timedelta(days=d)
            n_lim, h_lim_scaled = self.ctx.get_daily_limits(curr_date, h_max_scaled, n_max)
            total_capacity += n_lim * (h_lim_scaled / self.ctx.scale)
            
        if total_wj > total_capacity:
            logger.warning(
                f"[CAPACITY_OVERLOAD] Carico totale richiesto ({total_wj:.0f}h) "
                f"superiore alla capacità produttiva mensile massima ({total_capacity:.0f}h). "
                f"Il solver selezionerà i cantieri da completare massimizzando i bonus."
            )

        # 3. Trasferta tasks feasibility check (Blocking error)
        from core.solver.trasferta_validator import validate_trasferta_task
        for t in tasks:
            if getattr(t, 'Is_Trasferta', False):
                res = validate_trasferta_task(t, self.ctx.request.settings, self.ctx.workable_days_set, start_date, horizon_days)
                is_feasible = res["feasible"]
                logger.debug(f"[TRASFERTA-PRECHECK] task={t.ID_Task} feasible={str(is_feasible).lower()}")
                if not is_feasible:
                    blocking = res["blocking_days"]
                    logger.debug(f"[TRASFERTA-PRECHECK] task={t.ID_Task} blocking_days={blocking}")
                    logger.debug("[TRASFERTA-PRECHECK] model_status=MODEL_INVALID reason=TRASFERTA_INFEASIBLE")
                    
                    hint = f"TRASFERTA_INFEASIBLE: Cantiere {t.ID_Task} richiede {res['required_consecutive_days']} giorni consecutivi ma le finestre sono bloccate dai giorni {blocking}. {res['human_message']}"
                    errors.append(hint)
            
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
        if solver_obj.StatusName(status) not in ["INFEASIBLE", "MODEL_INVALID"]:
            return hints
            
        logger.debug("[DIAGNOSTIC] INFEASIBILITY_HINTS_MODEL_V2")
        
        tasks = self.ctx.request.tasks
        start_date = self.ctx.start_date
        horizon_days = self.ctx.horizon_days
        end_date = start_date + datetime.timedelta(days=horizon_days)
        
        # 1. Fixed tasks outside horizon
        for t in tasks:
            if t.IsFixed and t.StartDate_User_j:
                try:
                    fixed_date = datetime.datetime.strptime(t.StartDate_User_j.split('T')[0], "%Y-%m-%d").date()
                    if fixed_date < start_date.date() or fixed_date >= end_date.date():
                        hints.append(f"Task {t.ID_Task}: data fissa {t.StartDate_User_j} fuori orizzonte ({start_date.strftime('%Y-%m-%d')} - {(end_date - datetime.timedelta(days=1)).strftime('%Y-%m-%d')})")
                except Exception:
                    pass

        # 2. Total workload vs capacity
        total_wj = sum(t.W_j for t in tasks)
        h_max = self.ctx.request.settings.H_max
        n_max = self.ctx.request.settings.N_max
        total_capacity = 0.0
        h_max_scaled = int(h_max * self.ctx.scale)
        
        workable_days = 0
        for d in range(horizon_days):
            curr_date = self.ctx.start_date + datetime.timedelta(days=d)
            n_lim, h_lim_scaled = self.ctx.get_daily_limits(curr_date, h_max_scaled, n_max)
            total_capacity += n_lim * (h_lim_scaled / self.ctx.scale)
            if n_lim > 0:
                workable_days += 1
            
        if total_wj > total_capacity:
            hints.append(f"Capacità insufficiente rispetto a ore e scadenza del piano: Carico totale richiesto {total_wj:.0f}h superiore alla capacità teorica di {total_capacity:.0f}h su {workable_days} giorni workable.")

        # 3. Limite tecnici per cantiere troppo basso rispetto al volume ore
        for t in tasks:
            local_n_limit = t.get_cap_tecnici(h_max)
            max_possible_hours_for_task = local_n_limit * h_max * workable_days
            if t.W_j > max_possible_hours_for_task:
                hints.append(f"Task {t.ID_Task}: limite tecnici per cantiere ({local_n_limit}) troppo basso rispetto al volume di ore richiesto ({t.W_j:.0f}h). Massimo completabile in {workable_days}gg workable: {max_possible_hours_for_task:.0f}h.")

        # 4. Analisi deterministica giorno per giorno dei cantieri con Data Fissa (Fixed Start)
        n_vans = self.ctx.request.settings.N_vans
        overtime_limit = getattr(self.ctx.request.settings, 'overtime_limit', 2.0)
        mods_map = {m.date: m for m in getattr(self.ctx.request, 'capacity_modifiers', [])}

        date_usage = {}
        for t in tasks:
            if t.IsFixed and t.StartDate_User_j:
                req_vec = self._get_task_workforce_vector(t, h_max)
                try:
                    start_dt = datetime.datetime.strptime(t.StartDate_User_j.split('T')[0], "%Y-%m-%d")
                except Exception:
                    continue

                curr_dt = start_dt
                days_needed = len(req_vec)
                d_count = 0
                while d_count < days_needed:
                    dt_str = curr_dt.strftime("%Y-%m-%d")
                    mod = mods_map.get(dt_str)
                    is_weekend = curr_dt.weekday() >= 5
                    is_closed = mod.chiusura_aziendale if mod else False
                    if not is_closed and not (is_weekend and not (mod and mod.straordinario)):
                        techs_day = req_vec[d_count]
                        if dt_str not in date_usage:
                            date_usage[dt_str] = {'techs': 0, 'vans': 0, 'tasks': []}
                        date_usage[dt_str]['techs'] += techs_day
                        date_usage[dt_str]['vans'] += 1
                        date_usage[dt_str]['tasks'].append(t.ID_Task)
                        d_count += 1
                    curr_dt += datetime.timedelta(days=1)

        # Segnalazione esatta con data dei conflitti per furgoni o capacità
        for dt_str, usage in sorted(date_usage.items()):
            mod = mods_map.get(dt_str)
            assenti = (mod.tecnico_indisponibile if mod else 0)
            in_demo = (mod.demo if mod else 0)
            avail_techs = max(0, n_max - assenti - in_demo)

            if usage['vans'] > n_vans:
                hints.append(
                    f"Errore Furgoni il {dt_str}: {usage['vans']} cantieri a data fissa ({', '.join(usage['tasks'])}) "
                    f"richiedono contemporaneamente un furgone, superando la disponibilità massima di {n_vans} furgoni."
                )

            if usage['techs'] > avail_techs:
                hints.append(
                    f"Errore Capacità il {dt_str}: i cantieri a data fissa ({', '.join(usage['tasks'])}) "
                    f"richiedono {usage['techs']} tecnici, ma la capacità disponibile è di soli {avail_techs} tecnici "
                    f"({assenti} assenti, {in_demo} in demo)."
                )

        # Sanity check obbligatorio
        for hint in hints:
            assert "PreemptionLock" not in hint, f"Sanity check fallito: hint contiene PreemptionLock: {hint}"
            assert "auto-split" not in hint, f"Sanity check fallito: hint contiene auto-split: {hint}"
            assert "same technician" not in hint, f"Sanity check fallito: hint contiene same technician: {hint}"

        return hints
