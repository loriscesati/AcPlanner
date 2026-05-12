import datetime
import logging
import traceback
import threading
import time
from typing import Dict, List, Any, Tuple, Optional
from ortools.sat.python import cp_model

from models import OptimizationRequest, TaskInput, CapacityModifier
from core.config import settings

# Nuovi moduli core
from core.solver.context import SolverContext
from core.solver.preprocessor import Preprocessor
from core.solver.model_builder import ModelBuilder
from core.solver.objective_builder import ObjectiveBuilder

# Configurazione logging
logger = logging.getLogger(__name__)

class SearchCallback(cp_model.CpSolverSolutionCallback):
    def __init__(self, job_id, check_fn, progress_callback=None, obj_components=None, business_kpis=None, split_count=0):
        cp_model.CpSolverSolutionCallback.__init__(self)
        self._job_id = job_id
        self._check_fn = check_fn
        self._progress_callback = progress_callback
        self._obj_components = obj_components or {}
        self._business_kpis = business_kpis or {}
        self._split_count = split_count
        self._solutions_found = 0
        self._last_progress = 80
        self._last_obj = None
        self._start_time = time.time()
        self._last_comp_values = {}

    def OnSolutionCallback(self):
        self._solutions_found += 1
        obj_val = int(self.ObjectiveValue())
        wall_time = time.time() - self._start_time
        
        if self._last_obj is not None and obj_val == self._last_obj:
            return

        if self._progress_callback:
            new_p = min(98, 80 + self._solutions_found * 2)
            if new_p > self._last_progress:
                self._last_progress = new_p
                self._progress_callback(new_p)

        try:
            curr_comp_values = {}
            delta_parts = []
            breakdown_parts = []
            for name, terms in self._obj_components.items():
                val = int(sum(self.Value(t[0]) * t[1] for t in terms))
                curr_comp_values[name] = val
                breakdown_parts.append(f"{name}={val}")
                if name in self._last_comp_values:
                    diff = val - self._last_comp_values[name]
                    if diff != 0:
                        delta_parts.append(f"{name}={'+' if diff > 0 else ''}{diff}")
            
            kpi_parts = []
            for name, vars in self._business_kpis.items():
                if isinstance(vars, list):
                    kpi_val = sum(self.Value(v) for v in vars)
                else:
                    kpi_val = self.Value(vars)
                if name.startswith("h_"):
                    kpi_val = round(kpi_val / settings.SOLVER_SCALE, 1)
                kpi_parts.append(f"{name}={kpi_val}")

            logger.info(f"[SolverProgress] t={wall_time:.1f}s sol={self._solutions_found} obj={obj_val}")
            line2 = f"kpi: {' '.join(kpi_parts)} | score: {' '.join(breakdown_parts)}"
            if delta_parts:
                line2 += f" | delta: {' '.join(delta_parts)}"
            logger.info(line2)

            self._last_obj = obj_val
            self._last_comp_values = curr_comp_values
        except Exception as e:
            logger.warning(f"Errore nel logging SearchCallback: {e}")

        if self._check_fn and not self._check_fn(self._job_id):
            logger.info(f"Job {self._job_id} annullato. Interruzione.")
            self.StopSearch()

class ProgressThread(threading.Thread):
    def __init__(self, callback, duration=30):
        super().__init__()
        self.callback = callback
        self.duration = max(1, duration)
        self.stop_event = threading.Event()
        self.daemon = True

    def run(self):
        curr_p = 80
        step_time = self.duration / (95 - 80) * 1.5 
        while not self.stop_event.is_set() and curr_p < 95:
            time.sleep(step_time)
            if self.stop_event.is_set(): break
            curr_p += 1
            if self.callback: self.callback(curr_p)

    def stop(self):
        self.stop_event.set()

class PlanningSolver:
    """Orchestratore dell'ottimizzazione."""

    def __init__(self, request: OptimizationRequest, progress_callback=None, job_id=None, active_check_fn=None):
        self.request = request
        self.progress_callback = progress_callback
        self.job_id = job_id
        self.active_check_fn = active_check_fn
        
        # Inizializzazione Context
        self.ctx = SolverContext(request, cp_model.CpModel(), settings.SOLVER_SCALE)
        
        # Componenti
        self.preprocessor = Preprocessor(self.ctx)
        self.model_builder = ModelBuilder(self.ctx)
        self.objective_builder = ObjectiveBuilder(self.ctx)

    def solve(self) -> Dict[str, Any]:
        # 1. Pre-processing
        self.preprocessor.process()
        if not self.ctx.request.tasks:
            return {"status": "success", "schedule": []}

        # Symmetries
        self.ctx.request.tasks.sort(key=lambda x: (x.W_j, x.Due_Date or "", x.Local_Priority_Boost or 0, x.ID_Task))
        
        try:
            if self.progress_callback: self.progress_callback(20)
        except Exception as _pcb_err:
            logger.warning(f"[PROGRESS_CB] Eccezione ignorata: {_pcb_err}")

        # 2. Model Building
        try:
            self.model_builder.build()
            try:
                if self.progress_callback: self.progress_callback(60)
            except Exception as _pcb_err:
                logger.warning(f"[PROGRESS_CB] Eccezione ignorata: {_pcb_err}")
            
            # 3. Objective Building
            self.objective_builder.build()
            try:
                if self.progress_callback: self.progress_callback(80)
            except Exception as _pcb_err:
                logger.warning(f"[PROGRESS_CB] Eccezione ignorata: {_pcb_err}")
        except Exception as e:
            logger.exception(f"[SOLVER_CRITICAL] Error during model construction: {e}")
            return {"status": "failed", "message": f"Errore costruzione modello: {str(e)}"}

        # 4. Solver Execution
        solver = cp_model.CpSolver()
        timeout = float(self.ctx.request.settings.max_time_in_seconds or 60.0)
        if timeout <= 0: timeout = 60.0
        solver.parameters.max_time_in_seconds = timeout
        solver.parameters.relative_gap_limit = self.ctx.request.settings.relative_gap_limit
        solver.parameters.num_search_workers = settings.NUM_SEARCH_WORKERS
        
        cb = None
        if self.job_id and self.active_check_fn:
            cb = SearchCallback(self.job_id, self.active_check_fn, self.progress_callback, obj_components=self.ctx.obj_components, business_kpis=self.ctx.business_kpis, split_count=self.ctx.split_count)
        
        pt = None
        if self.progress_callback:
            pt = ProgressThread(self.progress_callback, duration=timeout)
            pt.start()

        try:
            status = solver.Solve(self.ctx.model, cb)
        finally:
            if pt: pt.stop()

        # 5. Extract Results
        return self._process_esito(solver, status, cb)

    def _process_esito(self, solver, status, cb) -> Dict[str, Any]:
        wall_time = solver.WallTime()
        has_solution = (status == cp_model.OPTIMAL or status == cp_model.FEASIBLE)
        
        if has_solution:
            completed_ids = [task.ID_Task for t_idx, task in enumerate(self.ctx.request.tasks) if solver.Value(self.ctx.is_completed[t_idx])]
            
            # Log finali diagnosi underfill
            self._log_final_diagnostics(solver)

            return {
                "status": "success",
                "schedule": self._extract_schedule(solver),
                "completed_task_ids": completed_ids,
                "start_date": self.ctx.request.start_date,
                "horizon_days": self.ctx.horizon_days,
                "tasks": self.ctx.request.tasks,
                "buffer_time": self.ctx.request.settings.Buffer_Time,
                "n_max": self.ctx.request.settings.N_max,
                "techs_available": self._calculate_techs_available_per_day()
            }
        
        elif status == cp_model.INFEASIBLE:
            return {"status": "failed", "message": "Problema infeasible."}
        elif not has_solution and (cb is None or cb._solutions_found == 0):
            return {"status": "failed", "message": "Nessuna soluzione trovata entro il tempo limite."}
        else:
            return {"status": "failed", "message": f"Solver terminato con stato: {solver.StatusName(status)}"}

    def _extract_schedule(self, solver):
        schedule = list(self.ctx.pre_fence_schedule)
        n_max = self.ctx.request.settings.N_max
        for d in range(self.ctx.fence_day_index, self.ctx.horizon_days):
            date_str = (self.ctx.start_date + datetime.timedelta(days=d)).strftime("%Y-%m-%d")
            for t_idx, task in enumerate(self.ctx.request.tasks):
                for tech_idx in range(n_max):
                    assigned = self.ctx.tech_task_assigned.get((t_idx, tech_idx, d))
                    if assigned is not None and solver.Value(assigned):
                        hours = solver.Value(self.ctx.tech_task_hours.get((t_idx, tech_idx, d), 0)) / self.ctx.scale
                        if hours > 0:
                            schedule.append({"task_id": task.ID_Task, "technician_id": f"T{tech_idx + 1}", "date": date_str, "hours": round(hours, 2)})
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

    def _log_final_diagnostics(self, solver):
        total_u, total_tu, total_ntu = 0.0, 0.0, 0.0
        n_max = self.ctx.request.settings.N_max
        for d in range(self.ctx.horizon_days):
            for tech_idx in range(n_max):
                if (tech_idx, d) in self.ctx.underfill_vars:
                    total_u += solver.Value(self.ctx.underfill_vars[(tech_idx, d)]) / self.ctx.scale
                    total_tu += solver.Value(self.ctx.terminal_underfill_vars[(tech_idx, d)]) / self.ctx.scale
                    total_ntu += solver.Value(self.ctx.nonterminal_underfill_vars[(tech_idx, d)]) / self.ctx.scale
        logger.info(f"[UNDERFILL_SUMMARY] total={total_u} term={total_tu} nonterm={total_ntu}")

def validate_tasks(tasks, settings_obj, scale):
    ORTOOLS_MAX_INT = 2_000_000_000
    for task in tasks:
        wj_scaled = int(task.W_j * settings_obj.Buffer_Time * scale)
        if wj_scaled > ORTOOLS_MAX_INT: return False
    return True

def solve_planning(request: OptimizationRequest, progress_callback=None, job_id=None, active_check_fn=None) -> Dict[str, Any]:
    if not validate_tasks(request.tasks, request.settings, settings.SOLVER_SCALE):
        return {"status": "failed", "message": "Task overflow rilevato."}
    solver = PlanningSolver(request, progress_callback, job_id, active_check_fn)
    return solver.solve()
