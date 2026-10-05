import threading
import logging
import uuid
from typing import Dict, Any, Optional, List

logger = logging.getLogger(__name__)

KEEP_FULL_PAYLOAD_JOBS = 3

class JobStatus:
    QUEUED = "queued"
    PROCESSING = "processing"
    DONE = "done"
    FAILED = "failed"
    OPTIMAL = "OPTIMAL"
    FEASIBLE = "FEASIBLE"
    INFEASIBLE = "INFEASIBLE"
    MODEL_INVALID = "MODEL_INVALID"
    UNKNOWN = "UNKNOWN"

class JobManager:
    def __init__(self):
        self._lock = threading.Lock()
        self.jobs: Dict[str, Dict[str, Any]] = {}
        self.active_job_id: Optional[str] = None
        self.max_jobs_history: int = 100
        self.keep_full_payload_jobs: int = KEEP_FULL_PAYLOAD_JOBS

    def create_job(self) -> str:
        with self._lock:
            # Rimuove i job più vecchi se superiamo il limite di cronologia (escludendo il job attivo corrente)
            if len(self.jobs) >= self.max_jobs_history:
                oldest_keys = list(self.jobs.keys())[:len(self.jobs) - self.max_jobs_history + 1]
                for k in oldest_keys:
                    if k != self.active_job_id:
                        self.jobs.pop(k, None)

            # Se c'è un job attivo, lo segnamo come fallito/annullato
            if self.active_job_id and self.active_job_id in self.jobs:
                if self.jobs[self.active_job_id]["status"] in [JobStatus.QUEUED, JobStatus.PROCESSING]:
                    self.jobs[self.active_job_id]["status"] = JobStatus.FAILED
                    self.jobs[self.active_job_id]["error"] = "Sostituito da un nuovo calcolo."

            job_id = str(uuid.uuid4())
            self.active_job_id = job_id
            self.jobs[job_id] = {
                "job_id": job_id,
                "status": JobStatus.QUEUED,
                "progress": 0,
                "gap": None,
                "result": None,
                "error": None,
                "metrics": None
            }
            logger.debug(f"[JobManager] op=create job_id={job_id} thread_id={threading.get_ident()}")

            # Pruning dei campi pesanti per i job oltre i K più recenti con stato terminale
            all_keys = list(self.jobs.keys())
            candidate_keys = [k for k in all_keys if k != self.active_job_id]
            recent_keys = set(candidate_keys[-self.keep_full_payload_jobs:])
            protected_keys = recent_keys | {self.active_job_id}

            for k in candidate_keys:
                if k not in protected_keys:
                    old_job = self.jobs.get(k)
                    if old_job and not old_job.get("pruned"):
                        st = old_job.get("status")
                        if st not in [JobStatus.QUEUED, JobStatus.PROCESSING]:
                            count_before = len(self.jobs)
                            self.jobs[k] = {
                                "job_id": k,
                                "status": st,
                                "error": old_job.get("error"),
                                "pruned": True
                            }
                            count_after = len(self.jobs)
                            logger.info(
                                f"[JobManager] op=prune job_id={k} status={st} "
                                f"jobs_before={count_before} jobs_after={count_after}"
                            )

            return job_id

    def update_job(self, job_id: str, status: Optional[str] = None, progress: Optional[int] = None, 
                   gap: Optional[float] = None,
                   result: Optional[Any] = None, error: Optional[str] = None, 
                   formatted_results: Optional[Any] = None,
                   infeasibility_hints: Optional[Any] = None,
                   tasks: Optional[List[Dict[str, Any]]] = None,
                   schedule: Optional[List[Dict[str, Any]]] = None,
                   metrics: Optional[Dict[str, Any]] = None,
                   kpis: Optional[Dict[str, Any]] = None,
                   gantt_grid: Optional[List[Dict[str, Any]]] = None,
                   **kwargs):
        with self._lock:
            if job_id in self.jobs:
                if self.jobs[job_id].get("pruned"):
                    logger.debug(f"[JobManager] op=update (ignored pruned) job_id={job_id} thread_id={threading.get_ident()}")
                    return
                if self.jobs[job_id].get("status") == JobStatus.FAILED and self.jobs[job_id].get("error") == "Sostituito da un nuovo calcolo.":
                    logger.debug(f"[JobManager] op=update (ignored superseded) job_id={job_id} thread_id={threading.get_ident()}")
                    return
                if status: self.jobs[job_id]["status"] = status
                if progress is not None: self.jobs[job_id]["progress"] = progress
                if gap is not None: self.jobs[job_id]["gap"] = gap
                if result is not None: self.jobs[job_id]["result"] = result
                if error: self.jobs[job_id]["error"] = error
                if formatted_results is not None: self.jobs[job_id]["formatted_results"] = formatted_results
                if infeasibility_hints is not None: self.jobs[job_id]["infeasibility_hints"] = infeasibility_hints
                if tasks is not None: self.jobs[job_id]["tasks"] = tasks
                if schedule is not None: self.jobs[job_id]["schedule"] = schedule
                if metrics is not None: self.jobs[job_id]["metrics"] = metrics
                if kpis is not None: self.jobs[job_id]["kpis"] = kpis
                if gantt_grid is not None: self.jobs[job_id]["gantt_grid"] = gantt_grid
                for k, v in kwargs.items():
                    if v is not None:
                        self.jobs[job_id][k] = v
                logger.debug(f"[JobManager] op=update job_id={job_id} thread_id={threading.get_ident()}")

    def get_job(self, job_id: str) -> Optional[Dict[str, Any]]:
        with self._lock:
            logger.debug(f"[JobManager] op=read job_id={job_id} thread_id={threading.get_ident()}")
            job = self.jobs.get(job_id)
            return dict(job) if job is not None else None

    def is_job_active(self, job_id: str) -> bool:
        """Verifica se il job è ancora quello correntemente in esecuzione e non è fermato."""
        with self._lock:
            logger.debug(f"[JobManager] op=read(is_active) job_id={job_id} thread_id={threading.get_ident()}")
            job = self.jobs.get(job_id)
            if job and job.get("user_stopped") is True:
                return False
            return self.active_job_id == job_id

    def stop_job(self, job_id: str) -> tuple[bool, Optional[str]]:
        """Richiede l'arresto atomico di un job attivo se in coda o in esecuzione."""
        with self._lock:
            if job_id not in self.jobs:
                logger.debug("[JOB_STOP] outcome=missing")
                return False, None
            job = self.jobs[job_id]
            st = job.get("status")
            if st in [JobStatus.QUEUED, JobStatus.PROCESSING]:
                job["user_stopped"] = True
                logger.debug("[JOB_STOP] outcome=accepted")
                return True, "stopping"
            logger.debug("[JOB_STOP] outcome=already_terminal")
            return False, st

job_manager = JobManager()
