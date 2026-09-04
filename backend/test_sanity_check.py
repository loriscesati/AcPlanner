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

if __name__ == '__main__':
    unittest.main()
