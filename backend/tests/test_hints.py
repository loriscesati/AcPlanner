
import datetime
from models import OptimizationRequest, GlobalSettings, TaskInput, CapacityModifier
from solver import solve_planning

def test_infeasible_hints():
    # Scenario: Total workload > capacity
    # capacity = 23 workable days * 1 tecnico * 6h = 138h
    # workload = 200h
    request = OptimizationRequest(
        settings=GlobalSettings(H_max=6.0, N_max=1),
        tasks=[
            TaskInput(ID_Task="OVERLOAD", W_j=200.0)
        ],
        capacity_modifiers=[],
        start_date="2606",
        repair_after_drop=False
    )
    
    result = solve_planning(request)
    print(f"Status: {result['status']}")
    if "infeasibility_hints" in result:
        print(f"Hints: {result['infeasibility_hints']}")
    else:
        print("No hints found")

    # Scenario: Fixed date out of horizon
    request_fixed = OptimizationRequest(
        settings=GlobalSettings(H_max=6.0, N_max=1),
        tasks=[
            TaskInput(ID_Task="FIXED_OUT", W_j=10.0, IsFixed=True, StartDateUserj="2026-07-01")
        ],
        capacity_modifiers=[],
        start_date="2606",
        repair_after_drop=False
    )
    result_fixed = solve_planning(request_fixed)
    print(f"Status Fixed: {result_fixed['status']}")
    if "infeasibility_hints" in result_fixed:
        print(f"Hints Fixed: {result_fixed['infeasibility_hints']}")

    # Scenario: No-Gap impossible
    # workload 100h, h_max 6h, workable days 23. max possible = 138h.
    # Wait, if h_max=1.0 and workable days 23, max possible 23h.
    # Wj = 50h.
    request_nogap = OptimizationRequest(
        settings=GlobalSettings(H_max=1.0, N_max=1),
        tasks=[
            TaskInput(ID_Task="NOGAP_IMP", W_j=50.0, Preemption_Lock=True)
        ],
        capacity_modifiers=[],
        start_date="2606",
        repair_after_drop=False
    )
    result_nogap = solve_planning(request_nogap)
    print(f"Status NoGap: {result_nogap['status']}")
    if "infeasibility_hints" in result_nogap:
        print(f"Hints NoGap: {result_nogap['infeasibility_hints']}")

if __name__ == "__main__":
    test_infeasible_hints()
