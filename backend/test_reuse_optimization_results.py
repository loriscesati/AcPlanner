import sys
import os
import json
import logging

sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from models import OptimizationRequest, GlobalSettings, TaskInput, CapacityModifier
from services.job_manager import job_manager, JobStatus
import asyncio
from fastapi import BackgroundTasks
from main import optimize_planning

# Configure logging capture
log_records = []
class ListHandler(logging.Handler):
    def emit(self, record):
        log_records.append(record.getMessage())

handler = ListHandler()
logging.getLogger("acplanner.main").addHandler(handler)
logging.getLogger("acplanner.main").setLevel(logging.DEBUG)

def test_reuse_flow():
    tasks = [
        TaskInput(
            ID_Task="Cantiere_Alpha",
            W_j=16.0,
            Due_Date="2026-05-30"
        ),
        TaskInput(
            ID_Task="Cantiere_Beta",
            W_j=8.0,
            Due_Date="2026-05-30"
        )
    ]
    req = OptimizationRequest(
        start_date="2605",
        horizon_days=31,
        settings=GlobalSettings(
            N_max=6,
            N_vans=4,
            H_max=8.0,
            max_time_in_seconds=60
        ),
        tasks=tasks,
        capacity_modifiers=[]
    )

    async def run_flow():
        bg = BackgroundTasks()
        resp = await optimize_planning(req, bg)
        jid = resp["job_id"]
        await bg()
        return jid

    jid = asyncio.run(run_flow())

    job = job_manager.get_job(jid)
    assert job is not None
    assert job["status"] == JobStatus.DONE, f"Expected DONE, got {job['status']}"

    # Verify that "reused formatted_results" and "reused kpis" appear in logs
    reused_formatted = any("reused formatted_results" in msg for msg in log_records)
    reused_kpis = any("reused kpis" in msg for msg in log_records)

    assert reused_formatted, f"Log did not contain 'reused formatted_results'! Logs: {log_records}"
    assert reused_kpis, f"Log did not contain 'reused kpis'! Logs: {log_records}"

    print("PASS: Verified 'reused' in logs for both formatted_results and kpis!")
    print(f"Job completed successfully: {jid}")

if __name__ == "__main__":
    test_reuse_flow()
