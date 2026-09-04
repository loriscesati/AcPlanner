import sys
import os
import datetime
import logging

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
logger = logging.getLogger(__name__)

sys.path.insert(0, os.path.dirname(__file__))

from models import OptimizationRequest, GlobalSettings, TaskInput, CapacityModifier
from core.solver.solver_engine import solve_planning

def run_standalone_test():
    print("═" * 60)
    print(" 🚀 RUNNER STANDALONE SOLVER - VERIFICA SEMANTICA FIXED_START (ADARE, Campari, ecc.)")
    print("═" * 60)

    settings = GlobalSettings(
        H_max=6.5,
        N_max=10,
        N_vans=6,
        max_time_in_seconds=5.0
    )

    tasks = [
        # Task reali segnalati dal cliente (ADARE, Campari, Centrale del Latte, DANA)
        TaskInput(ID_Task="ADARE", W_j=58.5, N_max_local_j=2, StartDate_User_j="2026-08-17T00:00:00", IsFixed=True, Max_Deviation_j=0),
        TaskInput(ID_Task="Campari", W_j=39.0, N_max_local_j=2, StartDate_User_j="2026-08-17T00:00:00", IsFixed=True, Max_Deviation_j=0),
        TaskInput(ID_Task="Centrale_del_Latte", W_j=45.5, N_max_local_j=2, StartDate_User_j="2026-08-17T00:00:00", IsFixed=True, Max_Deviation_j=0),
        TaskInput(ID_Task="DANA", W_j=52.0, N_max_local_j=2, StartDate_User_j="2026-08-17T00:00:00", IsFixed=True, Max_Deviation_j=0),
        TaskInput(ID_Task="T_SOFT_AUG_28", W_j=19.5, N_max_local_j=1, StartDate_User_j="2026-08-28T00:00:00", IsFixed=False),
    ]

    req = OptimizationRequest(
        start_date="2608", # Orizzonte Agosto + Settembre
        tasks=tasks,
        settings=settings,
        capacity_modifiers=[]
    )

    print(f"Payload preparato con {len(req.tasks)} task (inclusi ADARE, Campari, Centrale del Latte, DANA). Avvio solve_planning...")
    res = solve_planning(req)

    print("═" * 60)
    print(f" 📊 ESITO STANDALONE: Status = {res.get('status')}")
    print(f" Schedule generata: {len(res.get('schedule', []))} elementi")
    if res.get("infeasibility_hints"):
        print(f" Infeasibility Hints: {res.get('infeasibility_hints')}")
    print("═" * 60)

if __name__ == "__main__":
    run_standalone_test()
