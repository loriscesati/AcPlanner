import datetime
import logging
from typing import Dict, Any, List
from ortools.sat.python import cp_model

from core.config import settings
from core.solver.context import SolverContext
from core.solver.debug_reporter import report_solver_summary, report_deep_solver_analysis
from core.solver.validator import SolverValidator
from core.solver.time_utils import get_first_month_days
from models import SOLVER_SETTINGS_REGISTRY

from core.logger import get_logger
logger = get_logger('EXTRACTOR')

class ScheduleExtractor:
    def __init__(self, ctx: SolverContext):
        self.ctx = ctx

    def process_esito(self, solver, status, cb) -> Dict[str, Any]:
        has_solution = (status == cp_model.OPTIMAL or status == cp_model.FEASIBLE)

        raw_schedule = []
        formatted = []
        kpis = None
        completed_ids = []
        start_cal_vals = {}
        end_cal_vals = {}
        idle_tech_days = 0
        tasks_with_multi_block = 0
        actual_completed = {}

        if has_solution:
            first_month_days = get_first_month_days(self.ctx.start_date)

            # Filtro dei cantieri che partono interamente nel secondo mese
            for t_idx, task in enumerate(self.ctx.request.tasks):
                is_comp = solver.Value(self.ctx.is_completed[t_idx])
                if is_comp:
                    start_cal_val = int(solver.Value(self.ctx.start_cal_vars[t_idx]))
                    if start_cal_val >= first_month_days:
                        is_comp = False
                actual_completed[t_idx] = is_comp

            completed_ids = [task.ID_Task for t_idx, task in enumerate(self.ctx.request.tasks) if actual_completed[t_idx]]

            self._log_final_diagnostics(solver, actual_completed)

            raw_schedule = self._extract_schedule(solver, actual_completed)

            from utils import align_schedule_to_matrix
            logger.debug(f"[HMAX_PROGRESS] path=extractor h_max={self.ctx.request.settings.H_max}")
            formatted = align_schedule_to_matrix(
                raw_schedule,
                completed_ids,
                self.ctx.request.start_date,
                self.ctx.horizon_days,
                tasks=self.ctx.request.tasks,
                n_max=self.ctx.request.settings.N_max,
                techs_available=self._calculate_techs_available_per_day(),
                h_max=self.ctx.request.settings.H_max
            )

            for t_idx, task in enumerate(self.ctx.request.tasks):
                if actual_completed[t_idx]:
                    start_cal_vals[task.ID_Task] = int(solver.Value(self.ctx.start_cal_vars[t_idx]))
                    end_cal_vals[task.ID_Task] = int(solver.Value(self.ctx.end_cal_vars[t_idx]))

            # Task frammentati
            from utils import calculate_kpis_python
            kpis = calculate_kpis_python(
                tasks=self.ctx.request.tasks,
                schedule=raw_schedule,
                n_max=self.ctx.request.settings.N_max,
                n_vans=self.ctx.request.settings.N_vans,
                h_max=self.ctx.request.settings.H_max,
                capacity_modifiers=self.ctx.request.capacity_modifiers,
                start_date_str=self.ctx.request.start_date,
                horizon_days=self.ctx.horizon_days
            )
            tasks_with_multi_block = kpis.get("tasksWithMultiBlock", 0)

            # Giornate idle
            primary_month = self.ctx.start_date.month
            primary_year = self.ctx.start_date.year
            next_month = primary_month % 12 + 1
            next_year = primary_year + 1 if primary_month == 12 else primary_year
            last_day = datetime.datetime(next_year, next_month, 1) - datetime.timedelta(days=1)
            special_states = {'assente', 'ferie', 'meccanico', 'demo', '__idle__', ''}
            primary_schedule = [
                e for e in raw_schedule
                if datetime.datetime.strptime(e['date'], "%Y-%m-%d").month == primary_month
                and datetime.datetime.strptime(e['date'], "%Y-%m-%d").year == primary_year
            ]
            slots_by_day = {}
            for e in primary_schedule:
                if e['task_id'].lower() not in special_states:
                    slots_by_day[e['date']] = slots_by_day.get(e['date'], 0) + 1
            mods_map = {m.date: m for m in self.ctx.request.capacity_modifiers}
            n_max_s = self.ctx.request.settings.N_max
            planned_tech_slots = 0
            available_tech_slots = 0
            for i in range(1, last_day.day + 1):
                dt = datetime.datetime(primary_year, primary_month, i)
                dt_str = dt.strftime("%Y-%m-%d")
                mod = mods_map.get(dt_str)
                is_weekend = dt.weekday() >= 5
                is_closed = mod.chiusura_aziendale if mod else False
                if is_closed:
                    if mod and mod.straordinario:
                        avail = mod.straordinario.num_tecnici
                        planned = min(slots_by_day.get(dt_str, 0), avail)
                        available_tech_slots += avail
                        planned_tech_slots += planned
                        logger.debug(
                            f"[EXTRACTOR_IDLE] mode=closed_overtime available={avail} planned_clamped={planned}"
                        )
                    continue
                if is_weekend:
                    if mod and mod.straordinario:
                        available_tech_slots += mod.straordinario.num_tecnici
                        planned_tech_slots += min(slots_by_day.get(dt_str, 0), mod.straordinario.num_tecnici)
                else:
                    assenti = (mod.tecnico_indisponibile if mod else 0)
                    in_demo = (mod.demo if mod else 0)
                    day_available = max(0, n_max_s - assenti - in_demo)
                    available_tech_slots += day_available
                    planned_tech_slots += min(slots_by_day.get(dt_str, 0), day_available)
            idle_tech_days = max(0, available_tech_slots - planned_tech_slots)
            def safe_val(v):
                return solver.Value(v) if not isinstance(v, int) else v
            perfect_fit_count = sum(
                1 for t_idx, var in self.ctx.perfect_fit_vars.items()
                if actual_completed.get(t_idx, False) and safe_val(var) == 1
            )
        else:
            perfect_fit_count = 0

        solver_metrics = self._build_solver_result_metrics(solver, status, cb)
        solver_metrics["idle_tech_days"] = idle_tech_days
        solver_metrics["tasks_with_multi_block"] = tasks_with_multi_block
        solver_metrics["perfect_fit_count"] = perfect_fit_count

        self._log_solver_summary(solver_metrics, solver)

        # Report deep debug solo se esiste una soluzione valida
        if has_solution:
            report_deep_solver_analysis(solver, status, self.ctx)

        if settings.QUALITY_WARN_IF_SUBOPTIMAL and status != cp_model.OPTIMAL and has_solution:
            print(f"[SOLVER] WARNING_SUBOPTIMAL — considera aumentare max_time_in_seconds "
                  f"(attuale: {self.ctx.request.settings.max_time_in_seconds}s)", flush=True)

        validator = SolverValidator(self.ctx)

        raw_status_name = solver.StatusName(status) if hasattr(solver, "StatusName") else str(status)
        sols_found = cb._solutions_found if cb else 0
        model_val = self.ctx.model.Validate()

        print(
            f"[SCHEDULE-EXTRACTOR-DIAGNOSTIC] raw_status={status} raw_status_name={raw_status_name} "
            f"has_solution={has_solution} solutions_found={sols_found} model_validate='{model_val}'",
            flush=True
        )

        if has_solution:
            sol_status = "OPTIMAL" if status == cp_model.OPTIMAL else "FEASIBLE"
            self.ctx.formatted_results = formatted
            self.ctx.kpis = kpis
            res = {
                "status": sol_status,
                "schedule": raw_schedule,
                "formatted_results": formatted,
                "completed_task_ids": completed_ids,
                "start_cal": start_cal_vals,
                "end_cal": end_cal_vals,
                "start_date": self.ctx.request.start_date,
                "horizon_days": self.ctx.horizon_days,
                "tasks": self.ctx.request.tasks,
                "buffer_time": 1.0,
                "n_max": self.ctx.request.settings.N_max,
                "techs_available": self._calculate_techs_available_per_day(),
                "solver_result": solver_metrics,
                "kpis": kpis,
            }
        elif status == cp_model.INFEASIBLE:
            res = {"status": "INFEASIBLE", "message": "Impossibile trovare una schedulazione ammissibile con i vincoli attuali."}
            hints = validator.generate_infeasibility_hints(solver, status)
            if hints:
                res["infeasibility_hints"] = hints
                logger.info(f"[INFEASIBLE] hints generati: {hints}")
        elif status == cp_model.UNKNOWN:
            res = {"status": "UNKNOWN", "message": "Tempo massimo di calcolo raggiunto senza individuare una soluzione completa."}
            hints = validator.generate_infeasibility_hints(solver, status)
            if hints:
                res["infeasibility_hints"] = hints
                logger.info(f"[UNKNOWN] hints generati: {hints}")
        elif status == cp_model.MODEL_INVALID:
            res = {"status": "MODEL_INVALID", "message": f"Modello matematico non valido: {model_val}"}
            hints = validator.generate_infeasibility_hints(solver, status)
            if hints:
                res["infeasibility_hints"] = hints
                logger.info(f"[MODEL_INVALID] hints generati: {hints}")
        else:
            status_name = solver.StatusName(status) if hasattr(solver, "StatusName") else str(status)
            res = {"status": status_name, "message": f"Solver terminato con stato: {status_name}"}
            hints = validator.generate_infeasibility_hints(solver, status)
            if hints:
                res["infeasibility_hints"] = hints
                logger.info(f"[{status_name}] hints generati: {hints}")

        res["raw_solver_status"] = status
        res["raw_solver_status_name"] = raw_status_name
        res["model_validate"] = model_val
        res["solutions_found"] = sols_found

        has_formatted = "formatted_results" in res and res["formatted_results"] is not None
        has_kpis = "kpis" in res and res["kpis"] is not None
        logger.debug(
            f"[SCHEDULE-EXTRACTOR] Risultato process_esito: "
            f"formatted_results={'presente' if has_formatted else 'assente'}, "
            f"kpis={'presente' if has_kpis else 'assente'}"
        )

        print(
            f"[SCHEDULE-EXTRACTOR-OUTPUT] out_status={res.get('status')} out_message='{res.get('message')}'",
            flush=True
        )
        return res

    def _build_solver_result_metrics(self, solver, status, cb) -> Dict[str, Any]:
        has_solution = status in (cp_model.OPTIMAL, cp_model.FEASIBLE)
        tasks = self.ctx.request.tasks
        tasks_completed = 0
        objective = None
        bound = None
        relative_gap_pct = None
        wall_time_s = 0.0

        try:
            wall_time_s = round(solver.WallTime(), 2) if hasattr(solver, "WallTime") else 0.0
        except Exception:
            pass

        if has_solution:
            try:
                first_month_days = get_first_month_days(self.ctx.start_date)
                for t_idx, task in enumerate(tasks):
                    if solver.Value(self.ctx.is_completed[t_idx]):
                        start_cal_val = int(solver.Value(self.ctx.start_cal_vars[t_idx]))
                        if start_cal_val < first_month_days:
                            tasks_completed += 1

                objective = int(solver.ObjectiveValue())
                bound = int(solver.BestObjectiveBound())
                if objective is not None and bound is not None:
                    denom = max(1, abs(objective))
                    relative_gap_pct = round(abs(bound - objective) / denom * 100, 3)
            except Exception as metrics_err:
                logger.warning(f"[METRICS-SAFE-WARN] Errore lettura metriche soluzione: {metrics_err}")

        status_name = "UNKNOWN"
        try:
            status_name = solver.StatusName(status) if hasattr(solver, "StatusName") else str(status)
        except Exception:
            pass

        quality = 'OPTIMAL' if status == cp_model.OPTIMAL else (
            'FEASIBLE' if status == cp_model.FEASIBLE else status_name
        )

        return {
            "quality": quality,
            "status": status_name,
            "objective_value": objective,
            "best_bound": bound,
            "relative_gap_pct": relative_gap_pct,
            "wall_time_s": wall_time_s,
            "tasks_completed": tasks_completed,
            "tasks_total": len(tasks),
            "solutions_found": cb._solutions_found if cb else 0,
            "gap_limit": float(self.ctx.request.settings.relative_gap_limit or SOLVER_SETTINGS_REGISTRY["relative_gap_limit"]["default"]),
        }

    def _log_solver_summary(self, metrics: Dict[str, Any], solver) -> None:
        default_gap_limit = float(SOLVER_SETTINGS_REGISTRY["relative_gap_limit"]["default"])
        default_timeout = float(SOLVER_SETTINGS_REGISTRY["max_time_in_seconds"]["default"])
        gap_limit = float(self.ctx.request.settings.relative_gap_limit or default_gap_limit)
        timeout = float(self.ctx.request.settings.max_time_in_seconds or default_timeout)
        gap_limit_pct = gap_limit * 100.0

        gap_str = (
            f"{metrics['relative_gap_pct']:.4f}%"
            if metrics.get('relative_gap_pct') is not None
            else "N/A"
        )
        obj_val = metrics.get('objective_value')
        bound_val = metrics.get('best_bound')
        obj_real_str = f"{obj_val * 1000}" if obj_val is not None else "N/A"
        bound_real_str = f"{bound_val * 1000}" if bound_val is not None else "N/A"
        wall_time = metrics['wall_time_s']

        branches, conflicts, det_time = 0, 0, 0.0
        try:
            proto = solver.ResponseProto() if hasattr(solver, "ResponseProto") else None
            if proto:
                branches = getattr(proto, "num_branches", 0)
                conflicts = getattr(proto, "num_conflicts", 0)
                det_time = getattr(proto, "deterministic_time", 0.0)
        except Exception as proto_err:
            logger.warning(f"[SOLVER-SUMMARY-SAFE] Impossibile estrarre ResponseProto: {proto_err}")

        report_solver_summary(
            metrics=metrics,
            obj_real_str=obj_real_str,
            bound_real_str=bound_real_str,
            wall_time=wall_time,
            timeout=timeout,
            branches=branches,
            conflicts=conflicts,
            det_time=det_time
        )

    def _extract_schedule(self, solver, actual_completed=None):
        schedule = list(self.ctx.pre_fence_schedule)
        n_max = self.ctx.request.settings.N_max
        h_max = self.ctx.request.settings.H_max
        
        # 1. Trova le assegnazioni giornaliere per ciascun task
        task_active_days = {} # t_idx -> list of d
        for t_idx, task in enumerate(self.ctx.request.tasks):
            is_comp = actual_completed[t_idx] if actual_completed is not None else solver.Value(self.ctx.is_completed[t_idx])
            if not is_comp:
                continue
            
            start_cal_val = int(solver.Value(self.ctx.start_cal_vars[t_idx]))
            end_cal_val = int(solver.Value(self.ctx.end_cal_vars[t_idx]))
            
            days = []
            for d in range(start_cal_val, end_cal_val):
                if d < self.ctx.fence_day_index or d not in self.ctx.workable_days_set:
                    continue
                n_assigned = 0
                if (t_idx, d) in self.ctx.assigned_techs:
                    n_assigned = int(solver.Value(self.ctx.assigned_techs[(t_idx, d)]))
                if n_assigned > 0:
                    days.append(d)
            
            days.sort()
            task_active_days[t_idx] = (days, start_cal_val, end_cal_val)
            
        # 2. Ricostruisci il calendario giorno per giorno eseguendo l'assegnazione nominale
        for d in range(self.ctx.horizon_days):
            if d < self.ctx.fence_day_index:
                continue
            if d not in self.ctx.workable_days_set:
                continue
                
            curr_date = self.ctx.start_date + datetime.timedelta(days=d)
            date_str = curr_date.strftime("%Y-%m-%d")
            
            # Trova tutti i task attivi in questo giorno d
            active_tasks = []
            for t_idx, task in enumerate(self.ctx.request.tasks):
                if t_idx not in task_active_days:
                    continue
                days, start_cal_val, end_cal_val = task_active_days[t_idx]
                if d in days:
                    n_assigned = int(solver.Value(self.ctx.assigned_techs[(t_idx, d)]))
                    active_tasks.append((t_idx, task, n_assigned, start_cal_val, end_cal_val, days))
                    
            # Ordine deterministico per stabilità
            active_tasks.sort(key=lambda x: x[1].ID_Task)
            
            # Il pool di tecnici nominali copre tutti i tecnici per il giorno (N_max hard limit garantito da CP-SAT)
            total_techs_needed = sum(n for _, _, n, _, _, _ in active_tasks)
            pool_size = max(n_max, total_techs_needed)
            free_techs = [f"T{i + 1}" for i in range(pool_size)]
            
            for t_idx, task, n_assigned, start_cal_val, end_cal_val, days in active_tasks:
                h_max_scaled = int(h_max * self.ctx.scale)
                _, day_h_limit_scaled = self.ctx.get_daily_limits(curr_date, h_max_scaled, n_max)
                hours = day_h_limit_scaled / self.ctx.scale
                
                # Assegna i tecnici nominalmente
                for _ in range(n_assigned):
                    if free_techs:
                        tech_id = free_techs.pop(0)
                        if hours > 0:
                            schedule.append({
                                "task_id": task.ID_Task,
                                "technician_id": tech_id,
                                "date": date_str,
                                "hours": round(hours, 2),
                                "start_cal": start_cal_val,
                                "end_cal": end_cal_val
                            })
        return schedule

    def _calculate_techs_available_per_day(self):
        h_max_scaled = int(self.ctx.request.settings.H_max * self.ctx.scale)
        n_max = self.ctx.request.settings.N_max
        avail = []
        for d in range(self.ctx.horizon_days):
            curr_date = self.ctx.start_date + datetime.timedelta(days=d)
            n_lim, _ = self.ctx.get_daily_limits(curr_date, h_max_scaled, n_max)
            avail.append(n_lim)
        return avail

    def _log_final_diagnostics(self, solver, actual_completed=None):
        total_u, total_tu, total_ntu = 0.0, 0.0, 0.0
        n_max = self.ctx.request.settings.N_max
        h_max = self.ctx.request.settings.H_max
        
        # Logging delle finestre per trasferte (away tasks)
        for t_idx, task in enumerate(self.ctx.request.tasks):
            if getattr(task, 'Is_Trasferta', False):
                is_comp = actual_completed[t_idx] if actual_completed is not None else solver.Value(self.ctx.is_completed[t_idx])
                if is_comp and t_idx in self.ctx.start_cal_vars:
                    start_val = int(solver.Value(self.ctx.start_cal_vars[t_idx]))
                    end_val = int(solver.Value(self.ctx.end_cal_vars[t_idx]))
                    window_start_dt = self.ctx.start_date + datetime.timedelta(days=start_val)
                    window_end_dt = self.ctx.start_date + datetime.timedelta(days=max(start_val, end_val - 1))
                    window_str = f"{window_start_dt.strftime('%Y-%m-%d')}..{window_end_dt.strftime('%Y-%m-%d')}"
                    logger.info(f"[AWAY-HARD] task={task.ID_Task} selected_window={window_str}")
                else:
                    logger.info(f"[AWAY-HARD] task={task.ID_Task} selected_window=not_scheduled")

        # Logging post-solve per deviazione preferred_start
        for t_idx, task in enumerate(self.ctx.request.tasks):
            pt = self.ctx.get_processed_task(task)
            if not pt:
                logger.warning(f"[DIAG] task={getattr(task, 'ID_Task', '?')} non profilato, saltato dal logging diagnostico")
                continue
            if pt and pt.preferred_cal_idx is not None:
                is_comp = actual_completed[t_idx] if actual_completed is not None else solver.Value(self.ctx.is_completed[t_idx])
                if is_comp and t_idx in self.ctx.start_cal_vars:
                    start_val = int(solver.Value(self.ctx.start_cal_vars[t_idx]))
                    dev = abs(start_val - pt.preferred_cal_idx)
                    logger.debug(f"[PREFERRED-START] task={task.ID_Task} IsFixed={task.IsFixed} start={start_val} preferred={pt.preferred_cal_idx} dev={dev}")
                else:
                    logger.debug(f"[PREFERRED-START] task={task.ID_Task} IsFixed={task.IsFixed} not_completed preferred={pt.preferred_cal_idx}")

        # 1. Trova le assegnazioni giornaliere per ciascun task
        task_active_days = {}
        for t_idx, task in enumerate(self.ctx.request.tasks):
            is_comp = actual_completed[t_idx] if actual_completed is not None else solver.Value(self.ctx.is_completed[t_idx])
            if not is_comp:
                continue
            
            start_cal_val = int(solver.Value(self.ctx.start_cal_vars[t_idx]))
            end_cal_val = int(solver.Value(self.ctx.end_cal_vars[t_idx]))
            
            days = []
            for d in range(start_cal_val, end_cal_val):
                if d < self.ctx.fence_day_index or d not in self.ctx.workable_days_set:
                    continue
                n_assigned = 0
                if (t_idx, d) in self.ctx.assigned_techs:
                    n_assigned = int(solver.Value(self.ctx.assigned_techs[(t_idx, d)]))
                if n_assigned > 0:
                    days.append(d)
            
            days.sort()
            task_active_days[t_idx] = days

        for d in self.ctx.workable_days:
            date_obj = self.ctx.start_date + datetime.timedelta(days=d)
            h_max_scaled = int(h_max * self.ctx.scale)
            _, day_h_limit_scaled = self.ctx.get_daily_limits(date_obj, h_max_scaled, n_max)
            day_h_limit = day_h_limit_scaled / self.ctx.scale
            if day_h_limit == 0:
                continue
                
            for t_idx, task in enumerate(self.ctx.request.tasks):
                if t_idx not in task_active_days:
                    continue
                days = task_active_days[t_idx]
                if d in days:
                    n_assigned = int(solver.Value(self.ctx.assigned_techs[(t_idx, d)]))
                    hours = day_h_limit
                    underfill = max(0.0, day_h_limit - hours)
                    total_u += underfill * n_assigned
                    is_terminal = (d == days[-1]) if days else False
                    if is_terminal:
                        total_tu += underfill * n_assigned
                    else:
                        total_ntu += underfill * n_assigned
                        
        logger.info(f"[UNDERFILL_SUMMARY] total={round(total_u, 2)} term={round(total_tu, 2)} nonterm={round(total_ntu, 2)}")
        if hasattr(self.ctx, 'makespan_var'):
            logger.info(f"[MAKESPAN_SUMMARY] makespan={solver.Value(self.ctx.makespan_var)}")
