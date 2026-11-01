import sys
import os
import datetime

sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from solver import solve_planning
from models import OptimizationRequest, GlobalSettings, TaskInput, CapacityModifier

def test_model_size_over_threshold():
    # 10,000 tasks with 25 workable days = 250,000 combinations > 200,000
    tasks = [
        TaskInput(
            ID_Task=f"T_{i}",
            W_j=8.0,
            Due_Date="2026-05-30"
        )
        for i in range(10000)
    ]
    req = OptimizationRequest(
        start_date="2605",
        horizon_days=31,
        settings=GlobalSettings(
            N_max=10,
            N_vans=5,
            H_max=8.0,
            max_time_in_seconds=60
        ),
        tasks=tasks,
        capacity_modifiers=[]
    )

    result = solve_planning(req)
    assert result["status"] == "MODEL_INVALID", f"Expected MODEL_INVALID, got {result['status']}"
    hints = result.get("infeasibility_hints", [])
    assert any("PRECHECK_INVALID [model_size]" in h for h in hints), f"Missing model_size hint: {hints}"
    print(f"PASS: Over-threshold test passed with MODEL_INVALID: {hints[0]}")

def test_realistic_workload():
    # 215 tasks with ~22 workable days = ~4,730 combinations << 200,000
    tasks = [
        TaskInput(
            ID_Task=f"T_{i}",
            W_j=8.0,
            Due_Date="2026-05-30"
        )
        for i in range(215)
    ]
    req = OptimizationRequest(
        start_date="2605",
        horizon_days=31,
        settings=GlobalSettings(
            N_max=10,
            N_vans=5,
            H_max=8.0,
            max_time_in_seconds=60
        ),
        tasks=tasks,
        capacity_modifiers=[]
    )

    result = solve_planning(req)
    assert result["status"] != "MODEL_INVALID", f"Realistic workload was rejected: {result.get('infeasibility_hints')}"
    assert result["status"] in ["OPTIMAL", "FEASIBLE", "INFEASIBLE", "TIMEOUT"], f"Unexpected status {result['status']}"
    print(f"PASS: Realistic workload (215 tasks) passed pre-builder with status: {result['status']}")

if __name__ == "__main__":
    test_model_size_over_threshold()
    test_realistic_workload()
    print("ALL MODEL SIZE PRECHECK TESTS PASSED!")
