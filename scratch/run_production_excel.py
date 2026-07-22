import sys
import os
import datetime
import pandas as pd

# Add root and backend directories to sys.path
sys.path.append(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.append(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'backend'))

from backend.solver import solve_planning
from backend.models import OptimizationRequest, GlobalSettings, TaskInput, CapacityModifier

def run_production():
    # Read Excel
    file_path = r"C:\Users\loris\Downloads\Giugno.xlsx"
    df = pd.read_excel(file_path)
    
    # Clean ID column: Testo16
    df_clean = df.dropna(subset=['Testo16']).copy()
    
    # TaskInput fields:
    # id: Testo16
    # wJ: Testo43 (convert from minutes to hours: w_j / 60.0)
    # dueDate: Testo37 (format from "2606" or whatever)
    # nMaxLocalJ: Testo72 or default based on hours (since it defaults to None and gets computed in toJson/backend)
    
    tasks = []
    for idx, row in df_clean.iterrows():
        id_task = str(row['Testo16']).strip()
        wj_raw = float(str(row['Testo43']).replace(',', '.'))
        wj_hours = wj_raw / 60.0
        
        # Check if due date is present
        due_date_str = str(row['Testo37']).strip() if pd.notna(row['Testo37']) else None
        if due_date_str == "2606":
            # For June 2026, let's map it to the end of June or keep it as is
            # In the app, the due date formatter might format 2606 to "2026-06-30" or similar.
            # Let's inspect how the app formats due dates.
            # Let's use 2026-06-30 for "2606".
            due_date_str = "2026-06-30"
            
        tasks.append(TaskInput(
            ID_Task=id_task,
            W_j=wj_hours,
            Due_Date=due_date_str,
            # we let the backend calculate the default local n limit
        ))
        
    print(f"Parsed {len(tasks)} tasks from Excel.")
    
    # Global settings from UI
    settings = GlobalSettings(
        N_max=4,
        N_vans=4,
        H_max=6.0,
        Buffer_Time=1.0,
        max_time_in_seconds=90,
        relative_gap_limit=0.05,
        weight_is_started_bonus=700000,
        weight_fragmentation_penalty=-5000
    )
    
    # Start date 2606 -> June 2026
    request = OptimizationRequest(
        settings=settings,
        tasks=tasks,
        capacity_modifiers=[],
        start_date="2606"
    )
    
    print("Executing solve_planning...")
    result = solve_planning(request)
    
    schedule = result.get('schedule', []) if isinstance(result, dict) else getattr(result, 'schedule', [])
    completed_ids = {s['task_id'] for s in schedule} if schedule else set()

    for task in request.tasks:
        if task.ID_Task not in completed_ids:
            h_max = request.settings.H_max
            n_max_local = task.get_cap_tecnici(h_max)
            giorni_necessari = task.W_j / (n_max_local * h_max)
            print(f"[UNSCHEDULED] task={task.ID_Task} "
                  f"hours={task.W_j:.1f} "
                  f"cap={n_max_local} "
                  f"giorni_necessari={giorni_necessari:.1f}")

if __name__ == "__main__":
    run_production()
