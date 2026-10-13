import datetime
import logging
import threading
import time
from typing import Dict, List, Any
from ortools.sat.python import cp_model

from models import OptimizationRequest, SOLVER_SETTINGS_REGISTRY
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

import os
print(
    f"[SOLVER-ENGINE-LOADED] file={__file__} pid={os.getpid()} cwd={os.getcwd()}",
    flush=True,
)

MAX_MODEL_COMBINATIONS = 200_000   # task attivi × giorni lavorabili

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

    def _validate_pre_builder(self) -> List[str]:
        """
        Validazione pre-builder per verificare gli invarianti dati prima della costruzione del modello CP-SAT.
        Evita che dati di input non validi o non mappati giungano al builder sollevando TypeError (int + None).
        """
        errors = []

        # Controllo dimensionale preventivo del modello
        tasks_attive = [t for t in self.ctx.request.tasks if t.W_j > 0]
        giorni_lavorabili = self.ctx.workable_days
        estimated = len(tasks_attive) * len(giorni_lavorabili)

        logger.info(
            f"[PRE-BUILDER] Dimension check: active_tasks={len(tasks_attive)} "
            f"workable_days={len(giorni_lavorabili)} estimated_combinations={estimated} "
            f"limit={MAX_MODEL_COMBINATIONS}"
        )

        if estimated > MAX_MODEL_COMBINATIONS:
            errors.append(
                f"PRECHECK_INVALID [model_size]: modello troppo grande "
                f"({estimated} combinazioni cantiere-giorno, limite "
                f"{MAX_MODEL_COMBINATIONS}). Ridurre l'orizzonte o il numero "
                f"di cantieri."
            )
        for task in self.ctx.request.tasks:
            pt = self.ctx.get_processed_task(task)
            if pt is None:
                logger.error(f"[PRE-BUILDER-INVALID] task_id={task.ID_Task} reason=PROCESSED_TASK_NONE")
                errors.append(f"PRECHECK_INVALID [processed_task]: Task {task.ID_Task} non possiede record preprocessato valido (pt is None).")
                continue

            profile = self.ctx.task_profiles_v2.get(task.ID_Task)
            duration = (profile.days_pieni if profile else 0) + (1 if (profile and profile.has_residuo) else 0)
            
            if task.W_j <= 0:
                logger.info(f"[PRE-BUILDER] task_id={task.ID_Task} W_j={task.W_j} skip: zero hours, nessun intervallo CP-SAT generato")
            elif task.W_j > 0 and duration <= 0:
                logger.error(
                    f"[PRE-BUILDER-INVALID] task_id={task.ID_Task} reason=DURATION_ZERO "
                    f"fixed_date={task.StartDate_User_j} preferred_date={task.StartDate_User_j} deadline={task.Due_Date} "
                    f"fixed_start_idx={pt.fixed_cal_idx} preferred_cal_idx={pt.preferred_cal_idx} deadline_cal_idx={pt.due_cal_idx} "
                    f"duration_days={duration} horizon_start_idx=0 horizon_end_idx={self.ctx.horizon_days - 1}"
                )
                errors.append(f"PRECHECK_INVALID [task_duration]: Task {task.ID_Task} ha durata nullo o non valida.")

            if task.IsFixed and task.StartDate_User_j:
                if pt.fixed_cal_idx is None:
                    logger.error(
                        f"[PRE-BUILDER-INVALID] task_id={task.ID_Task} reason=FIXED_START_UNMAPPABLE "
                        f"fixed_date={task.StartDate_User_j} preferred_date={task.StartDate_User_j} deadline={task.Due_Date} "
                        f"fixed_start_idx={pt.fixed_cal_idx} preferred_cal_idx={pt.preferred_cal_idx} deadline_cal_idx={pt.due_cal_idx} "
                        f"duration_days={duration} horizon_start_idx=0 horizon_end_idx={self.ctx.horizon_days - 1}"
                    )
                    errors.append(
                        f"PRECHECK_INVALID [fixed_start]: Task {task.ID_Task}: "
                        f"data d'inizio fissa {task.StartDate_User_j.split('T')[0]} non mappabile ad un giorno lavorativo valido dell'orizzonte."
                    )
        return errors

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
            msg = "Capacità produttiva mensile pari a zero. Verifica di non aver impostato chiusure aziendali totali o che ci siano tecnici disponibili nelle date selezionate."
            return {
                "status": "MODEL_INVALID",
                "message": msg,
                "infeasibility_hints": [msg]
            }

        # Symmetries
        self.ctx.request.tasks.sort(key=lambda x: (x.W_j, x.Due_Date or "", x.Local_Priority_Boost or 0, x.ID_Task))
        
        try:
            if self.progress_callback: self.progress_callback(20)
        except Exception as _pcb_err:
            logger.warning(f"[PROGRESS_CB] Eccezione ignorata: {_pcb_err}")

        # 2. Model Building
        pre_builder_errors = self._validate_pre_builder()
        if pre_builder_errors:
            logger.warning(f"[PRECHECK_INVALID] Validazione pre-builder fallita: {pre_builder_errors}")
            return {
                "status": "MODEL_INVALID",
                "message": "La validazione preventiva dei dati ha riscontrato parametri di data non mappabili.",
                "infeasibility_hints": pre_builder_errors
            }

        logger.info("[BUILD-PHASE] ENTER model_builder")
        print("[BUILD-PHASE] ENTER model_builder", flush=True)
        try:
            self.model_builder.build()
            logger.info("[BUILD-PHASE] EXIT model_builder")
            print("[BUILD-PHASE] EXIT model_builder", flush=True)

            # Sanity check: nessun intervallo per task W_j <= 0 e corrispondenza task modellati
            tasks_with_intervals = set(self.ctx.interval_A_vars.keys()) | set(self.ctx.interval_A3_vars.keys())
            for t_idx, task in enumerate(self.ctx.request.tasks):
                if task.W_j <= 0:
                    assert t_idx not in tasks_with_intervals, (
                        f"Sanity check fallito: intervallo CP-SAT creato per task {task.ID_Task} con W_j <= 0"
                    )
            expected_modeled_count = sum(1 for t in self.ctx.request.tasks if t.W_j > 0)
            assert len(tasks_with_intervals) == expected_modeled_count, (
                f"Sanity check fallito: task modellati ({len(tasks_with_intervals)}) != task con W_j > 0 ({expected_modeled_count})"
            )
            try:
                if self.progress_callback: self.progress_callback(60)
            except Exception as _pcb_err:
                logger.warning(f"[PROGRESS_CB] Eccezione ignorata: {_pcb_err}")
        except Exception as e:
            import os, traceback
            trace_str = traceback.format_exc()
            logger.error(
                "[SOLVER_CRITICAL] Error during model_builder.build(): %s\n[BACKEND-PROCESS-INFO] __file__=%s cwd=%s pid=%s\n[MODEL-BUILD-TRACEBACK]\n%s",
                e, __file__, os.getcwd(), os.getpid(), trace_str
            )
            print(f"[MODEL-BUILD-TRACEBACK] debug_phase=model_builder\n{trace_str}", flush=True)
            return {
                "status": "failed",
                "message": f"Errore costruzione modello (model_builder): {str(e)}",
                "debug_phase": "model_builder",
                "debug_traceback": trace_str
            }

        # 3. Objective Building
        logger.info("[BUILD-PHASE] ENTER objective_builder")
        print("[BUILD-PHASE] ENTER objective_builder", flush=True)
        try:
            logger.info("[OBJECTIVE] Costruzione funzione obiettivo (3 soft constraints)...")
            self.objective_builder.build()
            logger.info("[BUILD-PHASE] EXIT objective_builder")
            print("[BUILD-PHASE] EXIT objective_builder", flush=True)
            try:
                if self.progress_callback: self.progress_callback(80)
            except Exception as _pcb_err:
                logger.warning(f"[PROGRESS_CB] Eccezione ignorata: {_pcb_err}")
        except Exception as e:
            import os, traceback
            trace_str = traceback.format_exc()
            logger.error(
                "[SOLVER_CRITICAL] Error during objective_builder.build(): %s\n[BACKEND-PROCESS-INFO] __file__=%s cwd=%s pid=%s\n[MODEL-BUILD-TRACEBACK]\n%s",
                e, __file__, os.getcwd(), os.getpid(), trace_str
            )
            print(f"[MODEL-BUILD-TRACEBACK] debug_phase=objective_builder\n{trace_str}", flush=True)
            return {
                "status": "failed",
                "message": f"Errore costruzione modello (objective_builder): {str(e)}",
                "debug_phase": "objective_builder",
                "debug_traceback": trace_str
            }

        # 4. Solver Execution
        # Log diagnostico di ambiente (Python, OR-Tools, Architettura)
        import sys, platform, ortools
        env_msg = f"[ENV] Python={sys.version.split()[0]} Arch={platform.architecture()[0]} OR-Tools={ortools.__version__}"
        logger.info(env_msg)
        print(env_msg, flush=True)

        solver = cp_model.CpSolver()
        default_timeout = float(SOLVER_SETTINGS_REGISTRY["max_time_in_seconds"]["default"])
        timeout = float(self.ctx.request.settings.max_time_in_seconds or default_timeout)
        solver.parameters.max_time_in_seconds = timeout
        solver.parameters.relative_gap_limit = self.ctx.request.settings.relative_gap_limit
        
        # In modalità deterministica e sicura per callback SWIG (senza race-condition 0xC0000005)
        solver.parameters.num_search_workers = 1
        if SolverDebugConfig.ENABLE_DETERMINISM:
            solver.parameters.random_seed = 42
        
        # Abilita il log del progresso se attivo il debug
        solver.parameters.log_search_progress = settings.DEBUG_MODE
        
        # Stampa dei parametri di ricerca
        print("\n" + "="*60)
        print(" [SOLVER] PARAMETRI DI RICERCA CP-SAT")
        print("="*60)
        print(f"  - Time Limit:               {timeout:.0f} secondi")
        print(f"  - Relative Gap Limit:       {solver.parameters.relative_gap_limit * 100.0:.4f}%")
        print(f"  - Search Workers:           {solver.parameters.num_search_workers} thread attivo (single-threaded safe)")
        print("="*60, flush=True)

        # Validazione formale del modello CP-SAT prima della chiamata al solver
        val_err = self.ctx.model.Validate()
        if val_err:
            logger.error(f"[MODEL-VALIDATION] INVALID: {val_err}")
            print(f"[MODEL-VALIDATION] INVALID: {val_err}", flush=True)
            return {
                "status": "MODEL_INVALID",
                "message": f"Errore validazione modello: {val_err}",
                "infeasibility_hints": [f"[MODEL-VALIDATION] INVALID: {val_err}"]
            }

        cb = SearchCallback(
            self.job_id,
            self.active_check_fn,
            self.progress_callback,
            obj_components=self.ctx.obj_components,
            business_kpis=self.ctx.business_kpis,
            split_count=self.ctx.split_count
        )
        
        pt_thread = ProgressThread(self.progress_callback, solver_cb=cb, duration=timeout)
        pt_thread.start()

        start_solve_time = time.time()
        logger.info("[SOLVE] ENTER")
        
        model_proto = self.ctx.model.Proto()
        num_vars = len(model_proto.variables)
        num_constraints = len(model_proto.constraints)
        stats_msg = (
            f"[SOLVER-MODEL-STATS] num_variables={num_vars} num_constraints={num_constraints} "
            f"workers={solver.parameters.num_search_workers} timeout={timeout}s"
        )
        logger.info(stats_msg)
        print(stats_msg, flush=True)
        print(f"[SOLVER-ENV-CHECK] Python: {sys.version}, OR-Tools: {ortools.__version__}", flush=True)
        print("[CRASH-MARKER] 1. PRE-SOLVE: calling solver.Solve(...)", flush=True)

        try:
            status = solver.Solve(self.ctx.model, cb)
            print(f"[CRASH-MARKER] 2. POST-SOLVE: returned from solver.Solve(...) status={status}", flush=True)
        finally:
            pt_thread.stop()

        try:
            elapsed_solve = round(time.time() - start_solve_time, 2)
            status_name = solver.StatusName(status) if hasattr(solver, "StatusName") else str(status)
            model_val = self.ctx.model.Validate()
            obj_val = solver.ObjectiveValue() if status in (cp_model.OPTIMAL, cp_model.FEASIBLE) else "N/A"
            bound_val = solver.BestObjectiveBound() if status in (cp_model.OPTIMAL, cp_model.FEASIBLE) else "N/A"
            sols_cnt = cb._solutions_found if cb else 0

            diag_msg = (
                f"[RAW-SOLVER-DIAGNOSTIC] raw_status={status} status_name={status_name} "
                f"model_validate='{model_val}' objective={obj_val} best_bound={bound_val} "
                f"solutions_found={sols_cnt} elapsed={elapsed_solve}s"
            )
            logger.info(diag_msg)
            print(diag_msg, flush=True)

            print("[CRASH-MARKER] 3. PRE-POSTPROCESS", flush=True)
            logger.info("[POSTPROCESS] ENTER")
            if status in (cp_model.OPTIMAL, cp_model.FEASIBLE):
                try:
                    from objective_tracker import log_objective_values
                    log_objective_values(solver, self.ctx)
                except Exception as tracker_err:
                    logger.warning(f"[OBJECTIVE_TRACKER] Errore nel tracciamento dell'obiettivo: {tracker_err}")
            print("[CRASH-MARKER] 4. POST-POSTPROCESS", flush=True)

            print("[CRASH-MARKER] 5. PRE-EXTRACTOR", flush=True)
            extractor = ScheduleExtractor(self.ctx)
            result = extractor.process_esito(solver, status, cb)
            print(f"[CRASH-MARKER] 6. POST-EXTRACTOR result_status={result.get('status')}", flush=True)

            return result
        except Exception as post_solve_err:
            import traceback
            trace_str = traceback.format_exc()
            logger.error(f"[SOLVER-POST-SOLVE-INTERCEPTOR] Eccezione intercettata post-solve: {post_solve_err}\n{trace_str}")
            return {
                "status": "UNKNOWN" if status != cp_model.INFEASIBLE else "INFEASIBLE",
                "message": f"Errore post-solve del motore di calcolo: {str(post_solve_err)}",
                "infeasibility_hints": [f"Errore di estrazione esito: {str(post_solve_err)}"]
            }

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
        return {"status": "MODEL_INVALID", "message": "Task overflow rilevato.", "infeasibility_hints": ["Task overflow rilevato."]}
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
