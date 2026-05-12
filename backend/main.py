import logging
from fastapi import FastAPI, HTTPException, Query, BackgroundTasks
from pydantic import BaseModel
from typing import List, Dict, Any, Optional
import hashlib

last_payload_md5 = None

from core.config import settings
from services.job_manager import job_manager, JobStatus
from solver import solve_planning
from models import OptimizationRequest
from utils import align_schedule_to_matrix

# Configurazione logging
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)

app = FastAPI(
    title=settings.PROJECT_NAME,
    version=settings.VERSION
)

@app.get("/health")
def health_check():
    """Verifica lo stato del server."""
    return {"status": "ok", "project": settings.PROJECT_NAME}

@app.post("/optimize")
async def optimize_planning(request: OptimizationRequest, background_tasks: BackgroundTasks):
    """Innesca l'ottimizzazione asincrona."""
    global last_payload_md5
    
    # MD5 Logging
    current_payload = request.model_dump_json()
    current_md5 = hashlib.md5(current_payload.encode()).hexdigest()
    is_diff = current_md5 != last_payload_md5
    logger.debug(f"[PAYLOAD_RECEIVED] md5={current_md5} changed={is_diff}")
    logger.debug(f"[PAYLOAD_MAXTIME] solver_received={request.settings.max_time_in_seconds}")
    logger.debug(f"[JOB_TYPE] type={'repair' if request.repair_after_drop else 'full'}")
    last_payload_md5 = current_md5

    # Backend Task State Logging
    for task in request.tasks:
        logger.debug(f"[BACKEND_TASK_RECEIVED] taskId={task.ID_Task} is_fixed={task.IsFixed} start_date_userj={task.StartDate_User_j} preferred_start_date={task.preferredStartDate}")
        if task.preferredStartDate:
            logger.info(f"[REPAIR_REQUEST] taskId={task.ID_Task} preferred_start_date={task.preferredStartDate} is_fixed={task.IsFixed} start_date_user={task.StartDate_User_j}")

    job_id = job_manager.create_job()
    
    def run_optimization(jid: str, req: OptimizationRequest):
        try:
            logger.info(f"Avvio background job {jid} per {len(req.tasks)} task")
            
            def report_progress(p):
                job_manager.update_job(jid, progress=p, status=JobStatus.PROCESSING)

            result = solve_planning(
                req, 
                progress_callback=report_progress,
                job_id=jid,
                active_check_fn=job_manager.is_job_active
            )
            
            if result["status"] == "failed":
                job_manager.update_job(jid, status=JobStatus.FAILED, error=result.get("message"))
            else:
                raw_schedule = result["schedule"]
                completed_ids = result.get("completed_task_ids", [])
                formatted = align_schedule_to_matrix(
                    raw_schedule, 
                    completed_ids, 
                    result["start_date"], 
                    result["horizon_days"],
                    tasks=result.get("tasks"),
                    buffer_time=result.get("buffer_time", 1.0),
                    n_max=result.get("n_max", 10),
                    techs_available=result.get("techs_available", [])
                )
                job_manager.update_job(
                    jid, 
                    status=JobStatus.DONE, 
                    progress=100, 
                    result=raw_schedule,
                    formatted_results=formatted
                )
        except Exception as e:
            logger.exception(f"CRITICAL: Fallimento totale del job {jid}")
            job_manager.update_job(jid, status=JobStatus.FAILED, error=f"Errore interno backend: {str(e)}")

    background_tasks.add_task(run_optimization, job_id, request)
    return {"job_id": job_id, "status": "queued"}

@app.get("/status/{job_id}")
def get_job_status(job_id: str):
    """Polling endpoint per progresso e risultati."""
    job = job_manager.get_job(job_id)
    if not job:
        raise HTTPException(status_code=404, detail="Job non trovato")
    return job

def find_free_port():
    import socket
    with socket.socket() as s:
        s.bind(('', 0))
        return s.getsockname()[1]

def watch_stdin():
    """Monitora lo stdin per chiudere il processo se il padre (Flutter) muore."""
    import sys
    import os
    import threading
    
    def _watcher():
        try:
            # Legge dallo stdin; blocca finché il pipe è aperto.
            sys.stdin.read()
        except:
            pass
        # Se il pipe si chiude, usciamo forzatamente
        os._exit(0)

    t = threading.Thread(target=_watcher, daemon=True)
    t.start()

if __name__ == "__main__":
    import uvicorn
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
