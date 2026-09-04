import uuid
from typing import Dict, Any, Optional, List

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
        self.jobs: Dict[str, Dict[str, Any]] = {}
        self.active_job_id: Optional[str] = None
        self.max_jobs_history: int = 100

    def create_job(self) -> str:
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
                   gantt_grid: Optional[List[Dict[str, Any]]] = None):
        if job_id in self.jobs:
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

    def get_job(self, job_id: str) -> Optional[Dict[str, Any]]:
        return self.jobs.get(job_id)

    def is_job_active(self, job_id: str) -> bool:
        """Verifica se il job è ancora quello correntemente in esecuzione e non è fermato."""
        job = self.jobs.get(job_id)
        if job and job.get("user_stopped") is True:
            return False
        return self.active_job_id == job_id

job_manager = JobManager()
