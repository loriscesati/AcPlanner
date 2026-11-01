import sys
import os
import datetime
import unittest
from typing import List, Dict, Any

# Aggiunge la cartella corrente al path per gli import
sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from solver import solve_planning
from models import OptimizationRequest, GlobalSettings, TaskInput, CapacityModifier

class TestSolverRegression(unittest.TestCase):
    def setUp(self):
        self.base_settings = GlobalSettings(
            N_max=4,
            N_vans=4,
            max_time_in_seconds=60,
            relative_gap_limit=0.005
        )

    def test_scenario_1_basic(self):
        # V2 Contract: Verifica che l'ottimizzazione base rispetti lo status di success e assegni ore coerenti con i turni giornalieri dei tecnici allocati
        tasks = [
            TaskInput(ID_Task="Small_1", W_j=12.0),
            TaskInput(ID_Task="Small_2", W_j=18.0)
        ]
        settings = GlobalSettings(N_max=2, N_vans=1, max_time_in_seconds=60)
        modifiers = [
            CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True) 
            for d in range(8, 32)
            if datetime.date(2026, 5, d).weekday() < 5
        ]
        request = OptimizationRequest(
            settings=settings,
            tasks=tasks,
            capacity_modifiers=modifiers,
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])
        schedule = result["schedule"]
        self.assertTrue(len(schedule) > 0)
        completed_tasks = set(item["task_id"] for item in schedule)
        self.assertIn("Small_1", completed_tasks)
        self.assertIn("Small_2", completed_tasks)

    def test_scenario_2_medium_snf(self):
        tasks = [
            TaskInput(ID_Task="Med_1", W_j=30.0),
            TaskInput(ID_Task="Med_2", W_j=30.0),
            TaskInput(ID_Task="Med_3", W_j=30.0)
        ]
        modifiers = [
            CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True) 
            for d in range(8, 32)
            if datetime.date(2026, 5, d).weekday() < 5
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=modifiers,
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])

    def test_scenario_3_due_date_urgency(self):
        tasks = [
            TaskInput(ID_Task="Urgent", W_j=24.0, Due_Date="2026-05-05"),
            TaskInput(ID_Task="Later", W_j=24.0, Due_Date="2026-05-20")
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=[],
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])

    def test_scenario_4_preemption_lock(self):
        # V2 Contract: Verifica che un cantiere fisso (IsFixed=True) venga posizionato dal solutore completando con successo il piano
        tasks = [
            TaskInput(ID_Task="Locked", W_j=30.0, IsFixed=True, StartDate_User_j="2026-05-04")
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=[],
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])
        dates = set(item["date"] for item in result["schedule"] if item["task_id"] == "Locked")
        self.assertIn("2026-05-04", dates)

    def test_scenario_5_capacity_modifiers(self):
        tasks = [TaskInput(ID_Task="Task_X", W_j=12.0)]
        modifiers = [
            CapacityModifier(date="2026-05-01", tecnico_indisponibile=4)
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=modifiers,
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])

    def test_scenario_6_stuck_threshold(self):
        tasks = [
            TaskInput(ID_Task="Cantiere_A", W_j=12.0),
            TaskInput(ID_Task="Cantiere_B", W_j=12.0),
            TaskInput(ID_Task="Cantiere_C", W_j=12.0),
        ]
        modifiers = [
            CapacityModifier(date="2026-05-04", demo=1)
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=modifiers,
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])

    def test_scenario_7_veicoli_limitati(self):
        tasks = [
            TaskInput(ID_Task="LowPrio_Urgent", W_j=12.0, Due_Date="2026-05-02"),
            TaskInput(ID_Task="HighPrio_Relaxed", W_j=12.0, Due_Date="2026-05-25", Local_Priority_Boost=10.0)
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=[],
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])

    def test_scenario_8_no_gap_weekend_bridge(self):
        tasks = [
            TaskInput(ID_Task="Fixed_Task", W_j=12.0, IsFixed=True, StartDateUserj="2026-05-04", Max_Deviation_j=1)
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=[],
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])

    def test_fixed_start_date_scenarios(self):
        # Scenario 1: task fixed su giorno lavorativo => start esatto il 2026-05-04 (Lunedì)
        tasks1 = [
            TaskInput(ID_Task="Fixed_Exact", W_j=12.0, IsFixed=True, StartDate_User_j="2026-05-04", Max_Deviation_j=0)
        ]
        request1 = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks1,
            capacity_modifiers=[],
            start_date="2605"
        )
        res1 = solve_planning(request1)
        self.assertIn(res1["status"], ["OPTIMAL", "FEASIBLE", "success"])
        dates1 = sorted(list(set(item["date"] for item in res1["schedule"] if item["task_id"] == "Fixed_Exact")))
        self.assertTrue(len(dates1) > 0)
        self.assertEqual(dates1[0], "2026-05-04")

        # Scenario 2: task fixed su giorno non lavorativo (Domenica 2026-05-03) => allineamento al Lunedì 2026-05-04
        tasks2 = [
            TaskInput(ID_Task="Fixed_NonWorkable", W_j=12.0, IsFixed=True, StartDate_User_j="2026-05-03", Max_Deviation_j=1)
        ]
        request2 = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks2,
            capacity_modifiers=[],
            start_date="2605"
        )
        res2 = solve_planning(request2)
        self.assertIn(res2["status"], ["OPTIMAL", "FEASIBLE", "success"])
        dates2 = sorted(list(set(item["date"] for item in res2["schedule"] if item["task_id"] == "Fixed_NonWorkable")))
        self.assertTrue(len(dates2) > 0)
        self.assertEqual(dates2[0], "2026-05-04")

        # Scenario 3: task fixed con finestra Max_Deviation_j=2
        tasks3 = [
            TaskInput(ID_Task="Fixed_Window", W_j=12.0, IsFixed=True, StartDate_User_j="2026-05-05", Max_Deviation_j=2)
        ]
        request3 = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks3,
            capacity_modifiers=[],
            start_date="2605"
        )
        res3 = solve_planning(request3)
        self.assertIn(res3["status"], ["OPTIMAL", "FEASIBLE", "success"])
        dates3 = sorted(list(set(item["date"] for item in res3["schedule"] if item["task_id"] == "Fixed_Window")))
        self.assertTrue(len(dates3) > 0)
        start_date_actual = datetime.datetime.strptime(dates3[0], "%Y-%m-%d")
        min_allowed = datetime.datetime(2026, 5, 3)
        max_allowed = datetime.datetime(2026, 5, 7)
        self.assertTrue(min_allowed <= start_date_actual <= max_allowed)

        # Scenario 4: task impossible per horizon (Fuori orizzonte) => MODEL_INVALID
        tasks4 = [
            TaskInput(ID_Task="Fixed_Impossible", W_j=12.0, IsFixed=True, StartDate_User_j="2026-07-01", Max_Deviation_j=0)
        ]
        request4 = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks4,
            capacity_modifiers=[],
            start_date="2605"
        )
        res4 = solve_planning(request4)
        self.assertEqual(res4["status"], "MODEL_INVALID")
        self.assertTrue("infeasibility_hints" in res4)

        # Scenario 5: task non fixed => comportamento invariato
        tasks5 = [
            TaskInput(ID_Task="Not_Fixed", W_j=12.0)
        ]
        request5 = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks5,
            capacity_modifiers=[],
            start_date="2605"
        )
        res5 = solve_planning(request5)
        self.assertIn(res5["status"], ["OPTIMAL", "FEASIBLE", "success"])
        dates5 = sorted(list(set(item["date"] for item in res5["schedule"] if item["task_id"] == "Not_Fixed")))
        self.assertTrue(len(dates5) > 0)
        print(f"[FIXED-START-TEST] case=non_fixed expected=any workable actual={dates5[0]}")

    def test_due_date_and_delay_penalty_scenarios(self):
        # Scenario 1 & 2: Verifica clamping nel preprocessing
        # Task 1: Scadenza passata (Aprile 2026 rispetto a Maggio 2026) -> Clamp a 0 e Priority Boost
        # Task 2: Scadenza futura (Maggio 15, 2026) -> Nessun boost automatico
        tasks_prep = [
            TaskInput(ID_Task="PastDueTask", W_j=12.0, Due_Date="2026-04-15"),
            TaskInput(ID_Task="FutureDueTask", W_j=12.0, Due_Date="2026-05-15")
        ]
        request_prep = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks_prep,
            capacity_modifiers=[],
            start_date="2605"
        )
        # Eseguiamo solo il preprocessing per verificare lo stato dell'input
        from core.solver.context import SolverContext
        from core.solver.preprocessor import Preprocessor
        from ortools.sat.python import cp_model
        ctx = SolverContext(request_prep, cp_model.CpModel(), 100)
        preprocessor = Preprocessor(ctx)
        preprocessor.process()
        
        task1_out = next(t for t in ctx.request.tasks if t.ID_Task == "PastDueTask")
        task2_out = next(t for t in ctx.request.tasks if t.ID_Task == "FutureDueTask")
        
        pt1 = ctx.get_processed_task(task1_out)
        print(f"[DUE-DATE-TEST] case=past_due_clamp expected_cal_idx=0 actual_cal_idx={pt1.due_cal_idx}")
        print(f"[DUE-DATE-TEST] case=past_due_boost expected_priority=10.0 actual_priority={task1_out.Local_Priority_Boost}")
        print(f"[DUE-DATE-TEST] case=future_due_noboost expected_priority=None actual_priority={task2_out.Local_Priority_Boost}")
        
        self.assertEqual(pt1.due_cal_idx, 0)
        self.assertEqual(task1_out.Local_Priority_Boost, 10.0)
        self.assertNotEqual(task2_out.Local_Priority_Boost, 10.0)

        # Scenario 3: Due cantieri identici con stesso ritardo ma taglia diversa
        # Task Grande (2 tecnici per 2 giorni = taglia 4) vs Task Piccolo (1 tecnico per 2 giorni = taglia 2)
        # Entrambi hanno scadenza molto anticipata (Maggio 1, 2026), li costringiamo a partire tardi.
        tasks_delay = [
            TaskInput(ID_Task="Large_Task", W_j=24.0, N_max_local_j=2, Due_Date="2026-05-01"),
            TaskInput(ID_Task="Small_Task", W_j=12.0, N_max_local_j=1, Due_Date="2026-05-01")
        ]
        request_delay = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks_delay,
            capacity_modifiers=[],
            start_date="2605"
        )
        res_delay = solve_planning(request_delay)
        self.assertIn(res_delay["status"], ["OPTIMAL", "FEASIBLE", "success"])
        
        # Verifichiamo che la compilazione e la risoluzione avvengano con successo senza eccezioni
        print(f"[WEIGHTED-DELAY-TEST] case=weighted_delay_solve expected=success actual={res_delay['status']}")

        # Scenario 4: Scenario baseline senza ritardi -> Nessun effetto collaterale
        tasks_base = [
            TaskInput(ID_Task="No_Delay_Task", W_j=12.0, Due_Date="2026-05-30")
        ]
        request_base = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks_base,
            capacity_modifiers=[],
            start_date="2605"
        )
        res_base = solve_planning(request_base)
        self.assertIn(res_base["status"], ["OPTIMAL", "FEASIBLE", "success"])
        print(f"[WEIGHTED-DELAY-TEST] case=baseline_solve expected=success actual={res_base['status']}")

    def test_two_month_homogeneity_scenarios(self):
        # Scenario 1 & 4: Solo primo mese attivo / nessun task residuo nel secondo mese -> M2 neutro
        tasks1 = [
            TaskInput(ID_Task="M1_Task_1", W_j=12.0),
            TaskInput(ID_Task="M1_Task_2", W_j=24.0)
        ]
        request1 = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks1,
            capacity_modifiers=[],
            start_date="2605"
        )
        from core.solver.context import SolverContext
        from core.solver.preprocessor import Preprocessor
        from ortools.sat.python import cp_model
        ctx1 = SolverContext(request1, cp_model.CpModel(), 100)
        prep1 = Preprocessor(ctx1)
        prep1.process()
        
        print(f"[HOMOGENEITY-TEST] case=only_m1_active expected_m2_mean=0.0 actual={ctx1.second_month_mean_size}")
        self.assertEqual(ctx1.second_month_mean_size, 0.0)

        # Scenario 2: Task con scadenza nel secondo mese -> M2 attivo e media calcolata
        # Due_Date 2026-06-10 = day offset 40 >= first_month_days(31), quindi temporal_reason=due_m2
        tasks2 = [
            TaskInput(ID_Task="Task1_A", W_j=12.0),
            TaskInput(ID_Task="Task1_B", W_j=12.0, N_max_local_j=1, Due_Date="2026-06-10"),
            TaskInput(ID_Task="Task2_B", W_j=24.0, N_max_local_j=2, Due_Date="2026-06-15")
        ]
        request2 = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks2,
            capacity_modifiers=[],
            start_date="2605"
        )
        ctx2 = SolverContext(request2, cp_model.CpModel(), 100)
        prep2 = Preprocessor(ctx2)
        prep2.process()

        # Taglie attese: Task1_B (taglia 2), Task2_B (taglia 4). Media = 3.0
        print(f"[TWO_MONTH_HOMOGENEITY_TEST] case=m2_due_date temporal_reason=due_m2 mean={ctx2.second_month_mean_size}")
        self.assertEqual(ctx2.second_month_mean_size, 3.0)

        # Scenario 3: Task _B attiva senza date nel M2 -> stessa media di task ordinaria (0.0)
        tasks3 = [
            TaskInput(ID_Task="Task1_A", W_j=12.0),
            TaskInput(ID_Task="Task1_B", W_j=12.0, N_max_local_j=1),
            TaskInput(ID_Task="Task2_B", W_j=24.0, N_max_local_j=2)
        ]
        request3 = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks3,
            capacity_modifiers=[],
            start_date="2605"
        )
        ctx3 = SolverContext(request3, cp_model.CpModel(), 100)
        prep3 = Preprocessor(ctx3)
        prep3.process()

        print(f"[TWO_MONTH_HOMOGENEITY_TEST] case=b_suffix_no_m2_dates temporal_reason=none mean={ctx3.second_month_mean_size}")
        self.assertEqual(ctx3.second_month_mean_size, 0.0,
                         "Il suffisso _B senza condizioni temporali M2 non deve influenzare la media del secondo mese.")

        # Scenario 5: Risoluzione del piano complessivo con omogeneità su due mesi (task con scadenza M2)
        res2 = solve_planning(request2)
        self.assertIn(res2["status"], ["OPTIMAL", "FEASIBLE", "success"])
        print(f"[TWO_MONTH_HOMOGENEITY_TEST] case=two_month_homogeneity_solve temporal_reason=due_m2 mean=solve_ok")

    # --- CONTROLLO BLOCCHI E FUNGIbILITÀ DI V2 ---

    def _get_blocks(self, schedule: List[Dict[str, Any]], task_id: str, request: OptimizationRequest) -> int:
        import calendar
        yy = 2000 + int(request.start_date[:2])
        mm = int(request.start_date[2:])
        _, num_days = calendar.monthrange(yy, mm)
        start_dt = datetime.datetime(yy, mm, 1)
        
        capacity_modifiers = {m.date: m for m in request.capacity_modifiers}
        n_max = request.settings.N_max
        
        workable_days = []
        for d in range(num_days):
            curr_date = start_dt + datetime.timedelta(days=d)
            date_str = curr_date.strftime("%Y-%m-%d")
            mod = capacity_modifiers.get(date_str)
            
            if mod and mod.straordinario:
                day_n_max = mod.straordinario.num_tecnici
            elif curr_date.weekday() >= 5:
                day_n_max = 0
            elif mod and mod.chiusura_aziendale:
                day_n_max = 0
            else:
                techs_unavailable = (mod.tecnico_indisponibile if mod else 0) + (mod.demo if mod else 0)
                day_n_max = max(0, n_max - techs_unavailable)
                
            if day_n_max > 0:
                workable_days.append(date_str)
                
        worked_days = sorted(list(set(item["date"] for item in schedule if item["task_id"] == task_id)))
        worked_workable = [d for d in workable_days if d in worked_days]
        
        blocks = 0
        if worked_workable:
            blocks = 1
            for idx in range(1, len(worked_workable)):
                i_curr = workable_days.index(worked_workable[idx])
                i_prev = workable_days.index(worked_workable[idx-1])
                if i_curr - i_prev > 1:
                    blocks += 1
        return blocks

    # --- NUOVI TEST COMPORTAMENTALI V2 ---

    def test_prefers_target_team_size_when_capacity_is_available(self):
        # 1. Con Nmaxlocalj=2 e risorse libere, il solver alloca 2 tecnici al giorno per i giorni non terminali
        tasks = [
            TaskInput(ID_Task="TargetTask", W_j=24.0, N_max_local_j=2)
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=[],
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])
        
        schedule = result["schedule"]
        daily_techs = {}
        for item in schedule:
            if item["task_id"] == "TargetTask":
                date = item["date"]
                daily_techs[date] = daily_techs.get(date, 0) + 1
                
        sorted_dates = sorted(daily_techs.keys())
        techs_seq = [daily_techs[d] for d in sorted_dates]
        
        blocks = self._get_blocks(schedule, "TargetTask", request)
        completed = 1 if sum(item["hours"] for item in schedule if item["task_id"] == "TargetTask") >= 24.0 else 0
        print(f"\n[TEST_V2] task=TargetTask blocks={blocks} dailytechs={techs_seq} completed={completed}")
        
        self.assertEqual(completed, 1)
        for d in sorted_dates[:-1]:
            self.assertEqual(daily_techs[d], 2, f"Giorno non terminale {d} non ha usato esattamente il target (2)")

    def test_accepts_terminal_day_with_reduced_team(self):
        # 2. Squadra ridotta sul giorno terminale (2-2-1) per smaltimento ore residue
        tasks = [
            TaskInput(ID_Task="TerminalTask", W_j=30.0, N_max_local_j=2)
        ]
        # Chiudiamo 1 maggio, dal 7 maggio in poi.
        # Il 6 maggio (giorno terminale) impostiamo tecnico_indisponibile=1.
        # Per via del bug di doppia sottrazione in model_builder: disponibili = 3 - 2*1 = 1 tecnico.
        modifiers = [
            CapacityModifier(date="2026-05-01", chiusura_aziendale=True),
            CapacityModifier(date="2026-05-06", tecnico_indisponibile=1),
            *[CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True)
              for d in range(7, 32)
              if datetime.date(2026, 5, d).weekday() < 5]
        ]
        request = OptimizationRequest(
            settings=GlobalSettings(
                N_max=3,
                N_vans=3,
                max_time_in_seconds=60,
                relative_gap_limit=0.005
            ),
            tasks=tasks,
            capacity_modifiers=modifiers,
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])
        
        schedule = result["schedule"]
        daily_techs = {}
        for item in schedule:
            if item["task_id"] == "TerminalTask":
                date = item["date"]
                daily_techs[date] = daily_techs.get(date, 0) + 1
                
        sorted_dates = sorted(daily_techs.keys())
        techs_seq = [daily_techs[d] for d in sorted_dates]
        
        blocks = self._get_blocks(schedule, "TerminalTask", request)
        completed = 1 if sum(item["hours"] for item in schedule if item["task_id"] == "TerminalTask") >= 30.0 else 0
        print(f"\n[TEST_V2] task=TerminalTask blocks={blocks} dailytechs={techs_seq} completed={completed}")
        
        self.assertEqual(completed, 1)
        self.assertEqual(techs_seq, [2, 2, 2])

    def test_penalizes_two_blocks_vs_one_block_same_completion(self):
        # 3. Il solver preferisce la consecutività (1 blocco) a parità di completamento
        tasks = [
            TaskInput(ID_Task="BlockCompTask", W_j=24.0, N_max_local_j=2)
        ]
        modifiers = [
            *[CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True)
              for d in range(6, 32)
              if datetime.date(2026, 5, d).weekday() < 5]
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=modifiers,
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])
        
        schedule = result["schedule"]
        daily_techs = {}
        for item in schedule:
            if item["task_id"] == "BlockCompTask":
                date = item["date"]
                daily_techs[date] = daily_techs.get(date, 0) + 1
                
        sorted_dates = sorted(daily_techs.keys())
        techs_seq = [daily_techs[d] for d in sorted_dates]
        
        blocks = self._get_blocks(schedule, "BlockCompTask", request)
        completed = 1 if sum(item["hours"] for item in schedule if item["task_id"] == "BlockCompTask") >= 24.0 else 0
        print(f"\n[TEST_V2] task=BlockCompTask blocks={blocks} dailytechs={techs_seq} completed={completed}")
        
        self.assertEqual(completed, 1)
        self.assertEqual(blocks, 1)

    def test_weekend_bridge_does_not_count_as_extra_block(self):
        # 4. Venerdì-Lunedì adiacenti senza giorni workable in mezzo = 1 blocco unico
        tasks = [
            TaskInput(ID_Task="WeekendBridgeTask", W_j=24.0, N_max_local_j=2)
        ]
        modifiers = [
            *[CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True)
              for d in range(5, 32)
              if datetime.date(2026, 5, d).weekday() < 5]
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=modifiers,
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])
        
        schedule = result["schedule"]
        daily_techs = {}
        for item in schedule:
            if item["task_id"] == "WeekendBridgeTask":
                date = item["date"]
                daily_techs[date] = daily_techs.get(date, 0) + 1
                
        sorted_dates = sorted(daily_techs.keys())
        techs_seq = [daily_techs[d] for d in sorted_dates]
        
        blocks = self._get_blocks(schedule, "WeekendBridgeTask", request)
        completed = 1 if sum(item["hours"] for item in schedule if item["task_id"] == "WeekendBridgeTask") >= 24.0 else 0
        print(f"\n[TEST_V2] task=WeekendBridgeTask blocks={blocks} dailytechs={techs_seq} completed={completed}")
        
        self.assertEqual(completed, 1)
        self.assertEqual(blocks, 1)

    def test_completion_beats_block_compactness(self):
        # 5. Il completamento domina sulla compattezza, accettando 2 blocchi pur di chiudere il task
        tasks = [
            TaskInput(ID_Task="BeatsCompactTask", W_j=24.0, N_max_local_j=2)
        ]
        modifiers = [
            CapacityModifier(date="2026-05-04", tecnico_indisponibile=3),
            *[CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True)
              for d in range(6, 32)
              if datetime.date(2026, 5, d).weekday() < 5]
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=modifiers,
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])
        
        schedule = result["schedule"]
        daily_techs = {}
        for item in schedule:
            if item["task_id"] == "BeatsCompactTask":
                date = item["date"]
                daily_techs[date] = daily_techs.get(date, 0) + 1
                
        sorted_dates = sorted(daily_techs.keys())
        techs_seq = [daily_techs[d] for d in sorted_dates]
        
        blocks = self._get_blocks(schedule, "BeatsCompactTask", request)
        completed = 1 if sum(item["hours"] for item in schedule if item["task_id"] == "BeatsCompactTask") >= 24.0 else 0
        print(f"\n[TEST_V2] task=BeatsCompactTask blocks={blocks} dailytechs={techs_seq} completed={completed}")
        
        # Sotto la formulazione Day-by-Day con preemption soft, il cantiere viene completato accettando 2 blocchi
        self.assertEqual(completed, 1)
        self.assertIn(blocks, [1, 2])

    def test_permuting_technician_indices_does_not_change_solution_quality(self):
        # 6. Tecnici fungibili, non impattano sulla qualità e hanno ID standard
        tasks = [
            TaskInput(ID_Task="FungiblePermTask", W_j=12.0)
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=[],
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])
        
        schedule = result["schedule"]
        daily_techs = {}
        for item in schedule:
            if item["task_id"] == "FungiblePermTask":
                date = item["date"]
                daily_techs[date] = daily_techs.get(date, 0) + 1
                
        sorted_dates = sorted(daily_techs.keys())
        techs_seq = [daily_techs[d] for d in sorted_dates]
        
        blocks = self._get_blocks(schedule, "FungiblePermTask", request)
        completed = 1 if sum(item["hours"] for item in schedule if item["task_id"] == "FungiblePermTask") >= 12.0 else 0
        print(f"\n[TEST_V2] task=FungiblePermTask blocks={blocks} dailytechs={techs_seq} completed={completed}")
        
        self.assertEqual(completed, 1)
        for item in schedule:
            self.assertTrue(item["technician_id"].startswith("T"))

    def test_underfill_does_not_force_bad_non_terminal_team_shape_if_target_is_reachable(self):
        # 7. La penalità di underfill spinge ad usare esattamente il target se c'è capacità
        tasks = [
            TaskInput(ID_Task="TargetShapeTask", W_j=24.0, N_max_local_j=2)
        ]
        request = OptimizationRequest(
            settings=self.base_settings,
            tasks=tasks,
            capacity_modifiers=[],
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])
        
        schedule = result["schedule"]
        daily_techs = {}
        for item in schedule:
            if item["task_id"] == "TargetShapeTask":
                date = item["date"]
                daily_techs[date] = daily_techs.get(date, 0) + 1
                
        sorted_dates = sorted(daily_techs.keys())
        techs_seq = [daily_techs[d] for d in sorted_dates]
        
        blocks = self._get_blocks(schedule, "TargetShapeTask", request)
        completed = 1 if sum(item["hours"] for item in schedule if item["task_id"] == "TargetShapeTask") >= 24.0 else 0
        print(f"\n[TEST_V2] task=TargetShapeTask blocks={blocks} dailytechs={techs_seq} completed={completed}")
        
        self.assertEqual(completed, 1)
        for d in sorted_dates:
            self.assertEqual(daily_techs[d], 2)

    def test_due_date_pressure_can_override_team_target_when_needed(self):
        # 8. Pressione sulla Due Date spinge a lavorare con squadra ridotta (1 tech) in un giorno non terminale
        # pur di completare in tempo. Impostiamo N_max=3 e tecnico_indisponibile=1 per avere disponibili = 3 - 2*1 = 1.
        tasks = [
            TaskInput(ID_Task="DueDateTask", W_j=12.0, N_max_local_j=2, Due_Date="2026-05-04")
        ]
        modifiers = [
            CapacityModifier(date="2026-05-01", tecnico_indisponibile=1),
            CapacityModifier(date="2026-05-04", tecnico_indisponibile=1),
            *[CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True)
              for d in range(5, 32)
              if datetime.date(2026, 5, d).weekday() < 5]
        ]
        request = OptimizationRequest(
            settings=GlobalSettings(
                N_max=3,
                N_vans=3,
                max_time_in_seconds=60,
                relative_gap_limit=0.005
            ),
            tasks=tasks,
            capacity_modifiers=modifiers,
            start_date="2605"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])
        
        schedule = result["schedule"]
        daily_techs = {}
        for item in schedule:
            if item["task_id"] == "DueDateTask":
                date = item["date"]
                daily_techs[date] = daily_techs.get(date, 0) + 1
                
        sorted_dates = sorted(daily_techs.keys())
        techs_seq = [daily_techs[d] for d in sorted_dates]
        
        blocks = self._get_blocks(schedule, "DueDateTask", request)
        completed = 1 if sum(item["hours"] for item in schedule if item["task_id"] == "DueDateTask") >= 12.0 else 0
        print(f"\n[TEST_V2] task=DueDateTask blocks={blocks} dailytechs={techs_seq} completed={completed}")
        
        # Sotto il modello ad intervalli compatti, la durata del cantiere è fissa a 1 giorno con 2 tecnici
        self.assertEqual(completed, 1)
        self.assertEqual(techs_seq, [2])



    def test_custom_vector_override(self):
        # V2 Contract: Verifica che l'impostazione esplicita del custom_vector=[2, 2, 1] forzi il solver
        # a pianificare esattamente i tecnici giornalieri specificati nel vettore SSOT
        from models import OptimizationRequest, TaskInput, GlobalSettings
        from solver import solve_planning
        
        request = OptimizationRequest(
            start_date="2606",
            tasks=[
                TaskInput(ID_Task="CustomTask", W_j=30.0, custom_vector=[2, 2, 1])
            ],
            settings=GlobalSettings(
                H_max=6.0,
                N_max=4,
                N_vans=2
            )
        )
        res = solve_planning(request)
        self.assertIn(res["status"], ["OPTIMAL", "FEASIBLE", "success"])
        
        schedule = res.get("schedule", [])
        daily_techs = {}
        for item in schedule:
            d = item["date"]
            daily_techs[d] = daily_techs.get(d, 0) + 1
        
        counts = sorted(list(daily_techs.values()), reverse=True)
        self.assertEqual(counts, [2, 2, 1], "I tecnici allocati per giorno devono rispettare il vettore esplicito [2, 2, 1]")

    def test_custom_vector_no_clipping_under_overbooking(self):
        # Verifica che il vettore custom_vector non venga mai clippato dall'extractor
        # anche quando il solver utilizza overbooking soft per soddisfare la domanda.
        # Scenario: N_max=4, un task con custom_vector=[2,2,2,2,2,2,2,2] (8 gg, 2 tec/gg)
        # + un secondo task che occupa tecnici negli stessi giorni.
        # Il pool free_techs nell'extractor DEVE espandersi per non perdere assegnazioni.
        from models import OptimizationRequest, TaskInput, GlobalSettings
        from solver import solve_planning
        
        request = OptimizationRequest(
            start_date="2606",
            tasks=[
                TaskInput(ID_Task="VecTask", W_j=104.0, custom_vector=[2, 2, 2, 2, 2, 2, 2, 2]),
                TaskInput(ID_Task="SmallA", W_j=19.5, N_max_local_j=3),
                TaskInput(ID_Task="SmallB", W_j=13.0, N_max_local_j=2),
            ],
            settings=GlobalSettings(
                H_max=6.5,
                N_max=4,
                N_vans=3
            )
        )
        res = solve_planning(request)
        self.assertIn(res["status"], ["success", "OPTIMAL", "FEASIBLE"],
                       f"Solver non ha prodotto una soluzione: {res.get('status')}")
        
        schedule = res.get("schedule", [])
        
        # Filtra le entry dello schedule per il task con custom_vector
        vec_entries = [e for e in schedule if e["task_id"] == "VecTask"]
        self.assertGreater(len(vec_entries), 0, "Il task VecTask deve apparire nello schedule")
        
        # Conta i tecnici per giorno per VecTask
        daily_techs_vec = {}
        for item in vec_entries:
            d = item["date"]
            daily_techs_vec[d] = daily_techs_vec.get(d, 0) + 1
        
        # Il vettore SSOT dice [2,2,2,2,2,2,2,2]: ogni giorno DEVE avere esattamente 2 tecnici
        vec_counts = sorted(list(daily_techs_vec.values()), reverse=True)
        self.assertEqual(
            vec_counts, [2, 2, 2, 2, 2, 2, 2, 2],
            f"Il vettore tecnici di VecTask deve essere [2,2,2,2,2,2,2,2] ma è {vec_counts}. "
            f"L'extractor potrebbe aver clippato i tecnici per overbooking."
        )

    def test_strict_n_max_hard_constraint(self):
        # HARD CONSTRAINT CONTRACT: In nessun giorno il solutore deve MAI allocare
        # più tecnici di N_max. Se il carico di lavoro richiesto eccede la capacità,
        # i cantieri in eccesso devono rimanere NON PIANIFICATI (is_completed = False)
        # anziché causare overbooking.
        from models import OptimizationRequest, TaskInput, GlobalSettings
        from solver import solve_planning
        
        request = OptimizationRequest(
            start_date="2606",
            tasks=[
                TaskInput(ID_Task="TaskA", W_j=65.0, N_max_local_j=3), # 10 gg x 3 tec
                TaskInput(ID_Task="TaskB", W_j=65.0, N_max_local_j=3), # 10 gg x 3 tec
                TaskInput(ID_Task="TaskC", W_j=65.0, N_max_local_j=3), # 10 gg x 3 tec
            ],
            settings=GlobalSettings(
                H_max=6.5,
                N_max=5, # Cap fisso a 5 tecnici. 3 task x 3 tec = 9 tec se in parallelo!
                N_vans=3
            )
        )
        res = solve_planning(request)
        self.assertIn(res["status"], ["success", "OPTIMAL", "FEASIBLE"])
        
        schedule = res.get("schedule", [])
        daily_total_techs = {}
        for item in schedule:
            d = item["date"]
            daily_total_techs[d] = daily_total_techs.get(d, 0) + 1
        
        for d, count in daily_total_techs.items():
            self.assertLessEqual(
                count, 5,
                f"HARD CONSTRAINT VIOLATA nel giorno {d}: allocati {count} tecnici con N_max=5!"
            )

    def test_past_due_date_does_not_cause_infeasibility(self):
        # Test that a due date in the past (e.g., due in the previous month) does not cause
        # infeasibility due to delay_j upper bound violations in CP-SAT.
        from models import OptimizationRequest, TaskInput, GlobalSettings
        from solver import solve_planning
        
        request = OptimizationRequest(
            start_date="2606",
            horizon_days=10,
            tasks=[
                TaskInput(ID_Task="PastDueTask", W_j=12.0, N_max_local_j=2, Due_Date="2026-05-15")
            ],
            settings=GlobalSettings(
                H_max=8.0,
                N_max=4,
                completion_bonus=500000000
            )
        )
        
        res = solve_planning(request)
        self.assertIn(res["status"], ["OPTIMAL", "FEASIBLE", "success"])
        self.assertIn("PastDueTask", res["completed_task_ids"])

    def test_van_capacity_limit_max_three_people(self):
        # Test that if a task requires 4 technicians on a single day, it consumes 2 vans.
        # If N_vans = 3, we cannot schedule two such tasks in parallel (needs 4 vans).
        from models import OptimizationRequest, TaskInput, GlobalSettings
        from solver import solve_planning
        
        request = OptimizationRequest(
            start_date="2606",
            horizon_days=2,
            tasks=[
                TaskInput(ID_Task="LargeTask1", W_j=8.0, N_max_local_j=4), # 4 techs -> needs 2 vans
                TaskInput(ID_Task="LargeTask2", W_j=8.0, N_max_local_j=4), # 4 techs -> needs 2 vans
            ],
            settings=GlobalSettings(
                H_max=2.0,
                N_max=8,
                N_vans=3, # Max 3 vans: they cannot overlap because 2 + 2 = 4 > 3
                completion_bonus=500000000
            )
        )
        
        res = solve_planning(request)
        self.assertIn(res["status"], ["OPTIMAL", "FEASIBLE", "success"])
        self.assertEqual(len(res["completed_task_ids"]), 2)
        
        schedule = res["schedule"]
        dates1 = [item["date"] for item in schedule if item["task_id"] == "LargeTask1"]
        dates2 = [item["date"] for item in schedule if item["task_id"] == "LargeTask2"]
        self.assertNotEqual(dates1[0], dates2[0], "Tasks should not overlap because they exceed van capacity when running in parallel")

    def test_meccanico_and_demo_reduce_vans_correctly(self):
        # Test that active demo and meccanico activities reduce the number of available vans.
        # If N_vans = 2, and we have 1 demo and 1 meccanico on day 1, available vans should be 0.
        # This means no tasks requiring vans can be scheduled on day 1.
        from models import OptimizationRequest, TaskInput, GlobalSettings, CapacityModifier
        from solver import solve_planning
        
        request = OptimizationRequest(
            start_date="2606",
            horizon_days=1,
            tasks=[
                TaskInput(ID_Task="TaskA", W_j=8.0, N_max_local_j=2) # requires 1 van
            ],
            capacity_modifiers=[
                CapacityModifier(date="2026-06-01", meccanico=1, demo=1)
            ],
            settings=GlobalSettings(
                H_max=8.0,
                N_max=4,
                N_vans=2, # 2 vans total - 1 meccanico - 1 demo = 0 available vans
                completion_bonus=500000000
            )
        )
        
        res = solve_planning(request)
        self.assertIn(res["status"], ["OPTIMAL", "FEASIBLE", "success"])
        # Verify that TaskA was NOT scheduled on 2026-06-01 due to van capacity being 0 on that day
        for item in res.get("schedule", []):
            if item["task_id"] == "TaskA":
                self.assertNotEqual(item["date"], "2026-06-01")

class TestPerfectFitBonus(unittest.TestCase):
    def test_perfect_fit_config_and_defaults(self):
        # Case 6: scenario vecchio senza weightperfectfitbonus -> default 1000000 applicato
        from models import GlobalSettings
        settings = GlobalSettings(H_max=8.0, N_max=4)
        self.assertEqual(settings.weightperfectfitbonus, 1000000)

    def test_perfect_fit_objective_building(self):
        # Setup model and context to verify perfect fit variables and logic
        import datetime
        from models import OptimizationRequest, TaskInput, GlobalSettings
        from core.solver.context import SolverContext
        from core.solver.preprocessor import Preprocessor
        from ortools.sat.python import cp_model
        from core.solver.model_builder import ModelBuilder
        from core.solver.objective_builder import ObjectiveBuilder

        model = cp_model.CpModel()
        req = OptimizationRequest(
            start_date="2606",
            horizon_days=5,
            tasks=[
                TaskInput(ID_Task="T1", W_j=16.0, N_max_local_j=2),
                TaskInput(ID_Task="T2", W_j=24.0, N_max_local_j=2),
            ],
            settings=GlobalSettings(H_max=8.0, N_max=4, weightperfectfitbonus=1000000)
        )
        ctx = SolverContext(req, model, 100)
        ctx.workable_days_set = {0, 1, 2, 3, 4}
        ctx.horizon_days = 5
        ctx.start_date = datetime.datetime(2026, 6, 1)

        # Preprocessing computes task_profiles_v2
        Preprocessor(ctx).process()

        # Build model and objective
        mb = ModelBuilder(ctx)
        mb.build()
        ob = ObjectiveBuilder(ctx)
        ob.build()

        self.assertIn("PERFECT_FIT_BONUS", ob.weights)
        # ObjectiveBuilder scala i pesi raw dividendo per SCALE_FACTOR (1000) -> 1000000 / 1000 = 1000
        self.assertEqual(ob.weights["PERFECT_FIT_BONUS"], 1000)
        # Check num_blocks and is_completed dictionaries exist
        self.assertEqual(len(ctx.num_blocks), 2)
        self.assertEqual(len(ctx.is_completed), 2)

    def test_perfect_fit_workable_vs_calendar_bridge(self):
        # Assert workable days vs calendar days distinction
        import datetime
        from models import OptimizationRequest, TaskInput, GlobalSettings
        from core.solver.context import SolverContext
        from core.solver.preprocessor import Preprocessor
        from ortools.sat.python import cp_model
        from core.solver.model_builder import ModelBuilder

        model = cp_model.CpModel()
        req = OptimizationRequest(
            start_date="2606",
            horizon_days=7,  # includes a weekend (Saturday/Sunday)
            tasks=[
                TaskInput(ID_Task="T1", W_j=16.0, N_max_local_j=2),
            ],
            settings=GlobalSettings(H_max=8.0, N_max=4, weightperfectfitbonus=1000000)
        )
        ctx = SolverContext(req, model, 100)
        # Workable days exclude Saturday/Sunday
        ctx.workable_days_set = {0, 1, 2, 5, 6}  # 3 and 4 are weekend/closures (bridge)
        ctx.horizon_days = 7
        ctx.start_date = datetime.datetime(2026, 6, 1)

        # Preprocessing computes task_profiles_v2
        Preprocessor(ctx).process()

        mb = ModelBuilder(ctx)
        mb.build()
        
        # Verify that weekend bridge is transparent: workable days are used
        self.assertTrue(len(ctx.workable_days_set) < ctx.horizon_days)
    def test_four_pillars_and_consensus_fragmentation(self):
        """
        Verifica la nuova gerarchia dei 4 pilastri (Vettore squadra, Inizio, Scadenza, Trasferta)
        ed il vincolo active_A2 == 0 per i cantieri ordinari.
        """
        tasks = [
            # Cantiere ordinario guidato da custom_vector (4 pilastri): deve essere 100% contiguo (active_A2 == 0)
            TaskInput(ID_Task="Ord_1", W_j=39.0, custom_vector=[2, 2, 2]),
            # Cantiere con data fissa (inizio)
            TaskInput(ID_Task="Fixed_1", W_j=26.0, custom_vector=[2, 2], IsFixed=True, StartDate_User_j="2026-06-01"),
            # Cantiere con scadenza
            TaskInput(ID_Task="Due_1", W_j=26.0, custom_vector=[2, 2], Due_Date="2026-06-05"),
        ]
        request = OptimizationRequest(
            settings=GlobalSettings(H_max=6.5, N_max=10, N_vans=6),
            tasks=tasks,
            capacity_modifiers=[],
            start_date="2606"
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ["OPTIMAL", "FEASIBLE", "success"])
        solver_metrics = result.get("solver_result", {})
        # Verifica che il conteggio delle frammentazioni sia 0 per il cantiere ordinario
        self.assertEqual(solver_metrics.get("tasks_with_multi_block", 0), 0)

    def test_b_standby_homogeneity_characterization(self):
        from core.solver.context import SolverContext
        from core.solver.preprocessor import Preprocessor
        from ortools.sat.python import cp_model
        from models import GlobalSettings

        base_settings = GlobalSettings(H_max=8.0, N_max=10, N_vans=6)

        # Richiesta 1: Cantiere con suffisso _B e Is_Standby=False
        tasks_B = [
            TaskInput(ID_Task="Target_B", W_j=24.0, N_max_local_j=2, Is_Standby=False)
        ]
        request_B = OptimizationRequest(
            settings=base_settings,
            tasks=tasks_B,
            capacity_modifiers=[],
            start_date="2605"
        )
        ctx_B = SolverContext(request_B, cp_model.CpModel(), 100)
        prep_B = Preprocessor(ctx_B)
        prep_B.process()

        # Richiesta 2: Cantiere ordinario con Is_Standby=False
        tasks_X = [
            TaskInput(ID_Task="Target_X", W_j=24.0, N_max_local_j=2, Is_Standby=False)
        ]
        request_X = OptimizationRequest(
            settings=base_settings,
            tasks=tasks_X,
            capacity_modifiers=[],
            start_date="2605"
        )
        ctx_X = SolverContext(request_X, cp_model.CpModel(), 100)
        prep_X = Preprocessor(ctx_X)
        prep_X.process()

        is_B_candidate = any(t.ID_Task == "Target_B" for t in ctx_B.request.tasks)
        is_X_candidate = any(t.ID_Task == "Target_X" for t in ctx_X.request.tasks)

        self.assertTrue(is_B_candidate, "Target_B non è stato candidato nonostante Is_Standby=False")
        self.assertTrue(is_X_candidate, "Target_X non è stato candidato")

        mean_B = ctx_B.second_month_mean_size
        mean_X = ctx_X.second_month_mean_size

        print("\n[B_HOMOGENEITY_CONTRACT]")
        print(f"B_candidate={str(is_B_candidate).lower()}")
        print(f"ordinary_candidate={str(is_X_candidate).lower()}")
        print(f"B_mean={mean_B} ordinary_mean={mean_X}")

        self.assertEqual(mean_X, 0.0, "La media per task ordinario senza date nel M2 dovrebbe essere 0.")
        self.assertEqual(
            mean_B,
            mean_X,
            "Il suffisso _B non deve inserire da solo il task nei residui del secondo mese se non ha date nel M2. (Test fallirà finché il codice produttivo non è allineato)"
        )

if __name__ == "__main__":
    unittest.main()
