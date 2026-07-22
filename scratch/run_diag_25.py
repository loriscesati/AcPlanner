import sys
import os
import datetime

# Add backend directory to sys.path
sys.path.append(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'backend'))

from solver import solve_planning
from models import OptimizationRequest, GlobalSettings, TaskInput

def run_test():
    settings = GlobalSettings(
        N_max=4,
        N_vans=4,
        H_max=8.0,
        max_time_in_seconds=30,
        relative_gap_limit=0.05
    )
    
    tasks = []
    for i in range(1, 26):
        w = [8.0, 16.0, 24.0, 32.0, 48.0][i % 5]
        tasks.append(TaskInput(
            ID_Task=f"Task_{i:02d}",
            W_j=w,
            N_max_local_j=2
        ))
        
    request = OptimizationRequest(
        settings=settings,
        tasks=tasks,
        capacity_modifiers=[],
        start_date="2606" # June 2026 (30 days, or horizon days 31?)
    )
    
    result = solve_planning(request)

if __name__ == "__main__":
    run_test()
