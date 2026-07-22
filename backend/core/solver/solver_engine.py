import datetime
import logging
import threading
import time
from typing import Dict, List, Any
from ortools.sat.python import cp_model

from models import OptimizationRequest
from core.config import settings
from services.job_manager import job_manager

class SolverDebugConfig:
    """Configurazioni di debug per il comportamento del solver."""
    ENABLE_DETERMINISM: bool = True  # Cambiare a False per disattivare prima del rilascio

from core.solver.context import SolverContext
from core.solver.preprocessor import Preprocessor
from core.solver.model_builder import ModelBuilder
from core.solver.objective_builder import ObjectiveBuilder

from core.solver.debug_reporter import report_inizio_ottimizzazione

from core.solver.callbacks import SearchCallback, ProgressThread
from core.solver.validator import SolverValidator, validate_tasks
from core.solver.schedule_extractor import ScheduleExtractor

logger = logging.getLogger(__name__)

class PlanningSolver:
    """Orchestratore dell'ottimizzazione."""

    def __init__(
        self, 
        request: OptimizationRequest, 
        progress_callback=None, 
        job_id=None, 
        active_check_fn=None,
        preprocessor_class=Preprocessor,
        model_builder_class=ModelBuilder,
        objective_builder_class=ObjectiveBuilder
    ):
        self.request = request
        self.progress_callback = progress_callback
        self.job_id = job_id
        self.active_check_fn = active_check_fn
        
        # Inizializzazione Context
        self.ctx = SolverContext(request, cp_model.CpModel(), settings.SOLVER_SCALE)
        
        # Componenti (Dependency Injection)
        self.preprocessor = preprocessor_class(self.ctx)
        self.model_builder = model_builder_class(self.ctx)
        self.objective_builder = objective_builder_class(self.ctx)

    def solve(self) -> Dict[str, Any]:
        # 1. Pre-processing
        self.preprocessor.process()
        if not self.ctx.request.tasks:
            return {"status": "success", "schedule": []}

        # Stampa dettagliata dei dati in ingresso per il debug console
        start_date_str = self.ctx.start_date.strftime("%Y-%m-%d") if self.ctx.start_date else "N/A"
        num_tasks = len(self.ctx.request.tasks)
        num_capacity_modifiers = len(self.ctx.request.capacity_modifiers)
        num_workable_days = len(self.ctx.workable_days)
        
        report_inizio_ottimizzazione(
            start_date_str=start_date_str,
            num_tasks=num_tasks,
            num_workable_days=num_workable_days,
            num_capacity_modifiers=num_capacity_modifiers
        )

        # Gatekeeper Pre-check
        validator = SolverValidator(self.ctx)
        precheck_hints = validator.run_precheck_validation()
        if precheck_hints:
            logger.warning(f"[PRECHECK_INVALID] Gatekeeper bloccante: {precheck_hints}")
            return {
                "status": "MODEL_INVALID",
                "message": "La validazione preventiva ha riscontrato incongruenze logiche/capacità insufficiente.",
                "infeasibility_hints": precheck_hints
            }

        # Verifica preventiva di capacità mensile pari a zero
        if not self.ctx.workable_days:
            return {
                "status": "failed",
                "message": "Capacità produttiva mensile pari a zero. Verifica di non aver impostato chiusure aziendali totali o che ci siano tecnici disponibili nelle date selezionate."
            }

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
            logger.info("[OBJECTIVE] Costruzione funzione obiettivo (3 soft constraints)...")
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
        solver.parameters.max_time_in_seconds = timeout
        solver.parameters.relative_gap_limit = self.ctx.request.settings.relative_gap_limit
        

        # Abilita la ricerca parallela se supportata
        import multiprocessing
        try:
            num_workers = max(2, multiprocessing.cpu_count() - 1)
            solver.parameters.num_search_workers = num_workers
        except Exception:
            solver.parameters.num_search_workers = 2
        
        # Forza determinismo di ricerca su singolo thread e seed fisso se abilitato
        if SolverDebugConfig.ENABLE_DETERMINISM:
            solver.parameters.num_search_workers = 1
            solver.parameters.random_seed = 42
        
        # Abilita il log del progresso se attivo il debug
        solver.parameters.log_search_progress = settings.DEBUG_MODE
        
        # Stampa dei parametri di ricerca
        print("\n" + "═"*60)
        print(" ⚙️ PARAMETRI DI RICERCA CP-SAT")
        print("═"*60)
        print(f"  - Time Limit:               {timeout:.0f} secondi")
        print(f"  - Relative Gap Limit:       {solver.parameters.relative_gap_limit * 100.0:.4f}%")
        print(f"  - Search Workers:           {solver.parameters.num_search_workers} thread attivi")
        print("═"*60, flush=True)

        # Warm start: euristicamente costruiamo uno schedule Greedy in Python per dare un ottimo punto di partenza a CP-SAT
        self.ctx.model.Proto().solution_hint.vars.clear()
        self.ctx.model.Proto().solution_hint.values.clear()

        W = len(self.ctx.workable_days)
        sorted_workable = sorted(self.ctx.workable_days_set)
        n_max = self.ctx.request.settings.N_max
        h_max = self.ctx.request.settings.H_max
        h_max_scaled = int(h_max * self.ctx.scale)

        # Inizializza capacità giornaliera workable
        daily_cap = []
        for d in sorted_workable:
            curr_date = self.ctx.start_date + datetime.timedelta(days=d)
            day_n_lim, _ = self.ctx.get_daily_limits(curr_date, h_max_scaled, n_max)
            daily_cap.append(day_n_lim)

        # Ordina per priorità decrescente e scadenza crescente
        sorted_tasks = sorted(
            enumerate(self.ctx.request.tasks),
            key=lambda x: (-(x[1].Local_Priority_Boost or 0), x[1].Due_Date or "9999-12-31", x[0])
        )

        hint_count = 0
        for t_idx, task in sorted_tasks:
            profile = self.ctx.task_profiles_v2[task.ID_Task]
            days_pieni = profile.days_pieni
            has_residuo = profile.has_residuo

            cap_A = task.get_cap_tecnici(h_max)
            if cap_A <= 0: cap_A = 1
            cap_B = profile.tecnici_residuo if has_residuo else 0

            placed_start = None
            total_req_days = days_pieni + (1 if has_residuo else 0)

            min_s = 0
            max_s = W - total_req_days

            # Limiti dettati da date fisse
            if task.IsFixed and task.fixed_cal_idx is not None:
                max_dev = task.Max_Deviation_j or 0
                min_c = max(0, task.fixed_cal_idx - max_dev)
                max_c = min(self.ctx.horizon_days, task.fixed_cal_idx + max_dev)

                possible_s = []
                for w_idx, d in enumerate(sorted_workable):
                    if min_c <= d <= max_c:
                        possible_s.append(w_idx)
                if possible_s:
                    min_s = min(possible_s)
                    max_s = min(max_s, max(possible_s))

            if max_s >= min_s:
                for s in range(min_s, max_s + 1):
                    # Verifica se c'è capacità in questa finestra
                    feasible = True
                    for offset in range(days_pieni):
                        if s + offset >= W or daily_cap[s + offset] < cap_A:
                            feasible = False
                            break
                    if has_residuo and (s + days_pieni >= W or daily_cap[s + days_pieni] < cap_B):
                        feasible = False

                    if feasible:
                        placed_start = s
                        break

                # Se non c'è spazio perfetto, forzalo comunque (overload temporaneo per dare comunque un hint)
                if placed_start is None:
                    placed_start = min_s

            if placed_start is not None and placed_start <= W - total_req_days:
                # Applica i suggerimenti (is_completed = 1, e le date start_A / start_B)
                self.ctx.model.AddHint(self.ctx.is_completed[t_idx], 1)
                
                start_A_var = self.ctx.start_A_vars.get(t_idx)
                if start_A_var is not None:
                    self.ctx.model.AddHint(start_A_var, placed_start)
                    
                start_B_var = self.ctx.start_B_vars.get(t_idx)
                if start_B_var is not None:
                    self.ctx.model.AddHint(start_B_var, placed_start + days_pieni)

                # Aggiorna capacità fittizia per i cantieri successivi
                for offset in range(days_pieni):
                    daily_cap[placed_start + offset] = max(0, daily_cap[placed_start + offset] - cap_A)
                if has_residuo:
                    daily_cap[placed_start + days_pieni] = max(0, daily_cap[placed_start + days_pieni] - cap_B)
                
                hint_count += 1

        logger.debug(f"[SOLVER] Warm start greedy hint added for {hint_count} tasks")
        
        # Callback creata sempre per permettere l'early stopping ed il logging
        cb = SearchCallback(
            self.job_id,
            self.active_check_fn,
            self.progress_callback,
            obj_components=self.ctx.obj_components,
            business_kpis=self.ctx.business_kpis,
            split_count=self.ctx.split_count
        )
        
        # Thread di monitoraggio sempre attivo per gestire inattività ed avanzamento progressivo
        pt = ProgressThread(self.progress_callback, solver_cb=cb, duration=timeout)
        pt.start()

        try:
            status = solver.Solve(self.ctx.model, cb)
        finally:
            pt.stop()

        # Valuta e traccia le componenti dell'obiettivo se presente una soluzione valida
        if status in (cp_model.OPTIMAL, cp_model.FEASIBLE):
            try:
                from objective_tracker import log_objective_values
                log_objective_values(solver, self.ctx)
            except Exception as tracker_err:
                logger.warning(f"[OBJECTIVE_TRACKER] Errore nel tracciamento dell'obiettivo: {tracker_err}")

        # 5. Extract Results
        extractor = ScheduleExtractor(self.ctx)
        return extractor.process_esito(solver, status, cb)

def solve_planning(
    request: OptimizationRequest, 
    progress_callback=None, 
    job_id=None, 
    active_check_fn=None,
    preprocessor_class=Preprocessor,
    model_builder_class=ModelBuilder,
    objective_builder_class=ObjectiveBuilder
) -> Dict[str, Any]:
    if not validate_tasks(request.tasks, request.settings, settings.SOLVER_SCALE):
        return {"status": "failed", "message": "Task overflow rilevato."}
    solver = PlanningSolver(
        request, 
        progress_callback, 
        job_id, 
        active_check_fn,
        preprocessor_class=preprocessor_class,
        model_builder_class=model_builder_class,
        objective_builder_class=objective_builder_class
    )
    return solver.solve()
