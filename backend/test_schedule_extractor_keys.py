import sys
import os
import logging

sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from solver import solve_planning
from models import OptimizationRequest, GlobalSettings, TaskInput
from utils import calculate_kpis_python, align_schedule_to_matrix

logging.basicConfig(level=logging.DEBUG)

def test_preserved_keys():
    tasks = [
        TaskInput(
            ID_Task="Cantiere_1",
            W_j=16.0,
            Due_Date="2026-05-30"
        ),
        TaskInput(
            ID_Task="Cantiere_2",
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

    result = solve_planning(req)
    assert result["status"] in ["OPTIMAL", "FEASIBLE"], f"Expected success, got {result['status']}"

    # Verify keys are present
    assert "formatted_results" in result, "formatted_results missing from result"
    assert "kpis" in result, "kpis missing from result"
    assert result["formatted_results"] is not None
    assert result["kpis"] is not None

    # Verify that the preserved kpis match a fresh run of calculate_kpis_python
    expected_kpis = calculate_kpis_python(
        tasks=req.tasks,
        schedule=result["schedule"],
        n_max=req.settings.N_max,
        n_vans=req.settings.N_vans,
        h_max=req.settings.H_max,
        capacity_modifiers=req.capacity_modifiers,
        start_date_str=req.start_date,
        horizon_days=result["horizon_days"]
    )

    assert result["kpis"] == expected_kpis, "Preserved kpis differs from calculate_kpis_python output!"
    print("PASS: formatted_results and kpis are preserved and identical to canonical utils.py calculations!")

if __name__ == "__main__":
    test_preserved_keys()
