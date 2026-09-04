import datetime
import logging
import threading
import time
from typing import Dict, List, Any
from ortools.sat.python import cp_model

logger = logging.getLogger(__name__)

class SearchCallback(cp_model.CpSolverSolutionCallback):
    """
    Callback minima e sicura per CP-SAT (thread-safe, no SWIG value calls).
    Mantieni solo contatore soluzioni ed elapsed Python-side per prevenire
    crash di memoria (0xC0000005) su Windows/Python 3.13.
    """
    def __init__(self, job_id=None, check_fn=None, progress_callback=None, obj_components=None, business_kpis=None, split_count=0):
        super().__init__()
        self._job_id = job_id
        self._check_fn = check_fn
        self._progress_callback = progress_callback
        self._solutions_found = 0
        self._start_time = time.time()
        self._last_solution_time = time.time()
        self._last_log_time = 0.0
        self._current_gap = None

    def OnSolutionCallback(self):
        self._solutions_found += 1
        now = time.time()
        self._last_solution_time = now

        # Calcolo del gap relativo MIP in modo sicuro
        try:
            obj = self.ObjectiveValue()
            bound = self.BestObjectiveBound()
            if obj != 0:
                self._current_gap = round((abs(obj - bound) / abs(obj)) * 100.0, 2)
            else:
                self._current_gap = 0.0
            
            # Aggiorna il gap direttamente nel JobManager
            if self._job_id:
                from services.job_manager import job_manager
                job_manager.update_job(self._job_id, gap=self._current_gap)
        except Exception as e:
            # Silenzioso per evitare di spammare log ad ogni soluzione in caso di problemi di binding
            self._current_gap = None

        # Logging thread-safe rate-limited (max 1 log ogni 1.0s)
        if now - self._last_log_time >= 1.0:
            self._last_log_time = now
            wall_time = round(now - self._start_time, 2)
            gap_str = f" gap={self._current_gap:.2f}%" if self._current_gap is not None else ""
            logger.info(f"[SOLVER-INCUMBENT] solution={self._solutions_found} elapsed={wall_time}s{gap_str}")
            print(f"[SOLVER-INCUMBENT] solution={self._solutions_found} elapsed={wall_time}s{gap_str}", flush=True)

        if self._check_fn and not self._check_fn(self._job_id):
            logger.info(f"[SOLVER-CANCEL] Job {self._job_id} cancellato o fermato dall'utente.")
            self.StopSearch()

class ProgressThread(threading.Thread):
    """
    Thread di monitoraggio dell'avanzamento.
    Non invoca StopSearch() in modo asincrono per evitare race condition nativi.
    """
    def __init__(self, callback, solver_cb=None, duration=60):
        super().__init__()
        self.callback = callback
        self.solver_cb = solver_cb
        self.duration = max(1, duration)
        self.stop_event = threading.Event()
        self.daemon = True

    def run(self):
        curr_p = 80
        step_time = 0.5
        start_time = time.time()

        while not self.stop_event.is_set():
            time.sleep(step_time)
            if self.stop_event.is_set():
                break

            elapsed = time.time() - start_time
            if elapsed >= self.duration:
                break

            if self.callback and curr_p < 95:
                step_val = int((elapsed / self.duration) * 15)
                new_p = 80 + step_val
                if 80 < new_p < 95 and new_p > curr_p:
                    curr_p = new_p
                    try:
                        self.callback(curr_p)
                    except Exception:
                        pass

    def stop(self):
        self.stop_event.set()
