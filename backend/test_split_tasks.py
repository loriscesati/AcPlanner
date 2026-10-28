import sys
import os
import datetime

# Aggiunge la cartella corrente al path per gli import
sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from solver import solve_planning
from models import OptimizationRequest, GlobalSettings, TaskInput, CapacityModifier

def test_split_tasks_sequencing():
    print("\n>>> TESTING SPLIT TASKS SEQUENCING & DEPRIORITIZATION")
    
    # 1. Configurazione Settings: 2 Tecnici, 1 Furgone, 8h max
    settings = GlobalSettings(
        N_max=2,
        N_vans=1,
        H_max=8.0,
        max_time_in_seconds=60
    )
    
    # 2. Definiamo i task:
    # - SplitTask suddiviso manualmente in SplitTask_A da 20 ore e SplitTask_B da 40 ore
    # - Altri due task standard "Standard_1" (6h) e "Standard_2" (6h)
    tasks = [
        TaskInput(ID_Task="SplitTask_A", W_j=20.0),
        TaskInput(ID_Task="SplitTask_B", W_j=40.0),
        TaskInput(ID_Task="Standard_1", W_j=6.0),
        TaskInput(ID_Task="Standard_2", W_j=6.0)
    ]
    
    # Riduciamo l'orizzonte impostando una chiusura aziendale dal giorno 15 in poi per mantenere veloce il test
    capacity_modifiers = [
        CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True)
        for d in range(15, 32)
        if datetime.date(2026, 5, d).weekday() < 5
    ]
    
    request = OptimizationRequest(
        settings=settings,
        tasks=tasks,
        capacity_modifiers=capacity_modifiers,
        start_date="2605" # Maggio 2026
    )
    
    result = solve_planning(request)
    
    status = result.get("status", "unknown")
    schedule = result.get("schedule", [])
    print(f"Solver Status: {status}")
    print("Schedule:")
    for item in sorted(schedule, key=lambda x: (x["date"], x["technician_id"])):
        print(f"  {item['date']} - {item['technician_id']}: {item['task_id']} ({item['hours']}h)")
        
    assert status in ["success", "OPTIMAL", "FEASIBLE"], f"Solver failed with message: {result.get('message')}"
    
    # Raggruppiamo i giorni di assegnamento per ciascun task
    task_dates = {}
    for item in schedule:
        tid = item["task_id"]
        date_dt = datetime.datetime.strptime(item["date"], "%Y-%m-%d")
        if tid not in task_dates:
            task_dates[tid] = []
        task_dates[tid].append(date_dt)
        
    # Verifichiamo il sequenziamento per i task splittati
    if "SplitTask_A" in task_dates and "SplitTask_B" in task_dates:
        min_date_b = min(task_dates["SplitTask_B"])
        max_date_a = max(task_dates["SplitTask_A"])
        
        print(f"\nVerifica Sequenziamento:")
        print(f"  SplitTask_A ultimo giorno di lavoro: {max_date_a.strftime('%Y-%m-%d')}")
        print(f"  SplitTask_B primo giorno di lavoro: {min_date_b.strftime('%Y-%m-%d')}")
        
        # SplitTask_B deve iniziare nello stesso giorno o dopo rispetto alla fine di SplitTask_A
        assert min_date_b >= max_date_a, "ERRORE: SplitTask_B inizia prima del giorno di completamento di SplitTask_A!"
        print("  => SUCCESS: SplitTask_B inizia rigorosamente dopo o lo stesso giorno della fine di SplitTask_A!")
    else:
        print("  => WARNING: SplitTask_A o SplitTask_B non pianificati.")
        
    print("\nTEST SPLIT TASKS COMPLETATO CON SUCCESSO!")

def test_split_tasks_brackets_sequencing():
    print("\n>>> TESTING SPLIT TASKS BRACKETS SEQUENCING")
    
    settings = GlobalSettings(
        N_max=2,
        N_vans=1,
        H_max=8.0,
        max_time_in_seconds=60
    )
    
    # 1. Task splittato in due parti con formato parentesi
    # 2. Entrambe pianificabili nello stesso orizzonte
    tasks = [
        TaskInput(ID_Task="BracketsTask [1/2]", W_j=20.0),
        TaskInput(ID_Task="BracketsTask [2/2]", W_j=40.0),
        TaskInput(ID_Task="Standard_1", W_j=6.0)
    ]
    
    capacity_modifiers = [
        CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True)
        for d in range(15, 32)
        if datetime.date(2026, 5, d).weekday() < 5
    ]
    
    request = OptimizationRequest(
        settings=settings,
        tasks=tasks,
        capacity_modifiers=capacity_modifiers,
        start_date="2605"
    )
    
    result = solve_planning(request)
    
    status = result.get("status", "unknown")
    schedule = result.get("schedule", [])
    print(f"Solver Status: {status}")
    
    task_dates = {}
    for item in schedule:
        tid = item["task_id"]
        date_dt = datetime.datetime.strptime(item["date"], "%Y-%m-%d")
        if tid not in task_dates:
            task_dates[tid] = []
        task_dates[tid].append(date_dt)
        
    passed = False
    start_a = -1
    end_a = -1
    start_b = -1
    end_b = -1
    
    # Sanity check: A e B restano task distinti
    id_a = "BracketsTask [1/2]"
    id_b = "BracketsTask [2/2]"
    assert id_a != id_b, "I task A e B non sono distinti!"
    
    if id_a in task_dates and id_b in task_dates:
        start_date_dt = datetime.datetime(2026, 5, 1)
        
        days_a = [(d - start_date_dt).days for d in task_dates[id_a]]
        days_b = [(d - start_date_dt).days for d in task_dates[id_b]]
        
        start_a = min(days_a)
        end_a = max(days_a) + 1  # end exclusive
        start_b = min(days_b)
        end_b = max(days_b) + 1  # end exclusive
        
        # Sanity check: end_a <= start_b
        assert end_a <= start_b, f"ERRORE: B inizia prima della fine di A! end_a={end_a}, start_b={start_b}"
        passed = True
        
    final_status = "OK" if passed else "WARNING"
    
    print(f"[SPLIT-SEQ-TEST] case=manual_split_precedence")
    print(f"[SPLIT-SEQ-TEST] start_a={start_a} end_a={end_a} start_b={start_b} end_b={end_b}")
    print(f"[SPLIT-SEQ-TEST] passed={str(passed).lower()}")
    print(f"[SPLIT-SEQ-TEST] final_status={final_status}")
    
    assert passed, "Il test sul sequenziamento dello split manuale con parentesi ha fallito."
    print(">>> TEST SPLIT TASKS BRACKETS COMPLETATO CON SUCCESSO!")

def test_solver_settings_schema_drift():
    print("\n>>> TESTING SOLVER TUNING SCHEMA DRIFT / INTEGRITY")
    from models import SOLVER_SETTINGS_REGISTRY, GlobalSettings
    
    # 1. Verify that all fields in GlobalSettings exist in SOLVER_SETTINGS_REGISTRY
    schema_fields = GlobalSettings.model_fields.keys()
    for field in schema_fields:
        assert field in SOLVER_SETTINGS_REGISTRY, f"Field '{field}' defined in GlobalSettings is missing from SOLVER_SETTINGS_REGISTRY"
    
    # 2. Verify that all visible, non-deprecated keys in the registry are in the schema
    for key, val in SOLVER_SETTINGS_REGISTRY.items():
        if val.get("visible_in_ui") and not val.get("deprecated"):
            assert key in schema_fields, f"Registry key '{key}' is marked visible but missing from GlobalSettings schema fields"
            
    print(">>> TEST SOLVER TUNING SCHEMA DRIFT COMPLETATO CON SUCCESSO!")

class MockTask:
    def __init__(self, id_task: str, is_trasferta: bool, days_pieni: int, has_residuo: bool):
        self.ID_Task = id_task
        self.Is_Trasferta = is_trasferta
        self.days_pieni = days_pieni
        self.has_residuo = has_residuo

    def get_work_profile(self, h_max: float):
        class MockProfile:
            def __init__(self, dp, hr):
                self.days_pieni = dp
                self.has_residuo = hr
        return MockProfile(self.days_pieni, self.has_residuo)

class MockSettings:
    def __init__(self, h_max: float = 8.0):
        self.H_max = h_max

def test_trasferta_validator():
    from core.solver.trasferta_validator import validate_trasferta_task
    import datetime

    print("\n>>> TESTING TRASFERTA PURE VALIDATOR")
    
    settings = MockSettings()
    start_date = datetime.datetime(2026, 5, 1)
    horizon_days = 31

    # Case 1: Task not trasferta
    t1 = MockTask("Task_1", is_trasferta=False, days_pieni=5, has_residuo=False)
    res1 = validate_trasferta_task(t1, settings, set(range(31)), start_date, horizon_days)
    assert res1["is_trasferta"] is False
    assert res1["feasible"] is True
    assert res1["reason_code"] == "not_applicable"
    print("[TEST-TRASFERTA] case=not_trasferta status=pass")

    # Case 2: Feasible trasferta task (requires 3 days, no weekends in the first week)
    t2 = MockTask("Task_2", is_trasferta=True, days_pieni=3, has_residuo=False)
    workable_days_set = set(range(31))
    res2 = validate_trasferta_task(t2, settings, workable_days_set, start_date, horizon_days)
    assert res2["feasible"] is True
    assert res2["reason_code"] == "OK"
    print("[TEST-TRASFERTA] case=feasible status=pass")

    # Case 3: Infeasible trasferta due to weekends
    t3 = MockTask("Task_3", is_trasferta=True, days_pieni=6, has_residuo=False)
    workable_no_weekends = set(range(31)) - {1, 2, 8, 9, 15, 16, 22, 23, 29, 30}
    res3 = validate_trasferta_task(t3, settings, workable_no_weekends, start_date, horizon_days)
    assert res3["feasible"] is False
    assert res3["reason_code"] == "NO_VALID_WINDOW"
    assert "2026-05-02" in res3["blocking_days"]
    assert "2026-05-03" in res3["blocking_days"]
    assert "Task_3" in res3["human_message"]
    print("[TEST-TRASFERTA] case=infeasible_weekend status=pass")
    print(f"[TEST-TRASFERTA] message={res3['human_message']}")

    # Case 4: Infeasible trasferta due to corporate shutdown
    t4 = MockTask("Task_4", is_trasferta=True, days_pieni=5, has_residuo=False)
    workable_no_weekends = set(range(31)) - {1, 2, 8, 9, 15, 16, 22, 23, 29, 30}
    workable_with_shutdown = workable_no_weekends - {5, 12, 19, 26}
    res4 = validate_trasferta_task(t4, settings, workable_with_shutdown, start_date, horizon_days)
    assert res4["feasible"] is False
    assert "2026-05-06" in res4["blocking_days"]
    print("[TEST-TRASFERTA] case=infeasible_shutdown status=pass")

    # Case 5: Infeasible trasferta due to exceeds horizon
    t5 = MockTask("Task_5", is_trasferta=True, days_pieni=40, has_residuo=False)
    res5 = validate_trasferta_task(t5, settings, set(range(31)), start_date, horizon_days)
    assert res5["feasible"] is False
    assert res5["reason_code"] == "EXCEEDS_HORIZON"
    print("[TEST-TRASFERTA] case=exceeds_horizon status=pass")
    print(">>> TEST TRASFERTA PURE VALIDATOR COMPLETATO CON SUCCESSO!")

def test_trasferta_solver_behavior():
    print("\n>>> TESTING TRASFERTA SOLVER INTEGRATION BEHAVIOR")
    from solver import solve_planning
    from models import OptimizationRequest, GlobalSettings, TaskInput
    
    settings = GlobalSettings(
        N_max=1,
        N_vans=1,
        H_max=8.0,
        max_time_in_seconds=60
    )
    
    # Task requires 3 days (24.0 hours)
    # May 1 2026 is Friday. May 2-3 is Weekend.
    # May 4 (Mon), 5 (Tue), 6 (Wed) are workable.
    tasks = [
        TaskInput(ID_Task="AwayTask_1", W_j=24.0, IsTrasferta=True, N_max_local_j=1)
    ]
    
    request = OptimizationRequest(
        settings=settings,
        tasks=tasks,
        capacity_modifiers=[],
        start_date="2605"
    )
    
    result = solve_planning(request)
    assert result["status"] in ["success", "OPTIMAL", "FEASIBLE"], f"Solver fallito: {result.get('message')}"
    
    # Should schedule AwayTask_1 on May 4, 5, 6
    planned_dates = sorted(list(set(item["date"] for item in result["schedule"] if item["task_id"] == "AwayTask_1")))
    assert planned_dates == ["2026-05-04", "2026-05-05", "2026-05-06"], f"Trasferta non pianificata consecutivamente: {planned_dates}"
    print("[TEST-AWAY] case=feasible_solver status=pass")
    
    # Case 2: Force start on Friday May 1st. Since task needs 3 days, it would cross weekend (May 2-3) which is not workable.
    # The precheck must halt with MODEL_INVALID.
    tasks_fixed = [
        TaskInput(ID_Task="AwayTask_2", W_j=24.0, IsTrasferta=True, IsFixed=True, StartDate_User_j="2026-05-01", N_max_local_j=1)
    ]
    request_fixed = OptimizationRequest(
        settings=settings,
        tasks=tasks_fixed,
        capacity_modifiers=[],
        start_date="2605"
    )
    result_fixed = solve_planning(request_fixed)
    assert result_fixed["status"] in ["MODEL_INVALID", "INFEASIBLE"], f"Dovrebbe fallire con MODEL_INVALID o INFEASIBLE ma status={result_fixed['status']}"
    assert any("travel" in str(hint).lower() or "trasferta" in str(hint).lower() for hint in result_fixed.get("infeasibility_hints", [])), "Manca l'infeasibility hint della trasferta"
    print("[TEST-AWAY] case=infeasible_solver_weekend status=pass")
    print(">>> TEST TRASFERTA SOLVER INTEGRATION BEHAVIOR COMPLETATO CON SUCCESSO!")

def test_e2e_split_tasks_draft_mode_payload():
    print("\n>>> TESTING E2E SPLIT TASKS DRAFT MODE PAYLOAD")
    from solver import solve_planning
    from models import OptimizationRequest

    payload = {
        "start_date": "2605",
        "settings": {
            "N_max": 2,
            "N_vans": 1,
            "H_max": 8.0,
            "max_time_in_seconds": 60,
        },
        "capacity_modifiers": [],
        "tasks": [
            {
                "ID_Task": "TaskRoot_A",
                "W_j": 16.0,
                "isFixed": False,
                "StartDate_User_j": "2026-05-04",
            },
            {
                "ID_Task": "TaskRoot_B",
                "W_j": 16.0,
                "isFixed": True,
                "isManualModification": True,
                "StartDate_User_j": "2026-05-07",
            },
            {
                "ID_Task": "Standard_Task_3",
                "W_j": 8.0,
                "isFixed": False,
            }
        ]
    }

    request = OptimizationRequest.model_validate(payload)
    result = solve_planning(request)

    status = result.get("status", "unknown")
    print(f"Solver Status: {status}")

    assert status != "MODEL_INVALID", f"MODEL_INVALID sollevato inaspettatamente: {result.get('infeasibility_hints')}"
    assert status in ["success", "FEASIBLE", "OPTIMAL"], f"Pianificazione fallita: {result.get('message')}"

    schedule = result.get("schedule", [])
    assert len(schedule) > 0, "Schedule non deve essere vuoto"

    task_dates = {}
    for item in schedule:
        tid = item["task_id"]
        if tid not in task_dates:
            task_dates[tid] = []
        task_dates[tid].append(item["date"])

    print(f"TaskRoot_A dates: {task_dates.get('TaskRoot_A')}")
    print(f"TaskRoot_B dates: {task_dates.get('TaskRoot_B')}")

    assert "TaskRoot_A" in task_dates, "TaskRoot_A non presente nello schedule"
    assert "TaskRoot_B" in task_dates, "TaskRoot_B non presente nello schedule"

    # TaskRoot_B deve essere schedulato sulla data forzata dall'override di Draft Mode (2026-05-07)
    assert "2026-05-07" in task_dates["TaskRoot_B"], f"TaskRoot_B non pianificato a partire dal 2026-05-07: {task_dates['TaskRoot_B']}"

    # TaskRoot_A deve precedere la parte B
    max_date_a = max(task_dates["TaskRoot_A"])
    min_date_b = min(task_dates["TaskRoot_B"])
    assert min_date_b >= max_date_a, f"TaskRoot_B ({min_date_b}) inizia prima della fine di TaskRoot_A ({max_date_a})"
    print(">>> TEST E2E SPLIT TASKS DRAFT MODE COMPLETATO CON SUCCESSO!")

if __name__ == "__main__":
    test_split_tasks_sequencing()
    test_split_tasks_brackets_sequencing()
    test_solver_settings_schema_drift()
    test_trasferta_validator()
    test_trasferta_solver_behavior()
    test_e2e_split_tasks_draft_mode_payload()
