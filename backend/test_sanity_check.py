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

    def test_perform_sanity_check_blocks_mismatch(self):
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
        with self.assertRaises(BackendConsistencyError):
            perform_sanity_check(gantt_grid, kpis)

if __name__ == '__main__':
    unittest.main()
