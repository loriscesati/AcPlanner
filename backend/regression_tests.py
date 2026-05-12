import sys
import os
import datetime
from typing import List, Dict, Any

# Aggiunge la cartella corrente al path per gli import
sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from solver import solve_planning
from models import OptimizationRequest, GlobalSettings, TaskInput, CapacityModifier

def run_scenario(name: str, settings: GlobalSettings, tasks: List[TaskInput], capacity_modifiers: List[CapacityModifier] = []) -> Dict[str, Any]:
    print(f"\n>>> RUNNING SCENARIO: {name}")
    request = OptimizationRequest(
        settings=settings,
        tasks=tasks,
        capacity_modifiers=capacity_modifiers,
        start_date="2605" # Maggio 2026 (YYMM: 26=2026, 05=Maggio)
    )
    
    start_time = datetime.datetime.now()
    result = solve_planning(request)
    duration = (datetime.datetime.now() - start_time).total_seconds()
    
    # Diagnostica DEBUG richiesta
    status = result.get("status", "unknown")
    schedule = result.get("schedule", [])
    error_msg = result.get("message", "")
    print(f"  [DEBUG] Scenario {name}: status={status}, tasks_assigned={len(schedule)}, error={error_msg}")
    
    if status == "failed":
        return {
            "name": name, 
            "status": "failed", 
            "feasible": "NO",
            "error": result.get("message"),
            "duration": duration
        }
    
    # Calcolo metriche
    metrics = calculate_metrics(tasks, schedule, capacity_modifiers, settings)
    metrics["name"] = name
    metrics["duration"] = duration
    metrics["feasible"] = "YES"
    return metrics

def calculate_metrics(tasks: List[TaskInput], schedule: List[Dict[str, Any]], capacity_modifiers: List[CapacityModifier], settings: GlobalSettings) -> Dict[str, Any]:
    task_hours = {}
    task_days = {}
    task_techs = {}
    
    for item in schedule:
        tid = item["task_id"]
        hours = item["hours"]
        date = item["date"]
        tech = item["technician_id"]
        
        task_hours[tid] = task_hours.get(tid, 0.0) + hours
        if tid not in task_days: task_days[tid] = set()
        task_days[tid].add(date)
        if tid not in task_techs: task_techs[tid] = set()
        task_techs[tid].add(tech)

    completed = 0
    stuck = 0
    snf = 0
    total_planned_h = sum(task_hours.values())
    
    for t in tasks:
        actual_h = task_hours.get(t.ID_Task, 0.0)
        target_h = t.W_j * settings.Buffer_Time
        
        is_done = actual_h >= target_h - 0.1
        if is_done:
            completed += 1
        else:
            if actual_h > 0:
                if actual_h / target_h >= 0.7:
                    stuck += 1
                if t.W_j < 60: # MEDIUM_TASK_LIMIT
                    snf += 1

    # Calcolo switch
    switches = 0
    tech_daily_tasks = {}
    for item in schedule:
        key = (item["technician_id"], item["date"])
        if key not in tech_daily_tasks: tech_daily_tasks[key] = []
        tech_daily_tasks[key].append(item["task_id"])
    
    for tasks_list in tech_daily_tasks.values():
        distinct_tasks = len(set(tasks_list))
        if distinct_tasks > 1:
            switches += (distinct_tasks - 1)

    return {
        "completed": completed,
        "total_tasks": len(tasks),
        "stuck": stuck,
        "snf": snf,
        "total_h": round(total_planned_h, 1),
        "avg_days_per_task": round(sum(len(d) for d in task_days.values()) / len(tasks), 2) if tasks else 0,
        "avg_techs_per_task": round(sum(len(t) for t in task_techs.values()) / len(tasks), 2) if tasks else 0,
        "switches": switches,
        "hard_constraints_ok": True
    }

def get_base_settings():
    return GlobalSettings(
        N_max=4,
        N_vans=2,
        max_time_in_seconds=30
    )

def test_suite():
    results = []
    
    # --- SCENARIO 1: Task piccoli e frammentazione ---
    s1_tasks = [
        TaskInput(ID_Task="Small_1", W_j=12.0),
        TaskInput(ID_Task="Small_2", W_j=18.0)
    ]
    # Orizzonte 5 giorni lavorativi (Maggio 01-07). 08+ chiuso (solo giorni lavorativi).
    s1_settings = get_base_settings()
    s1_settings.N_max = 2
    s1_settings.N_vans = 1
    # BUG FIX: Blocchiamo solo i giorni lavorativi dopo il 7 maggio
    s1_modifiers = [
        CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True) 
        for d in range(8, 32)
        if datetime.date(2026, 5, d).weekday() < 5
    ]
    results.append(run_scenario("S1_Small_Tasks", s1_settings, s1_tasks, s1_modifiers))

    # --- SCENARIO 2: Task medi SNF risk ---
    s2_tasks = [
        TaskInput(ID_Task="Med_1", W_j=30.0),
        TaskInput(ID_Task="Med_2", W_j=30.0),
        TaskInput(ID_Task="Med_3", W_j=30.0)
    ]
    # Orizzonte 7 giorni totali (Maggio 01-07). 08+ chiuso (solo giorni lavorativi).
    s2_modifiers = [
        CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True) 
        for d in range(8, 32)
        if datetime.date(2026, 5, d).weekday() < 5
    ]
    results.append(run_scenario("S2_Medium_SNF", get_base_settings(), s2_tasks, s2_modifiers))

    # --- SCENARIO 3: Deadline Conflict ---
    s3_tasks = [
        TaskInput(ID_Task="Urgent", W_j=24.0, Due_Date="2026-05-05"),
        TaskInput(ID_Task="Later", W_j=24.0, Due_Date="2026-05-20")
    ]
    results.append(run_scenario("S3_Deadline_Conflict", get_base_settings(), s3_tasks))

    # --- SCENARIO 4: Preemption Lock ---
    s4_tasks = [
        TaskInput(ID_Task="Locked", W_j=30.0, Preemption_Lock=True)
    ]
    results.append(run_scenario("S4_Preemption_Lock", get_base_settings(), s4_tasks))

    # --- SCENARIO 5: Indisponibilità ---
    s5_tasks = [TaskInput(ID_Task="Task_X", W_j=12.0)]
    s5_modifiers = [
        CapacityModifier(date="2026-05-01", tecnico_indisponibile=4)
    ]
    results.append(run_scenario("S5_Unavailability", get_base_settings(), s5_tasks, s5_modifiers))

    # --- SCENARIO 6: Furgoni e Demo ---
    s6_tasks = [
        TaskInput(ID_Task="Cantiere_A", W_j=12.0),
        TaskInput(ID_Task="Cantiere_B", W_j=12.0),
        TaskInput(ID_Task="Cantiere_C", W_j=12.0),
    ]
    s6_modifiers = [
        CapacityModifier(date="2026-05-04", demo=1)
    ]
    results.append(run_scenario("S6_Vans_Demo", get_base_settings(), s6_tasks, s6_modifiers))

    # --- SCENARIO 7: Priority Boost ---
    s7_tasks = [
        TaskInput(ID_Task="LowPrio_Urgent", W_j=12.0, Due_Date="2026-05-02"),
        TaskInput(ID_Task="HighPrio_Relaxed", W_j=12.0, Due_Date="2026-05-25", Local_Priority_Boost=10.0)
    ]
    results.append(run_scenario("S7_Priority_Boost", get_base_settings(), s7_tasks))

    # --- SCENARIO 8: IsFixed ---
    s8_tasks = [
        TaskInput(ID_Task="Fixed_Task", W_j=12.0, IsFixed=True, StartDateUserj="2026-05-04", Max_Deviation_j=1)
    ]
    results.append(run_scenario("S8_IsFixed", get_base_settings(), s8_tasks))

    print_summary(results)

def print_summary(results):
    print("\n" + "="*85)
    print(f"{'SCENARIO':<25} | {'FEASIBLE':<8} | {'COMP':<4} | {'STUCK':<5} | {'SNF':<3} | {'H_TOT':<6} | {'TIME':<5}")
    print("-" * 85)
    for r in results:
        feasible = r.get("feasible", "NO")
        if r.get("status") == "failed":
            print(f"{r['name']:<25} | {feasible:<8} | - | - | - | - | {r['duration']:.1f}s")
            continue
        print(f"{r['name']:<25} | {feasible:<8} | {r['completed']}/{r['total_tasks']:<2} | {r['stuck']:<5} | {r['snf']:<3} | {r['total_h']:<6} | {r['duration']:.2f}s")
    print("="*85)

if __name__ == "__main__":
    test_suite()
