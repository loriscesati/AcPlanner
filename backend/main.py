import sys

# Forziamo stdout e stderr a usare la codifica UTF-8 per prevenire crash di codifica 'charmap' su Windows
if sys.stdout is not None and hasattr(sys.stdout, 'reconfigure'):
    try:
        sys.stdout.reconfigure(encoding='utf-8')
    except Exception:
        pass
if sys.stderr is not None and hasattr(sys.stderr, 'reconfigure'):
    try:
        sys.stderr.reconfigure(encoding='utf-8')
    except Exception:
        pass

# pyrefly: ignore [missing-import]
from fastapi import FastAPI, HTTPException, BackgroundTasks
import hashlib
import math
import datetime
import time

last_payload_md5 = None

from core.config import settings
from core.logger import configure_root_logger, get_logger
from services.job_manager import job_manager, JobStatus
from solver import solve_planning
from models import OptimizationRequest, JobStatusResponse, GlobalSettings, SOLVER_SETTINGS_REGISTRY, RecomputeRequest
from core.solver.time_utils import (
    parse_yymm_start_date,
    calculate_date_offset,
    group_workable_days_by_iso_week,
    compute_daily_technician_capacity,
    is_date_workable_pure,
)
from utils import align_schedule_to_matrix, calculate_kpis_python, calculate_gantt_grid_python, perform_sanity_check, BackendConsistencyError

# Configurazione logging centralizzata
configure_root_logger()
logger = get_logger('MAIN')

# Flag globale per attivare/disattivare la telemetria delle risorse (RAM e CPU)
# DISATTIVARE PER PRODUZIONE
ENABLE_TELEMETRY = True

from contextlib import asynccontextmanager
import traceback
# pyrefly: ignore [missing-import]
from fastapi.responses import JSONResponse

@asynccontextmanager
async def lifespan(app: FastAPI):
    if ENABLE_TELEMETRY:
        try:
            from telemetry import ResourceMonitor
            monitor = ResourceMonitor(interval=10)
            monitor.start()
        except Exception as tel_err:
            logger.error(f"[TELEMETRY] Impossibile avviare il monitor delle risorse: {tel_err}")
    yield

app = FastAPI(
    title=settings.PROJECT_NAME,
    version=settings.VERSION,
    lifespan=lifespan,
)

@app.get("/health")
def health_check():
    return {
        "status": "ok",
        "project": settings.PROJECT_NAME,
        "timestamp": datetime.datetime.now().isoformat()
    }

@app.exception_handler(Exception)
async def global_exception_handler(request, exc):
    """Intercetta qualsiasi errore non gestito e logga lo stacktrace completo."""
    error_type = type(exc).__name__
    error_msg = str(exc)
    logger.error(f"[CRASH BACKEND FASTAPI] - Tipo Errore: {error_type} - Messaggio: {error_msg}")
    logger.error(traceback.format_exc())
    return JSONResponse(
        status_code=500,
        content={
            "detail": "Errore interno del server",
            "error_msg": error_msg,
            "error_type": error_type
        },
    )

# Sanity check per confermare l'Exception Handler attivo
logger.info("[OK] Exception Handler Globale configurato e attivo.")


@app.get("/metadata/schema")
def get_settings_schema():
    """Espone OpenAPI JSON Schema di GlobalSettings per frontend."""
    try:
        schema = GlobalSettings.model_json_schema()
    except AttributeError:
        schema = GlobalSettings.schema()
    
    from models import SOLVER_SETTINGS_REGISTRY
    properties = schema.get("properties", {})
    for key, info in SOLVER_SETTINGS_REGISTRY.items():
        if key in properties and "step" in info:
            properties[key]["step"] = info["step"]
    return schema

@app.post("/optimize")
async def optimize_planning(request: OptimizationRequest, background_tasks: BackgroundTasks):
    """Innesca l'ottimizzazione asincrona."""
    global last_payload_md5
    
    # MD5 Logging
    current_payload = request.model_dump_json()
    current_md5 = hashlib.md5(current_payload.encode()).hexdigest()
    is_diff = current_md5 != last_payload_md5
    logger.debug("[JOB_TYPE] type=full")
    last_payload_md5 = current_md5

    # Backend Task State Logging and SSOT Deterministic Preprocessing Profile Calculation
    h_max = request.settings.H_max
    for task in request.tasks:
        profile = task.get_work_profile(h_max)
        logger.info(
            f"[BACKEND_TASK_RECEIVED] taskId={task.ID_Task} is_fixed={task.IsFixed} "
            f"start_date_userj={task.StartDate_User_j} -> "
            f"WorkProfile(days_pieni={profile.days_pieni}, has_residuo={profile.has_residuo}, "
            f"tecnici_residuo={profile.tecnici_residuo})"
        )

    job_id = job_manager.create_job()
    
    def run_optimization(jid: str, req: OptimizationRequest):
        t_start = time.perf_counter()
        try:
            logger.info(f"Avvio background job {jid} per {len(req.tasks)} task")
            
            modifiers_dict = {m.date: m for m in req.capacity_modifiers}
            n_max_req = req.settings.N_max
            workable_eval_count = 0

            def is_date_workable(date_obj, optimization_req=None):
                nonlocal workable_eval_count
                workable_eval_count += 1
                date_str = date_obj.strftime("%Y-%m-%d")
                mod = modifiers_dict.get(date_str)
                if mod and mod.chiusura_aziendale and mod.straordinario and mod.straordinario.num_tecnici > 0:
                    logger.debug("[TRASFERTA_WORKABLE] mode=closed_overtime workable=true")
                return is_date_workable_pure(date_obj, mod, n_max_req)
            
            def report_progress(p):
                job_manager.update_job(jid, progress=p, status=JobStatus.PROCESSING)

            result = solve_planning(
                req, 
                progress_callback=report_progress,
                job_id=jid,
                active_check_fn=job_manager.is_job_active
            )
            
            if result["status"] in ["failed", "INFEASIBLE", "MODEL_INVALID", "TIMEOUT", "UNKNOWN"]:
                job_manager.update_job(
                    jid, 
                    status=result["status"], 
                    error=result.get("message"),
                    infeasibility_hints=result.get("infeasibility_hints")
                )
            else:
                raw_schedule = result["schedule"]
                completed_ids = result.get("completed_task_ids", [])
                formatted = result.get("formatted_results")
                if formatted is not None:
                    logger.debug("[OPTIMIZATION] reused formatted_results")
                else:
                    logger.debug("[OPTIMIZATION] recomputed formatted_results")
                    logger.debug(f"[HMAX_PROGRESS] path=optimize_fallback h_max={req.settings.H_max}")
                    formatted = align_schedule_to_matrix(
                        raw_schedule, 
                        completed_ids, 
                        result["start_date"], 
                        result["horizon_days"],
                        tasks=result.get("tasks"),
                        n_max=result.get("n_max", SOLVER_SETTINGS_REGISTRY["N_max"]["default"]),
                        techs_available=result.get("techs_available", []),
                        h_max=req.settings.H_max
                    )
                # Calcolo working_days_needed e working_days_planned per il payload di risposta
                days_per_task = {}
                for entry in raw_schedule:
                    tid = entry['task_id']
                    d_str = entry['date']
                    if tid not in days_per_task:
                        days_per_task[tid] = set()
                    days_per_task[tid].add(d_str)

                
                # Calcolo progress reale (basato su align_schedule_to_matrix logic)
                # Nota: align_schedule_to_matrix ricalcola queste cose, le replichiamo qui per arricchire il raw_schedule
                ore_fatte_per_task_tot = {}
                for entry in raw_schedule:
                    tid = entry['task_id']
                    ore_fatte_per_task_tot[tid] = ore_fatte_per_task_tot.get(tid, 0) + entry['hours']

                tasks_info = []
                h_max = req.settings.H_max
                
                task_kpi_map = {} # tid -> (needed, planned, is_comp_solver, is_comp_real, prog)

                for t in req.tasks:
                    tid = t.ID_Task
                    wj = t.W_j
                    wd_needed = int(math.ceil(wj / h_max))
                    wd_planned = len(days_per_task.get(tid, set()))
                    
                    # Progress logic
                    target = t.W_j
                    prog = ore_fatte_per_task_tot.get(tid, 0) / target if target > 0 else 0.0
                    is_comp_solver = tid in completed_ids
                    is_comp_real = prog >= 0.99
                    
                    task_kpi_map[tid] = {
                        "working_days_needed": wd_needed,
                        "working_days_planned": wd_planned,
                        "is_completed_solver": is_comp_solver,
                        "is_completed_real": is_comp_real,
                        "progress_real": round(prog, 4)
                    }

                    t_dict = t.model_dump()
                    t_dict.update(task_kpi_map[tid])
                    tasks_info.append(t_dict)
                    
                    assert wd_planned <= wd_needed + 5, f"Task {tid}: over-scheduled {wd_planned} vs {wd_needed}"

                    # AWAY TASK POST-SOLVE DIAGNOSTIC ASSERTION
                    if getattr(t, 'Is_Trasferta', False):
                        planned_dates = days_per_task.get(tid, set())
                        if planned_dates:
                            dates_dt = sorted([datetime.datetime.strptime(d, "%Y-%m-%d") for d in planned_dates])
                            start_dt = dates_dt[0]
                            end_dt = dates_dt[-1]
                            
                            span_len = (end_dt - start_dt).days + 1
                            span_dates = [start_dt + datetime.timedelta(days=i) for i in range(span_len)]
                            
                            all_days_workable = True
                            for sd in span_dates:
                                if not is_date_workable(sd, req):
                                    all_days_workable = False
                                    break
                            
                            profile = t.get_work_profile(h_max)
                            req_days = profile.days_pieni + (1 if profile.has_residuo else 0)
                            
                            consecutive_ok = all_days_workable and (len(span_dates) == req_days)
                            
                            active_days_list = [d.strftime("%Y-%m-%d") for d in dates_dt]
                            span_str = f"{start_dt.strftime('%Y-%m-%d')}..{end_dt.strftime('%Y-%m-%d')}"
                            print(f"[AWAY-ASSERT] task={tid} active_days={active_days_list}", flush=True)
                            print(f"[AWAY-ASSERT] task={tid} span={span_str} all_days_workable={str(all_days_workable).lower()}", flush=True)
                            print(f"[AWAY-ASSERT] task={tid} consecutive_ok={str(consecutive_ok).lower()}", flush=True)
                            
                            if not consecutive_ok:
                                workable_days_in_span = sum(1 for sd in span_dates if is_date_workable(sd, req))
                                planned_days_count = len(dates_dt)
                                logger.error(
                                    f"[AWAY-TRANSFER-FAILURE] task={tid} span={span_str} "
                                    f"workable_in_span={workable_days_in_span} planned_days={planned_days_count}"
                                )
                                raise BackendConsistencyError(
                                    f"Cantiere trasferta {tid}: impossibile garantire la "
                                    f"continuità sulla finestra {span_str}. Verificare chiusure "
                                    f"aziendali e festività nell'intervallo."
                                )

                logger.debug(
                    f"[is_date_workable] modifiers_dict_size={len(modifiers_dict)}, "
                    f"evaluations={workable_eval_count}"
                )

                # Arricchiamo il raw_schedule per ScheduleEntry.fromMap nel frontend
                for entry in raw_schedule:
                    tid = entry['task_id']
                    if tid in task_kpi_map:
                        entry.update(task_kpi_map[tid])

                # Calcolo diagnostiche solver per debug e test manuali (RESULT_DIAGNOSTICS_V2)
                from collections import defaultdict
                
                start_dt = parse_yymm_start_date(result["start_date"])
                h_max = req.settings.H_max
                n_max = req.settings.N_max
                
                capacity_modifiers = {m.date: m for m in req.capacity_modifiers}
                
                workable_days_list = [
                    d for d in range(result["horizon_days"])
                    if is_date_workable_pure(
                        start_dt + datetime.timedelta(days=d),
                        capacity_modifiers.get((start_dt + datetime.timedelta(days=d)).strftime("%Y-%m-%d")),
                        n_max
                    )
                ]
                
                workable_index_map = {d: idx for idx, d in enumerate(workable_days_list)}
                
                task_day_techs = defaultdict(lambda: defaultdict(set))
                for entry in raw_schedule:
                    tid = entry["task_id"]
                    d_offset = calculate_date_offset(start_dt, entry["date"])
                    tech_id = entry["technician_id"]
                    task_day_techs[tid][d_offset].add(tech_id)
                
                task_diagnostics = {}
                for t in req.tasks:
                    tid = t.ID_Task
                    target_j = t.get_cap_tecnici(h_max)
                    
                    days_worked_offsets = sorted(list(task_day_techs[tid].keys()))
                    worked_days_count = len(days_worked_offsets)
                    
                    workable_worked_indices = sorted([workable_index_map[d] for d in days_worked_offsets if d in workable_index_map])
                    blocks_count = 0
                    if workable_worked_indices:
                        blocks_count = 1
                        for idx in range(1, len(workable_worked_indices)):
                            if workable_worked_indices[idx] - workable_worked_indices[idx-1] > 1:
                                blocks_count += 1
                    
                    non_terminal_daily_techs = []
                    terminal_day_techs = None
                    if days_worked_offsets:
                        terminal_day = days_worked_offsets[-1]
                        terminal_day_techs = len(task_day_techs[tid][terminal_day])
                        non_terminal_days = [d for d in days_worked_offsets if d != terminal_day]
                        non_terminal_daily_techs = [len(task_day_techs[tid][d]) for d in non_terminal_days]
                    
                    is_comp_solver = tid in completed_ids
                    is_comp_real = task_kpi_map[tid]["is_completed_real"]
                    
                    task_diagnostics[tid] = {
                        "targetTech": target_j,
                        "workedDays": worked_days_count,
                        "numBlocks": blocks_count,
                        "isCompletedSolver": is_comp_solver,
                        "isCompletedReal": is_comp_real,
                        "nonTerminalDailyTechs": non_terminal_daily_techs,
                        "terminalDayTechs": terminal_day_techs
                    }
                    
                    logger.debug(f"SOLVER_DIAGNOSTICS_TASK task={tid} blocks={blocks_count} target={target_j}")
                
                # Sanity check obbligatorio
                for tid, diag in task_diagnostics.items():
                    assert "colIndex" not in diag, "Sanity check fallito: diag contiene colIndex"
                    assert "col_index" not in diag, "Sanity check fallito: diag contiene col_index"
                    assert "technicianIndex" not in diag, "Sanity check fallito: diag contiene technicianIndex"
                
                # Calcolo metriche globali
                started_tasks = [tid for tid, diag in task_diagnostics.items() if diag["workedDays"] > 0]
                completed_tasks = [tid for tid, diag in task_diagnostics.items() if diag["isCompletedSolver"]]
                tasks_with_multi_block = [tid for tid, diag in task_diagnostics.items() if diag["numBlocks"] > 1]
                
                avg_blocks = 0.0
                if len(started_tasks) > 0:
                    avg_blocks = round(sum(task_diagnostics[tid]["numBlocks"] for tid in started_tasks) / len(started_tasks), 2)
                
                global_diagnostics = {
                    "completedTasks": len(completed_tasks),
                    "startedTasks": len(started_tasks),
                    "tasksWithMultiBlock": len(tasks_with_multi_block),
                    "avgBlocksPerStartedTask": avg_blocks
                }
                
                solver_diagnostics = {
                    "tasks": task_diagnostics,
                    "global": global_diagnostics
                }

                # 1. Saturation and Shortfall
                giornate_tecnici_totali = sum(
                    compute_daily_technician_capacity(
                        start_dt + datetime.timedelta(days=d),
                        capacity_modifiers.get((start_dt + datetime.timedelta(days=d)).strftime("%Y-%m-%d")),
                        n_max
                    )
                    for d in range(result["horizon_days"])
                )
                giornate_lavorate_effettive = sum(len(techs) for tid in task_day_techs for d, techs in task_day_techs[tid].items())
                
                saturation_ratio = round(giornate_lavorate_effettive / giornate_tecnici_totali, 4) if giornate_tecnici_totali > 0 else 0.0
                capacity_shortfall_ratio = round((giornate_tecnici_totali - giornate_lavorate_effettive) / giornate_tecnici_totali, 4) if giornate_tecnici_totali > 0 else 0.0

                # 2. Single and Multi Block
                single_block = sum(1 for diag in task_diagnostics.values() if diag["workedDays"] > 0 and diag["numBlocks"] == 1)
                multi_block = sum(1 for diag in task_diagnostics.values() if diag["numBlocks"] > 1)
                paused_on_workable_days = multi_block

                # 3. Weekend Bridge Count
                count_weekend_bridge_tasks = 0
                for tid, dates in days_per_task.items():
                    if not dates:
                        continue
                    dates_dt = sorted([datetime.datetime.strptime(d, "%Y-%m-%d").date() for d in dates])
                    start_dt_t = dates_dt[0]
                    end_dt_t = dates_dt[-1]
                    span_len_t = (end_dt_t - start_dt_t).days + 1
                    if span_len_t > len(dates):
                        if task_diagnostics[tid]["numBlocks"] == 1:
                            count_weekend_bridge_tasks += 1

                # 4. WEEKS Homogeneity Media Sizes
                weeks_homogeneity = group_workable_days_by_iso_week(start_dt, workable_days_list)

                task_sizes = {}
                for t in req.tasks:
                    profile = t.get_work_profile(h_max)
                    cap = t.get_cap_tecnici(h_max)
                    if cap <= 0:
                        cap = 1
                    vector = [cap] * profile.days_pieni
                    if profile.has_residuo:
                        vector.append(profile.tecnici_residuo)
                    task_sizes[t.ID_Task] = sum(vector)

                # Precalcolo mapping date_str -> d_offset per evitare strptime ripetuti nel ciclo delle settimane
                date_to_offset = {}
                task_offsets_map = {}
                for tid, t_days in days_per_task.items():
                    offsets = []
                    for date_str in t_days:
                        if date_str not in date_to_offset:
                            date_to_offset[date_str] = calculate_date_offset(start_dt, date_str)
                        offsets.append(date_to_offset[date_str])
                    task_offsets_map[tid] = offsets

                week_means = []
                for wk, day_indices in sorted(weeks_homogeneity.items()):
                    day_indices_set = set(day_indices)
                    active_tids_in_week = []
                    for tid in days_per_task:
                        task_offsets = task_offsets_map.get(tid, [])
                        if any(o in day_indices_set for o in task_offsets):
                            active_tids_in_week.append(tid)
                    if active_tids_in_week:
                        m_size = sum(task_sizes[tid] for tid in active_tids_in_week) / len(active_tids_in_week)
                        week_means.append(f"{m_size:.2f}")
                    else:
                        week_means.append("0.00")
                weeks_str = ", ".join(week_means) if week_means else "n/a"

                # 5. Resources Ratios
                n_vans = req.settings.N_vans
                total_vans_available = n_vans * result["horizon_days"]
                tasks_per_day = defaultdict(set)
                for entry in raw_schedule:
                    tasks_per_day[entry["date"]].add(entry["task_id"])
                total_vans_used = sum(len(tids) for tids in tasks_per_day.values())
                van_util_ratio = round(total_vans_used / total_vans_available, 4) if total_vans_available > 0 else 0.0

                total_workable_days = len(workable_days_list)
                workable_days_worked = sum(1 for d in workable_days_list if (start_dt + datetime.timedelta(days=d)).strftime("%Y-%m-%d") in tasks_per_day)
                active_days_ratio = round(workable_days_worked / total_workable_days, 4) if total_workable_days > 0 else 0.0

                # Calcola KPI sul backend
                kpis = result.get("kpis")
                if kpis is not None:
                    logger.debug("[OPTIMIZATION] reused kpis")
                else:
                    logger.debug("[OPTIMIZATION] recomputed kpis")
                    kpis = calculate_kpis_python(
                        req.tasks,
                        raw_schedule,
                        req.settings.N_max,
                        req.settings.N_vans,
                        req.settings.H_max,
                        req.capacity_modifiers,
                        result["start_date"],
                        result["horizon_days"]
                    )

                # Calcola Griglia Gantt sul backend
                gantt_grid = calculate_gantt_grid_python(
                    formatted,
                    req.settings.N_max,
                    req.capacity_modifiers,
                    result["start_date"],
                    result["horizon_days"]
                )

                # Esegui Sanity Check logico
                try:
                    perform_sanity_check(gantt_grid, kpis)
                except BackendConsistencyError as bce:
                    logger.error(f"[SANITY CHECK FAILURE] - {bce.message}")
                    job_manager.update_job(
                        jid,
                        status=JobStatus.FAILED,
                        error=f"Inconsistenza dati calcolati nel backend: {bce.message}"
                    )
                    return

                job_manager.update_job(
                    jid, 
                    status=JobStatus.DONE, 
                    progress=100, 
                    result=raw_schedule,
                    schedule=raw_schedule,
                    formatted_results=formatted,
                    tasks=tasks_info,
                    metrics=result.get("solver_result"),
                    kpis=kpis,
                    gantt_grid=gantt_grid,
                    solverDiagnostics=solver_diagnostics
                )
                logger.debug("[JOB_DIAGNOSTICS] action=update_requested")
        except BackendConsistencyError as bce:
            logger.error(f"[JOB-CONSISTENCY-ERROR] job={jid}: {bce.message}")
            job_manager.update_job(jid, status=JobStatus.FAILED, error=bce.message)
        except Exception as e:
            logger.exception(f"CRITICAL: Fallimento totale del job {jid}")
            job_manager.update_job(jid, status=JobStatus.FAILED, error=f"Errore interno backend: {str(e)}")
        finally:
            worker_elapsed_s = round(time.perf_counter() - t_start, 4)
            job = job_manager.get_job(jid)
            if job and job.get("error") == "Sostituito da un nuovo calcolo.":
                outcome = "superseded"
            elif job and job.get("status"):
                outcome = str(job["status"])
            else:
                outcome = "unknown"
            logger.info(f"[JOB_WORKER_TIMING] outcome={outcome} worker_elapsed_s={worker_elapsed_s:.4f}")

    background_tasks.add_task(run_optimization, job_id, request)
    return {"job_id": job_id, "status": "queued"}

TERMINAL_JOB_STATUSES = {
    JobStatus.DONE,
    JobStatus.FAILED,
    JobStatus.OPTIMAL,
    JobStatus.FEASIBLE,
    JobStatus.INFEASIBLE,
    JobStatus.MODEL_INVALID,
    JobStatus.UNKNOWN,
    "completed",
    "success",
    "TIMEOUT",
    "done",
    "failed",
}

@app.get("/status/{job_id}", response_model=JobStatusResponse, response_model_exclude_none=True)
def get_job_status(job_id: str):
    """Polling endpoint per progresso e risultati con filtro exclude_none e controllo paginazione."""
    job = job_manager.get_job(job_id)
    if not job:
        raise HTTPException(status_code=404, detail="Job non trovato")
    
    if isinstance(job, dict):
        status = job.get("status")
        if status in TERMINAL_JOB_STATUSES:
            response_obj = JobStatusResponse(**job)
        else:
            light_payload = {
                "job_id": job.get("job_id", job_id),
                "status": status or JobStatus.PROCESSING,
                "progress": job.get("progress", 0),
            }
            if job.get("gap") is not None:
                light_payload["gap"] = job.get("gap")
            if job.get("error") is not None:
                light_payload["error"] = job.get("error")
            response_obj = JobStatusResponse(**light_payload)

        res_dict = response_obj.model_dump(exclude_none=True)
        approx_size = len(response_obj.model_dump_json(exclude_none=True).encode("utf-8"))
        logger.debug(f"[POLL_STATUS] job_id={job_id} status={response_obj.status} approx_size_bytes={approx_size}")
        return res_dict
    return job

@app.post("/recompute", response_model=JobStatusResponse, response_model_exclude_none=True)
async def recompute_planning(request: RecomputeRequest):
    """Ricalcola sincronicamente i KPI e la griglia Gantt per uno schedule dato."""
    try:
        raw_schedule = request.schedule

        dates = []
        for e in raw_schedule:
            dates.append(datetime.datetime.strptime(e['date'], "%Y-%m-%d"))

        if not dates:
            horizon_days = 30
        else:
            oldest = min(dates)
            newest = max(dates)
            horizon_days = (newest - oldest).days + 1
            horizon_days = max(30, horizon_days)

        completed_ids = []
        ore_fatte = {}
        for entry in raw_schedule:
            tid = entry['task_id']
            ore_fatte[tid] = ore_fatte.get(tid, 0.0) + entry['hours']

        for t in request.tasks:
            target = t.W_j
            if target > 0 and (ore_fatte.get(t.ID_Task, 0.0) / target) >= 0.99:
                completed_ids.append(t.ID_Task)

        completed_ids = list(set(completed_ids))

        logger.debug(f"[HMAX_PROGRESS] path=recompute h_max={request.settings.H_max}")
        formatted = align_schedule_to_matrix(
            raw_schedule,
            completed_ids,
            request.start_date,
            horizon_days,
            tasks=request.tasks,
            n_max=request.settings.N_max,
            h_max=request.settings.H_max
        )

        days_per_task = {}
        for entry in raw_schedule:
            tid = entry['task_id']
            d_str = entry['date']
            if tid not in days_per_task:
                days_per_task[tid] = set()
            days_per_task[tid].add(d_str)

        task_kpi_map = {}
        tasks_info = []
        for t in request.tasks:
            tid = t.ID_Task
            wj = t.W_j
            wd_needed = int(math.ceil(wj / request.settings.H_max))
            wd_planned = len(days_per_task.get(tid, set()))
            prog = ore_fatte.get(tid, 0.0) / wj if wj > 0 else 0.0
            is_comp_solver = tid in completed_ids
            is_comp_real = prog >= 0.99

            task_kpi_map[tid] = {
                "working_days_needed": wd_needed,
                "working_days_planned": wd_planned,
                "is_completed_solver": is_comp_solver,
                "is_completed_real": is_comp_real,
                "progress_real": round(prog, 4)
            }
            t_dict = t.model_dump()
            t_dict.update(task_kpi_map[tid])
            tasks_info.append(t_dict)

        for entry in raw_schedule:
            tid = entry['task_id']
            if tid in task_kpi_map:
                entry.update(task_kpi_map[tid])

        kpis = calculate_kpis_python(
            request.tasks,
            raw_schedule,
            request.settings.N_max,
            request.settings.N_vans,
            request.settings.H_max,
            request.capacity_modifiers,
            request.start_date,
            horizon_days
        )

        gantt_grid = calculate_gantt_grid_python(
            formatted,
            request.settings.N_max,
            request.capacity_modifiers,
            request.start_date,
            horizon_days
        )

        perform_sanity_check(gantt_grid, kpis)

        response_obj = JobStatusResponse(
            job_id="recompute-sync",
            status="done",
            progress=100,
            result=raw_schedule,
            schedule=raw_schedule,
            formatted_results=formatted,
            tasks=tasks_info,
            kpis=kpis,
            gantt_grid=gantt_grid
        )
        return response_obj.model_dump(exclude_none=True)
    except Exception as e:
        logger.exception("Fallimento durante il ricalcolo sincrono")
        raise HTTPException(status_code=400, detail=f"Errore durante il ricalcolo: {str(e)}")

@app.post("/optimize/stop/{job_id}")
def stop_optimization(job_id: str):
    """Richiede l'interruzione anticipata dell'ottimizzazione per un job attivo, preservando la soluzione corrente."""
    accepted, status = job_manager.stop_job(job_id)
    if status is None:
        raise HTTPException(status_code=404, detail="Job non trovato")
    
    if accepted:
        logger.info(f"[API-STOP] Richiesto stop per job_id={job_id}. Il solutore salverà la soluzione corrente.")
        return {"status": "stopping", "message": "Richiesta di arresto inviata."}
    
    return {"status": status, "message": "Il job non è in esecuzione."}

def find_free_port():
    import socket
    with socket.socket() as s:
        s.bind(('', 0))
        return s.getsockname()[1]

def watch_stdin():
    """Monitora lo stdin per chiudere il processo se il padre (Flutter) muore."""
    import sys
    import os
    import datetime
    import threading
    
    pid = os.getpid()
    print(f"[BACKEND-LIFECYCLE] Started backend PID={pid} at {datetime.datetime.now().isoformat()}", flush=True)

    def _watcher():
        try:
            sys.stdin.read()
        except Exception as e:
            print(f"[BACKEND-LIFECYCLE] Exception in watch_stdin PID={pid}: {e}", flush=True)
        print(f"[BACKEND-LIFECYCLE] STDIN closed for PID={pid} at {datetime.datetime.now().isoformat()} -> invoking os._exit(0)", flush=True)
        os._exit(0)

    t = threading.Thread(target=_watcher, daemon=True)
    t.start()

if __name__ == "__main__":
    # pyrefly: ignore [missing-import]
    import uvicorn
    import logging
    class HealthFilter(logging.Filter):
        def filter(self, record: logging.LogRecord) -> bool:
            return "/health" not in record.getMessage()
    logging.getLogger("uvicorn.access").addFilter(HealthFilter())
    
    # Avvio monitoraggio stdin per auto-suicidio
    watch_stdin()
    # Discovery dinamica della porta per evitare SPOF sulla 8000
    port = find_free_port()
    # Comunichiamo la porta al frontend tramite stdout in modo immediato
    print(f"\nACPLANNER_PORT:{port}", flush=True)
    
    logger.info(f"Avvio server su {settings.API_HOST}:{port}")
    uvicorn.run(
        app, 
        host=settings.API_HOST, 
        port=port,
        log_level="info"
    )
