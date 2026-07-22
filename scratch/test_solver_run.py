import sys
import os
import datetime

# Add backend directory to sys.path
sys.path.append(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'backend'))

from solver import solve_planning
from models import OptimizationRequest, GlobalSettings, TaskInput

def run_test():
    # 4 technicians, 4 vans, H_max = 8.0, max_time = 30s
    settings = GlobalSettings(
        N_max=4,
        N_vans=4,
        H_max=8.0,
        max_time_in_seconds=30,
        relative_gap_limit=0.05
    )
    
    # 40 tasks with workloads between 8 and 48 hours
    tasks = []
    for i in range(1, 41):
        # Alternate workloads: 8h, 16h, 24h, 32h, 48h
        w = [8.0, 16.0, 24.0, 32.0, 48.0][i % 5]
        tasks.append(TaskInput(
            ID_Task=f"Task_{i:02d}",
            W_j=w,
            N_max_local_j=2 # Target 2 technicians per task
        ))
        
    request = OptimizationRequest(
        settings=settings,
        tasks=tasks,
        capacity_modifiers=[],
        start_date="2606" # June 2026
    )
    
    print("Avvio solver...")
    start_time = datetime.datetime.now()
    result = solve_planning(request)
    elapsed = (datetime.datetime.now() - start_time).total_seconds()
    print(f"Solver terminato in {elapsed:.2f}s. Stato: {result['status']}")
    
    if result["status"] == "success":
        schedule = result["schedule"]
        print(f"Numero di slot pianificati: {len(schedule)}")
        
        # Raggruppa per giorno
        by_day = {}
        for entry in schedule:
            d = entry["date"]
            by_day.setdefault(d, []).append(entry)
            
        print("\n--- PROGRAMMAZIONE GIORNALIERA ---")
        sorted_days = sorted(by_day.keys())
        for d in sorted_days:
            entries = by_day[d]
            tasks_today = {}
            for e in entries:
                tasks_today.setdefault(e["task_id"], []).append(f"{e['technician_id']}({e['hours']}h)")
            
            task_strs = [f"{tid}: {', '.join(techs)}" for tid, techs in tasks_today.items()]
            num_vans = len(tasks_today)
            num_techs = len(entries)
            print(f"Data: {d} | Tecnici: {num_techs} | Furgoni: {num_vans} | Dettaglio: {'; '.join(task_strs)}")
            
        # Calcolo statistiche
        completed_tasks = result.get("completed_task_ids", [])
        print(f"\nTask completati ({len(completed_tasks)}/40): {completed_tasks}")
    else:
        print(f"Messaggio: {result.get('message')}")

if __name__ == "__main__":
    run_test()
