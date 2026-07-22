import datetime
import logging
import threading
import time
from typing import Dict, List, Any
from ortools.sat.python import cp_model

from models import OptimizationRequest
from core.config import settings
from services.job_manager import job_manager

logger = logging.getLogger(__name__)

from core.solver.debug_reporter import (
    report_inizio_ottimizzazione,
    report_intermediate_solution,
    report_solver_summary,
    report_deep_solver_analysis
)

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
        self._last_solution_time = time.time()
        self._last_comp_values = {}

    def OnSolutionCallback(self):
        self._solutions_found += 1
        self._last_solution_time = time.time()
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
            kpis_dict = {}
            for name, vars in self._business_kpis.items():
                if isinstance(vars, list):
                    kpi_val = sum(self.Value(v) for v in vars)
                else:
                    kpi_val = self.Value(vars)
                if name.startswith("h_"):
                    kpi_val = round(kpi_val / settings.SOLVER_SCALE, 1)
                kpi_parts.append(f"{name}={kpi_val}")
                kpis_dict[name] = kpi_val

            report_intermediate_solution(
                solutions_found=self._solutions_found,
                wall_time=wall_time,
                obj_val=obj_val,
                curr_comp_values=curr_comp_values,
                kpi_parts=kpi_parts,
                delta_parts=delta_parts
            )

            self._last_obj = obj_val
            self._last_comp_values = curr_comp_values

            # Invia i dati parziali asincroni al job_manager per la UI
            metrics = {
                "solutions_found": self._solutions_found,
                "objective_value": obj_val,
                "wall_time": round(wall_time, 2),
                "kpis": kpis_dict,
                "components": curr_comp_values
            }
            job_manager.update_job(self._job_id, metrics=metrics)
        except Exception as e:
            logger.warning(f"Errore nel logging SearchCallback: {e}")

        if self._check_fn and not self._check_fn(self._job_id):
            logger.info(f"Job {self._job_id} annullato. Interruzione.")
            self.StopSearch()

class ProgressThread(threading.Thread):
    def __init__(self, callback, solver_cb=None, duration=30):
        super().__init__()
        self.callback = callback
        self.solver_cb = solver_cb
        self.duration = max(1, duration)
        self.stop_event = threading.Event()
        self.daemon = True

    def run(self):
        curr_p = 80
        step_time = 0.5  # Controlla l'avanzamento e l'early stopping ogni 0.5 secondi
        start_time = time.time()
        no_improvement_limit = max(20.0, self.duration * 0.25)  # Limite di inattività del solver prima dell'arresto (secondi)

        while not self.stop_event.is_set():
            time.sleep(step_time)
            if self.stop_event.is_set():
                break

            elapsed = time.time() - start_time
            if elapsed >= self.duration:
                break

            # Calcolo avanzamento progress callback se presente
            if self.callback and curr_p < 95:
                step_val = int(elapsed / self.duration * 15)
                new_p = 80 + step_val
                if new_p > curr_p and new_p < 95:
                    curr_p = new_p
                    try:
                        self.callback(curr_p)
                    except:
                        pass

            # Controllo early stopping (no improvement)
            if self.solver_cb and self.solver_cb._solutions_found > 0:
                idle_time = time.time() - self.solver_cb._last_solution_time
                if idle_time >= no_improvement_limit:
                    logger.info(f"[SOLVER] Early stopping attivato: Nessun miglioramento della funzione obiettivo negli ultimi {no_improvement_limit} secondi (miglior score: {self.solver_cb._last_obj}).")
                    self.solver_cb.StopSearch()
                    break

    def stop(self):
        self.stop_event.set()
