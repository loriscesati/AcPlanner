print("Avvio test importazione totale...")
try:
    import logging
    print("logging OK")
    from fastapi import FastAPI, HTTPException, Query, BackgroundTasks
    print("fastapi OK")
    from pydantic import BaseModel
    print("pydantic OK")
    from core.config import settings
    print("core.config OK")
    from services.job_manager import job_manager, JobStatus
    print("job_manager OK")
    from solver import solve_planning
    print("solver OK")
    from models import OptimizationRequest
    print("models OK")
    print("Importazione totale completata con successo!")
except Exception as e:
    print(f"Errore durante l'importazione: {e}")
    import traceback
    traceback.print_exc()
