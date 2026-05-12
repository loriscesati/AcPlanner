import uuid
from typing import Dict, Any, Optional

class JobStatus:
    QUEUED = "queued"
    PROCESSING = "processing"
    DONE = "done"
    FAILED = "failed"

class JobManager:
    def __init__(self):
        self.jobs: Dict[str, Dict[str, Any]] = {}
        self.active_job_id: Optional[str] = None

    def create_job(self) -> str:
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
            "result": None,
            "error": None
        }
        return job_id

    def update_job(self, job_id: str, status: Optional[str] = None, progress: Optional[int] = None, 
                   result: Optional[Any] = None, error: Optional[str] = None, 
                   formatted_results: Optional[Any] = None):
        if job_id in self.jobs:
            if status: self.jobs[job_id]["status"] = status
            if progress is not None: self.jobs[job_id]["progress"] = progress
            if result is not None: self.jobs[job_id]["result"] = result
            if error: self.jobs[job_id]["error"] = error
            if formatted_results is not None: self.jobs[job_id]["formatted_results"] = formatted_results

    def get_job(self, job_id: str) -> Optional[Dict[str, Any]]:
        return self.jobs.get(job_id)

    def is_job_active(self, job_id: str) -> bool:
        """Verifica se il job è ancora quello correntemente in esecuzione."""
        return self.active_job_id == job_id

job_manager = JobManager()
