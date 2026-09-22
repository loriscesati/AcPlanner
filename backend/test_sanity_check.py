import unittest
from utils import perform_sanity_check, BackendConsistencyError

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


if __name__ == '__main__':
    unittest.main()
