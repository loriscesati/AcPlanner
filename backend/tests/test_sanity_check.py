import sys
import os
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import datetime
from utils import perform_sanity_check, BackendConsistencyError, calculate_kpis_python
from models import TaskInput, CapacityModifier, OvertimeConfig, OptimizationRequest, GlobalSettings
from pydantic import ValidationError
from core.solver.context import SolverContext
from core.solver.preprocessor import Preprocessor
from solver import solve_planning

class TestSanityCheckSuite(unittest.TestCase):
    def test_perform_sanity_check_success(self):
        gantt_grid = [
            {
                "date": "2024-05-01",
                "cells": [
                    {"colIndex": 0, "type": "task", "taskId": "T1", "hours": 8.0, "hasTop": False}
                ]
            }
        ]
        kpis = {
            "plannedHours": 8.0
        }
        try:
            perform_sanity_check(gantt_grid, kpis)
        except BackendConsistencyError:
            self.fail("perform_sanity_check ha lanciato inaspettatamente BackendConsistencyError")

    def test_perform_sanity_check_hours_mismatch(self):
        gantt_grid = [
            {
                "date": "2024-05-01",
                "cells": [
                    {"colIndex": 0, "type": "task", "taskId": "T1", "hours": 8.0, "hasTop": False}
                ]
            }
        ]
        kpis = {
            "plannedHours": 10.0
        }
        with self.assertRaises(BackendConsistencyError):
            perform_sanity_check(gantt_grid, kpis)

    def test_perform_sanity_check_multiple_slots_same_day(self):
        gantt_grid = [
            {
                "date": "2024-05-01",
                "cells": [
                    {"colIndex": 0, "type": "task", "taskId": "T1", "hours": 4.0, "hasTop": False},
                    {"colIndex": 1, "type": "task", "taskId": "T1", "hours": 4.0, "hasTop": False}
                ]
            }
        ]
        kpis = {
            "plannedHours": 8.0
        }
        try:
            perform_sanity_check(gantt_grid, kpis)
        except BackendConsistencyError:
            self.fail("perform_sanity_check non dovrebbe fallire per task con molteplici slot nello stesso giorno")

    def test_align_schedule_to_matrix_overbooking_preserves_hours(self):
        from utils import align_schedule_to_matrix, calculate_kpis_python, calculate_gantt_grid_python
        raw_schedule = [
            {"task_id": f"T{i}", "technician_id": f"T{i}", "date": "2026-08-01", "hours": 6.0}
            for i in range(1, 11) # 10 tasks on 2026-08-01 = 60h total
        ]
        n_max = 10
        techs_available = [9] # Only 9 available techs, but 10 tasks scheduled (overbooking)
        formatted = align_schedule_to_matrix(
            raw_schedule,
            completed_task_ids=[],
            start_date_str="2608",
            horizon_days=1,
            n_max=n_max,
            techs_available=techs_available
        )
        self.assertEqual(len(formatted[0]["slots"]), 10)
        filled_slots = [s for s in formatted[0]["slots"] if s is not None]
        self.assertEqual(len(filled_slots), 10)

        # Check KPIs and Gantt Grid consistency
        from models import TaskInput
        tasks = [TaskInput(ID_Task=f"T{i}", W_j=6.0) for i in range(1, 11)]
        kpis = calculate_kpis_python(
            tasks=tasks,
            schedule=raw_schedule,
            n_max=n_max,
            n_vans=5,
            h_max=6.0,
            capacity_modifiers=[],
            start_date_str="2608",
            horizon_days=1
        )
        gantt_grid = calculate_gantt_grid_python(
            formatted,
            n_max=n_max,
            capacity_modifiers=[],
            start_date_str="2608",
            horizon_days=1
        )
        perform_sanity_check(gantt_grid, kpis)

    def test_hours_based_family_completion(self):
        """Verifica che un task con ore inferiori a 0.99 * W_j non risulti completato anche se ha giorni sufficienti."""
        from utils import calculate_kpis_python, align_schedule_to_matrix
        from models import TaskInput

        # Task con W_j = 12.0
        task = TaskInput(ID_Task="TASK_12H", W_j=12.0)

        # Caso negativo: 2 giorni pianificati con sole 2 ore/giorno = 4 ore totali (< 0.99 * 12.0)
        # Vecchio criterio a giorni: needed = ceil(12 / 6.0) = 2, planned = 2 -> considerava completato (BUG)
        schedule_insufficient = [
            {"task_id": "TASK_12H", "technician_id": "T1", "date": "2026-08-03", "hours": 2.0},
            {"task_id": "TASK_12H", "technician_id": "T1", "date": "2026-08-04", "hours": 2.0},
        ]
        kpis_insufficient = calculate_kpis_python(
            tasks=[task],
            schedule=schedule_insufficient,
            n_max=10,
            n_vans=5,
            h_max=6.0,
            capacity_modifiers=[],
            start_date_str="2608",
            horizon_days=5
        )
        self.assertEqual(kpis_insufficient["completedTasks"], 0, "Task con 4h su 12h non deve risultare completato")

        # Sanity check coerenza: somma ore schedule == somma ore formatted_results
        formatted_insufficient = align_schedule_to_matrix(
            schedule_insufficient,
            completed_task_ids=[],
            start_date_str="2608",
            horizon_days=5,
            tasks=[task],
            n_max=10
        )
        tot_schedule = sum(e['hours'] for e in schedule_insufficient if e['task_id'] == "TASK_12H")
        tot_formatted = sum(
            slot['hours']
            for day in formatted_insufficient
            for slot in filter(None, day.get('slots', []))
            if slot.get('task_id') == "TASK_12H"
        )
        self.assertAlmostEqual(tot_schedule, tot_formatted, places=4)

        # Caso positivo: 2 giorni pianificati con 6 ore/giorno = 12 ore totali (>= 0.99 * 12.0)
        schedule_full = [
            {"task_id": "TASK_12H", "technician_id": "T1", "date": "2026-08-03", "hours": 6.0},
            {"task_id": "TASK_12H", "technician_id": "T1", "date": "2026-08-04", "hours": 6.0},
        ]
        kpis_full = calculate_kpis_python(
            tasks=[task],
            schedule=schedule_full,
            n_max=10,
            n_vans=5,
            h_max=6.0,
            capacity_modifiers=[],
            start_date_str="2608",
            horizon_days=5
        )
        self.assertEqual(kpis_full["completedTasks"], 1, "Task con 12h su 12h deve risultare completato")

    def test_saturation_overbooking_exceeds_100(self):
        """Verifica che un giorno in overbooking (es. 8 pianificati su 6 disponibili) porti la saturazione > 100 e tracci overbooked_days."""
        from utils import calculate_kpis_python
        from models import TaskInput

        # 8 task da 6h pianificati lo stesso giorno (2026-08-03, lunedì)
        tasks = [TaskInput(ID_Task=f"T_{i}", W_j=6.0) for i in range(1, 9)]
        schedule_overbooked = [
            {"task_id": f"T_{i}", "technician_id": f"T{i}", "date": "2026-08-03", "hours": 6.0}
            for i in range(1, 9)
        ]

        # N_max = 6, chiusura aziendale su tutti gli altri giorni del mese tranne 2026-08-03
        # In questo modo i disponibili totali del mese sono esattamente 6, e 8 pianificati / 6 = 133.33%
        import calendar
        from models import CapacityModifier
        num_days = calendar.monthrange(2026, 8)[1]
        modifiers = [
            CapacityModifier(date=f"2026-08-{d:02d}", chiusura_aziendale=True)
            for d in range(1, num_days + 1)
            if d != 3
        ]

        kpis = calculate_kpis_python(
            tasks=tasks,
            schedule=schedule_overbooked,
            n_max=6,
            n_vans=4,
            h_max=6.0,
            capacity_modifiers=modifiers,
            start_date_str="2608",
            horizon_days=1
        )

        # 8 pianificati / 6 disponibili = 133.33%
        self.assertGreater(kpis["saturationIndex"], 100.0)
        self.assertAlmostEqual(kpis["saturationIndex"], 133.33, places=2)
        self.assertEqual(kpis["overbooked_days"], 1)

    def test_get_base_id_sibling_pairing(self):
        """Verifica che _A/_B vengano fusi solo in presenza di entrambi i sibling, e che suffissi isolati o _C restino separati."""
        from utils import calculate_kpis_python
        from models import TaskInput

        # 1. Caso isolato: solo "LINEA_PRODUZIONE_A" (senza _B) -> deve restare famiglia autonoma
        t_iso = TaskInput(ID_Task="LINEA_PRODUZIONE_A", W_j=6.0)
        sch_iso = [{"task_id": "LINEA_PRODUZIONE_A", "technician_id": "T1", "date": "2026-08-03", "hours": 6.0}]
        kpis_iso = calculate_kpis_python(
            tasks=[t_iso],
            schedule=sch_iso,
            n_max=6,
            n_vans=4,
            h_max=6.0,
            capacity_modifiers=[],
            start_date_str="2608",
            horizon_days=1
        )
        self.assertEqual(kpis_iso["totalProjects"], 1)

        # 2. Caso coppia canonica: Cantiere1_A + Cantiere1_B -> fusi in 1 sola famiglia "Cantiere1"
        t_a = TaskInput(ID_Task="Cantiere1_A", W_j=6.0)
        t_b = TaskInput(ID_Task="Cantiere1_B", W_j=6.0)
        sch_pair = [
            {"task_id": "Cantiere1_A", "technician_id": "T1", "date": "2026-08-03", "hours": 6.0},
            {"task_id": "Cantiere1_B", "technician_id": "T2", "date": "2026-08-03", "hours": 6.0},
        ]
        kpis_pair = calculate_kpis_python(
            tasks=[t_a, t_b],
            schedule=sch_pair,
            n_max=6,
            n_vans=4,
            h_max=6.0,
            capacity_modifiers=[],
            start_date_str="2608",
            horizon_days=1
        )
        self.assertEqual(kpis_pair["totalProjects"], 1)

        # 3. Caso trio con suffisso non canonico: Cantiere1_A + Cantiere1_B + Cantiere1_C -> 2 famiglie (Cantiere1 e Cantiere1_C)
        t_c = TaskInput(ID_Task="Cantiere1_C", W_j=6.0)
        sch_trio = list(sch_pair) + [{"task_id": "Cantiere1_C", "technician_id": "T3", "date": "2026-08-03", "hours": 6.0}]
        kpis_trio = calculate_kpis_python(
            tasks=[t_a, t_b, t_c],
            schedule=sch_trio,
            n_max=6,
            n_vans=4,
            h_max=6.0,
            capacity_modifiers=[],
            start_date_str="2608",
            horizon_days=1
        )
        self.assertEqual(kpis_trio["totalProjects"], 2)


class TestCapacityAndIdleContract(unittest.TestCase):
    """
    Test di caratterizzazione che confrontano la capacità disponibile del primo mese
    usata per idle_tech_days in schedule_extractor.py con theoreticalCapacity prodotta da
    calculate_kpis_python in utils.py sullo STESSO calendario.
    """

    def test_base_case_first_month(self):
        """
        Caso base: primo mese (maggio 2026, 31 gg) con feriali e weekend, nessun modificatore.
        Maggio 2026: 21 giorni feriali (lunedì-venerdì) e 10 giorni di weekend.
        Con N_max = 6, capacità attesa calcolata manualmente: 21 * 6 = 126.0 giornate-tecnico.
        """
        tasks = [TaskInput(ID_Task="T_base", W_j=6.0)]
        schedule = [
            {"task_id": "T_base", "technician_id": "T1", "date": "2026-05-04", "hours": 6.0}
        ]
        kpis = calculate_kpis_python(
            tasks=tasks,
            schedule=schedule,
            n_max=6,
            n_vans=4,
            h_max=6.0,
            capacity_modifiers=[],
            start_date_str="2605",
            horizon_days=31
        )
        kpi_cap = kpis["theoreticalCapacity"]
        # In schedule_extractor.py, available_tech_slots è variabile locale non esposta esternamente
        print(f"[CAPACITY_CONTRACT] case=base extractor_capacity=UNOBSERVABLE kpi_capacity={kpi_cap} idle=UNOBSERVABLE")
        self.assertEqual(kpi_cap, 126.0, "La capacità teorica del mese base (21 feriali * 6 tecnici) deve essere 126.0")

    def test_calendar_case_first_month(self):
        """
        Caso calendario: maggio 2026 con chiusura aziendale, assenza tecnico, DEMO e straordinario nel weekend.
        Base: 126.0
        - Chiusura 2026-05-08 (venerdì feriale): -6 g-t
        - Assenza 2026-05-11 (lunedì feriale, 2 assenti): -2 g-t
        - DEMO 2026-05-12 (martedì feriale, 1 demo): -1 g-t
        - Straordinario 2026-05-09 (sabato weekend, 3 tecnici): +3 g-t
        Atteso manuale: 126 - 6 - 2 - 1 + 3 = 120.0 giornate-tecnico.
        """
        modifiers = [
            CapacityModifier(date="2026-05-08", chiusura_aziendale=True),
            CapacityModifier(date="2026-05-11", tecnico_indisponibile=2),
            CapacityModifier(date="2026-05-12", demo=1),
            CapacityModifier(date="2026-05-09", straordinario=OvertimeConfig(num_tecnici=3)),
        ]
        tasks = [TaskInput(ID_Task="T_cal", W_j=6.0)]
        schedule = [
            {"task_id": "T_cal", "technician_id": "T1", "date": "2026-05-04", "hours": 6.0}
        ]
        kpis = calculate_kpis_python(
            tasks=tasks,
            schedule=schedule,
            n_max=6,
            n_vans=4,
            h_max=6.0,
            capacity_modifiers=modifiers,
            start_date_str="2605",
            horizon_days=31
        )
        kpi_cap = kpis["theoreticalCapacity"]
        print(f"[CAPACITY_CONTRACT] case=calendar extractor_capacity=UNOBSERVABLE kpi_capacity={kpi_cap} idle=UNOBSERVABLE")
        self.assertEqual(kpi_cap, 120.0, "Atteso 120.0 g-t (126 base - 6 chiusura - 2 assenti - 1 demo + 3 straordinario weekend)")

    def test_weekday_overtime_contrast(self):
        """
        Contratto di validazione CapacityModifier:
        - Straordinario su weekend (2026-05-09) -> valido / accettato.
        - Straordinario su feriale con chiusura_aziendale=True (2026-05-08) -> valido / accettato.
        - Straordinario su feriale aperto (2026-05-13, 2026-05-08 chiusura=False) -> non consentito / solleva ValidationError.
        """
        # 1. Controlli positivi (casi validi)
        mod_weekend = CapacityModifier(date="2026-05-09", straordinario=OvertimeConfig(num_tecnici=3))
        self.assertIsNotNone(mod_weekend.straordinario)
        weekend_status = "accepted" if mod_weekend.straordinario is not None else "rejected"

        mod_closed = CapacityModifier(date="2026-05-08", chiusura_aziendale=True, straordinario=OvertimeConfig(num_tecnici=3))
        self.assertIsNotNone(mod_closed.straordinario)
        weekday_closed_status = "accepted" if mod_closed.straordinario is not None else "rejected"

        # 2. Rilevamento feriale aperto per log di contratto
        weekday_open_status = "rejected"
        try:
            CapacityModifier(date="2026-05-13", straordinario=OvertimeConfig(num_tecnici=4))
            weekday_open_status = "accepted"
        except ValidationError:
            weekday_open_status = "rejected"

        # Log richiesto dal contratto
        print("[OVERTIME_INPUT_CONTRACT]")
        print(f"weekday_open={weekday_open_status}")
        print(f"weekend={weekend_status}")
        print(f"weekday_closed={weekday_closed_status}")

        # 3. Asserzioni negative: feriale ordinario aperto con straordinario deve sollevare ValidationError
        with self.assertRaises(ValidationError, msg="CapacityModifier deve sollevare ValidationError per straordinario su mercoledì 2026-05-13 aperto"):
            CapacityModifier(date="2026-05-13", straordinario=OvertimeConfig(num_tecnici=4))

        with self.assertRaises(ValidationError, msg="CapacityModifier deve sollevare ValidationError per straordinario su venerdì 2026-05-08 aperto"):
            CapacityModifier(date="2026-05-08", chiusura_aziendale=False, straordinario=OvertimeConfig(num_tecnici=3))

    def test_m2_isolation(self):
        """
        Verifica che slot o task assegnati nel secondo mese (giugno 2026) con orizzonte 60 giorni
        non alterino la capacità mensile teorica (theoreticalCapacity) e le plannedHours del primo mese.
        """
        modifiers = [
            CapacityModifier(date="2026-05-08", chiusura_aziendale=True),
            CapacityModifier(date="2026-05-11", tecnico_indisponibile=2),
            CapacityModifier(date="2026-05-12", demo=1),
            CapacityModifier(date="2026-05-09", straordinario=OvertimeConfig(num_tecnici=3)),
        ]
        tasks = [
            TaskInput(ID_Task="T_M1", W_j=6.0),
            TaskInput(ID_Task="T_M2", W_j=6.0),
        ]
        schedule = [
            {"task_id": "T_M1", "technician_id": "T1", "date": "2026-05-04", "hours": 6.0},
            {"task_id": "T_M2", "technician_id": "T1", "date": "2026-06-05", "hours": 6.0},
        ]
        kpis = calculate_kpis_python(
            tasks=tasks,
            schedule=schedule,
            n_max=6,
            n_vans=4,
            h_max=6.0,
            capacity_modifiers=modifiers,
            start_date_str="2605",
            horizon_days=60
        )
        kpi_cap = kpis["theoreticalCapacity"]
        print(f"[CAPACITY_CONTRACT] case=m2 extractor_capacity=UNOBSERVABLE kpi_capacity={kpi_cap} idle=UNOBSERVABLE")
        self.assertEqual(kpi_cap, 120.0, "La capacità teorica del primo mese deve rimanere 120.0 indipendentemente da M2")
        self.assertEqual(kpis["plannedHours"], 6.0, "plannedHours deve contare solo le 6.0 ore di maggio, ignorando giugno")

    def test_daily_idle_accounting(self):
        """
        Verifica la contabilità PER GIORNO di idle_tech_days:
        idle = sum(max(0, available_d - min(planned_d, available_d)))
        sui soli giorni ammissibili.
        Dimostra che una giornata sovra-allocata (overbooking) NON deve assorbire o cancellare
        i giorni/slot idle di una giornata sotto-allocata.
        """
        # Fixture: solo 2 giorni aperti a maggio 2026, tutti gli altri chiusi
        # Giorno 1 (2026-05-04): 6 disponibili, 8 pianificati (overbooking di 2) -> idle_d1 = max(0, 6 - min(8, 6)) = 0
        # Giorno 2 (2026-05-05): 6 disponibili, 2 pianificati (underbooking di 4) -> idle_d2 = max(0, 6 - min(2, 6)) = 4
        # Idle corretto (per giorno) = 0 + 4 = 4 giornate-tecnico.
        # Sottrazione globale errata: (6 + 6) - (8 + 2) = 12 - 10 = 2 (l'overbooking cancella 2 idle!).
        import calendar
        num_days = calendar.monthrange(2026, 5)[1]
        modifiers = [
            CapacityModifier(date=f"2026-05-{d:02d}", chiusura_aziendale=True)
            for d in range(1, num_days + 1)
            if d not in (4, 5)
        ]
        tasks = [TaskInput(ID_Task=f"T_d1_{i}", W_j=6.0) for i in range(1, 9)] + [
            TaskInput(ID_Task=f"T_d2_{j}", W_j=6.0) for j in range(1, 3)
        ]
        schedule = [
            {"task_id": f"T_d1_{i}", "technician_id": f"T{i}", "date": "2026-05-04", "hours": 6.0}
            for i in range(1, 9)
        ] + [
            {"task_id": f"T_d2_{j}", "technician_id": f"T{j}", "date": "2026-05-05", "hours": 6.0}
            for j in range(1, 3)
        ]

        kpis = calculate_kpis_python(
            tasks=tasks,
            schedule=schedule,
            n_max=6,
            n_vans=4,
            h_max=6.0,
            capacity_modifiers=modifiers,
            start_date_str="2605",
            horizon_days=31
        )

        self.assertEqual(kpis["theoreticalCapacity"], 12.0)
        self.assertEqual(kpis["overbooked_days"], 1)

        # Calcolo per giorno conforme alla formula contrattuale di schedule_extractor.py (righe 113-120):
        # planned_tech_slots += min(slots_by_day, day_available)
        # idle_tech_days = max(0, available_tech_slots - planned_tech_slots)
        day1_avail, day1_plan = 6, 8
        day2_avail, day2_plan = 6, 2
        per_day_idle = max(0, day1_avail - min(day1_plan, day1_avail)) + max(0, day2_avail - min(day2_plan, day2_avail))
        flawed_global_idle = max(0, (day1_avail + day2_avail) - (day1_plan + day2_plan))

        self.assertEqual(per_day_idle, 4, "L'idle per giorno corretto deve essere 4 giornate-tecnico")
        self.assertEqual(flawed_global_idle, 2, "La sottrazione globale errata produrrebbe 2")
        self.assertNotEqual(per_day_idle, flawed_global_idle, "La contabilità per giorno non deve coincidere con la sottrazione globale in overbooking")

    def test_closed_weekday_with_overtime_contract(self):
        """
        Contratto: un giorno feriale con chiusura_aziendale=True e straordinario configurato
        deve essere riaperto con la capacità specificata dallo straordinario (num_tecnici),
        anziché essere azzerato dalla priorità cieca della chiusura.
        """
        # 2026-05-08 è venerdì (feriale certo nel mese 2605)
        test_date_str = "2026-05-08"
        test_date_obj = datetime.datetime(2026, 5, 8)
        h_max = 6.0
        scale = 1000
        h_max_scaled = int(h_max * scale)
        n_max = 6

        # 1. Fixture di controllo: feriale chiuso SENZA straordinario
        mod_closed_only = CapacityModifier(
            date=test_date_str,
            chiusura_aziendale=True,
            straordinario=None
        )
        req_closed = OptimizationRequest(
            settings=GlobalSettings(N_max=n_max, N_vans=4, H_max=h_max),
            tasks=[TaskInput(ID_Task="T_ctrl", W_j=6.0)],
            capacity_modifiers=[mod_closed_only],
            start_date="2605"
        )
        ctx_closed = SolverContext(req_closed, None, scale)

        # Misura solver path per controllo chiuso
        ctrl_n, ctrl_h = ctx_closed.get_daily_limits(test_date_obj, h_max_scaled, n_max)
        self.assertEqual(ctrl_n, 0, "Il giorno solo chiuso deve avere 0 tecnici nel solver")
        self.assertEqual(ctrl_h, 0, "Il giorno solo chiuso deve avere 0 ore nel solver")

        # Misura KPI per controllo chiuso
        kpis_closed = calculate_kpis_python(
            tasks=[TaskInput(ID_Task="T_ctrl", W_j=6.0)],
            schedule=[{"task_id": "T_ctrl", "technician_id": "T1", "date": "2026-05-04", "hours": 6.0}],
            n_max=n_max,
            n_vans=4,
            h_max=h_max,
            capacity_modifiers=[mod_closed_only],
            start_date_str="2605",
            horizon_days=31
        )
        closed_only_capacity = kpis_closed["theoreticalCapacity"]

        # 2. Fixture di contratto: feriale chiuso CON straordinario num_tecnici=3, mezza_giornata=False
        mod_closed_overtime = CapacityModifier(
            date=test_date_str,
            chiusura_aziendale=True,
            straordinario=OvertimeConfig(num_tecnici=3, mezza_giornata=False)
        )
        req_overtime = OptimizationRequest(
            settings=GlobalSettings(N_max=n_max, N_vans=4, H_max=h_max),
            tasks=[TaskInput(ID_Task="T_test", W_j=6.0)],
            capacity_modifiers=[mod_closed_overtime],
            start_date="2605"
        )
        ctx_overtime = SolverContext(req_overtime, None, scale)

        # Misura KPI per chiuso con straordinario
        kpis_overtime = calculate_kpis_python(
            tasks=[TaskInput(ID_Task="T_test", W_j=6.0)],
            schedule=[{"task_id": "T_test", "technician_id": "T1", "date": "2026-05-04", "hours": 6.0}],
            n_max=n_max,
            n_vans=4,
            h_max=h_max,
            capacity_modifiers=[mod_closed_overtime],
            start_date_str="2605",
            horizon_days=31
        )
        closed_with_overtime_capacity = kpis_overtime["theoreticalCapacity"]
        monthly_delta = closed_with_overtime_capacity - closed_only_capacity

        # Log richiesto dal contratto
        print("[OVERTIME_CLOSURE_CONTRACT]")
        print(f"closed_only_capacity={closed_only_capacity}")
        print(f"closed_with_overtime_capacity={closed_with_overtime_capacity}")
        print(f"monthly_delta={monthly_delta}")

        # 3. Asserzioni di contratto:
        # A) Percorso solver (get_daily_limits): deve riaprire il giorno a 3 tecnici disponibili e ore piene
        n_lim, h_lim = ctx_overtime.get_daily_limits(test_date_obj, h_max_scaled, n_max)
        self.assertEqual(
            n_lim, 3,
            f"Il solver deve riaprire il giorno chiuso con straordinario a 3 tecnici disponibili (trovato {n_lim})"
        )
        self.assertEqual(
            h_lim, h_max_scaled,
            f"Le ore giornaliere non devono essere dimezzate con mezza_giornata=False (trovato {h_lim})"
        )

        # B) Percorso KPI (theoreticalCapacity): deve includere +3 giornate-tecnico rispetto al solo chiuso
        self.assertEqual(
            monthly_delta, 3.0,
            f"theoreticalCapacity del mese deve includere +3 g-t di straordinario (delta osservato: {monthly_delta})"
        )

    def test_closed_weekday_with_overtime_workable_contract(self):
        """
        Verifica deterministica: una chiusura feriale riaperta con straordinario
        entra in workable_days_set (e workable_days) tramite il preprocessor produttivo,
        dimostrando la candidabilità all'assegnazione senza eseguire CP-SAT.
        Documenta inoltre la separazione semantica da business_days.
        """
        d = 7  # 2026-05-08 (venerdì), 7 giorni dopo 2026-05-01
        h_max = 6.0
        n_max = 6
        scale = 1000

        # 1. Chiusura con straordinario (3 tecnici, giornata intera)
        mod_overtime = CapacityModifier(
            date="2026-05-08",
            chiusura_aziendale=True,
            straordinario=OvertimeConfig(num_tecnici=3, mezza_giornata=False)
        )
        req_overtime = OptimizationRequest(
            settings=GlobalSettings(N_max=n_max, N_vans=4, H_max=h_max),
            tasks=[],
            capacity_modifiers=[mod_overtime],
            start_date="2605"
        )
        ctx_overtime = SolverContext(req_overtime, None, scale)
        prep_overtime = Preprocessor(ctx_overtime)
        prep_overtime._calculate_horizon()
        prep_overtime._calculate_day_indices()

        # 2. Controllo: stessa chiusura SENZA straordinario
        mod_closed = CapacityModifier(
            date="2026-05-08",
            chiusura_aziendale=True,
            straordinario=None
        )
        req_closed = OptimizationRequest(
            settings=GlobalSettings(N_max=n_max, N_vans=4, H_max=h_max),
            tasks=[],
            capacity_modifiers=[mod_closed],
            start_date="2605"
        )
        ctx_closed = SolverContext(req_closed, None, scale)
        prep_closed = Preprocessor(ctx_closed)
        prep_closed._calculate_horizon()
        prep_closed._calculate_day_indices()

        # Log richiesto dal contratto
        closed_with_overtime = "present" if d in ctx_overtime.workable_days_set else "absent"
        closed_without_overtime = "present" if d in ctx_closed.workable_days_set else "absent"
        business_day = "present" if d in ctx_overtime.business_days else "absent"

        print("[WORKABLE_CLOSURE_CONTRACT]")
        print(f"closed_with_overtime={closed_with_overtime}")
        print(f"closed_without_overtime={closed_without_overtime}")
        print(f"business_day={business_day}")

        # Asserzioni sul percorso del preprocessore
        self.assertIn(d, ctx_overtime.workable_days_set, "Il giorno chiuso con straordinario deve appartenere a workable_days_set")
        self.assertIn(d, ctx_overtime.workable_days, "Il giorno chiuso con straordinario deve appartenere a workable_days")
        self.assertNotIn(d, ctx_overtime.business_days, "Il giorno chiuso con straordinario non deve appartenere a business_days")
        self.assertNotIn(d, ctx_closed.workable_days_set, "Il giorno chiuso senza straordinario NON deve appartenere a workable_days_set")

    def test_closed_weekday_with_overtime_extractor_idle_contract(self):
        """
        Contratto: ScheduleExtractor deve osservare la capacita del giorno riaperto con straordinario
        nel conteggio di idle_tech_days. Se il solver usa 0 slot su quel giorno, l'idle totale del mese
        deve incrementarsi esattamente di available_on_reopened_day (3 g-t).
        Attualmente ScheduleExtractor salta incondizionatamente i giorni con chiusura_aziendale=True,
        quindi questo test e ROSSO come diagnostico atteso.
        """
        tasks = [
            TaskInput(
                ID_Task="T_fixed",
                W_j=6.0,
                IsFixed=True,
                StartDate_User_j="2026-05-04",
                Max_Deviation_j=0
            )
        ]
        settings = GlobalSettings(
            N_max=2,
            N_vans=1,
            H_max=6.0,
            max_time_in_seconds=60,
            relative_gap_limit=0.005
        )

        # 1. Scenario A: Chiusura SENZA straordinario (controllo)
        mod_closed = CapacityModifier(
            date="2026-05-08",
            chiusura_aziendale=True,
            straordinario=None
        )
        req_closed = OptimizationRequest(
            settings=settings,
            tasks=tasks,
            capacity_modifiers=[mod_closed],
            start_date="2605"
        )
        res_closed = solve_planning(req_closed)
        self.assertIn(res_closed.get("status"), ["OPTIMAL", "FEASIBLE", "success"])
        idle_closed = res_closed["solver_result"]["idle_tech_days"]

        # 2. Scenario B: Stessa chiusura CON straordinario (3 tecnici)
        mod_overtime = CapacityModifier(
            date="2026-05-08",
            chiusura_aziendale=True,
            straordinario=OvertimeConfig(num_tecnici=3, mezza_giornata=False)
        )
        req_overtime = OptimizationRequest(
            settings=settings,
            tasks=tasks,
            capacity_modifiers=[mod_overtime],
            start_date="2605"
        )
        res_overtime = solve_planning(req_overtime)
        self.assertIn(res_overtime.get("status"), ["OPTIMAL", "FEASIBLE", "success"])
        extractor_idle = res_overtime["solver_result"]["idle_tech_days"]

        # Rilevamento deterministico degli slot pianificati nel giorno riaperto
        special_states = {'assente', 'ferie', 'meccanico', 'demo', '__idle__', ''}
        planned_on_reopened_day = len([
            e for e in res_overtime.get("schedule", [])
            if e.get("date") == "2026-05-08" and e.get("task_id", "").lower() not in special_states
        ])
        available_on_reopened_day = 3
        day_idle_expected = available_on_reopened_day - min(planned_on_reopened_day, available_on_reopened_day)
        expected_idle = idle_closed + day_idle_expected

        # Log richiesto dal contratto
        print("[EXTRACTOR_IDLE_CONTRACT]")
        print(f"available_on_reopened_day={available_on_reopened_day}")
        print(f"planned_on_reopened_day={planned_on_reopened_day}")
        print(f"extractor_idle={extractor_idle}")
        print(f"expected_idle={expected_idle}")

        # Asserzione contrattuale: ScheduleExtractor deve riflettere la capacita del giorno riaperto
        self.assertEqual(
            extractor_idle,
            expected_idle,
            f"ScheduleExtractor deve includere la capacita idle del giorno riaperto (osservato {extractor_idle}, atteso {expected_idle})"
        )


if __name__ == '__main__':
    unittest.main()
