import sys
import os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import unittest
from main import get_job_status
from services.job_manager import job_manager, JobStatus
from models import TaskInput

class TestPollStatusLightweight(unittest.TestCase):
    def test_status_response_lightweight_during_processing(self):
        # 1. Create a job
        job_id = job_manager.create_job()
        
        # In queued state:
        resp_queued = get_job_status(job_id)
        self.assertEqual(resp_queued["status"], JobStatus.QUEUED)
        self.assertEqual(resp_queued["job_id"], job_id)
        self.assertEqual(resp_queued["progress"], 0)
        self.assertNotIn("schedule", resp_queued)
        self.assertNotIn("formatted_results", resp_queued)
        self.assertNotIn("tasks", resp_queued)
        self.assertNotIn("kpis", resp_queued)
        self.assertNotIn("gantt_grid", resp_queued)
        self.assertLess(len(str(resp_queued)), 200)

        # In processing state:
        job_manager.update_job(job_id, status=JobStatus.PROCESSING, progress=50, gap=0.01)
        resp_proc = get_job_status(job_id)
        self.assertEqual(resp_proc["status"], JobStatus.PROCESSING)
        self.assertEqual(resp_proc["progress"], 50)
        self.assertEqual(resp_proc["gap"], 0.01)
        self.assertNotIn("schedule", resp_proc)
        self.assertNotIn("formatted_results", resp_proc)
        self.assertNotIn("tasks", resp_proc)
        self.assertNotIn("kpis", resp_proc)
        self.assertNotIn("gantt_grid", resp_proc)
        self.assertLess(len(str(resp_proc)), 200)

        # In terminal state (done):
        job_manager.update_job(
            job_id,
            status=JobStatus.DONE,
            progress=100,
            schedule=[{"task_id": "T1", "date": "2026-05-01"}],
            formatted_results=[{"date": "2026-05-01", "slots": []}],
            tasks=[{"ID_Task": "T1", "W_j": 8, "tecnici_richiesti": 1, "priority": 1}],
            kpis={"cost": 100},
            gantt_grid=[{"date": "2026-05-01"}]
        )
        resp_done = get_job_status(job_id)
        self.assertEqual(resp_done["status"], JobStatus.DONE)
        self.assertEqual(resp_done["progress"], 100)
        self.assertIn("schedule", resp_done)
        self.assertIn("formatted_results", resp_done)
        self.assertIn("tasks", resp_done)
        self.assertIn("kpis", resp_done)
        self.assertIn("gantt_grid", resp_done)

        # In failure state:
        job_manager.update_job(job_id, status=JobStatus.FAILED, error="Some error")
        resp_failed = get_job_status(job_id)
        self.assertEqual(resp_failed["status"], JobStatus.FAILED)
        self.assertEqual(resp_failed["error"], "Some error")

if __name__ == "__main__":
    import logging
    log_records = []
    class ListHandler(logging.Handler):
        def emit(self, record):
            log_records.append(record.getMessage())
    handler = ListHandler()
    logging.getLogger("acplanner.main").addHandler(handler)
    logging.getLogger("acplanner.main").setLevel(logging.DEBUG)

    runner = unittest.TextTestRunner()
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(TestPollStatusLightweight)
    result = runner.run(suite)
    assert result.wasSuccessful()

    # Verify debug log format
    poll_logs = [r for r in log_records if "[POLL_STATUS]" in r]
    assert len(poll_logs) >= 3, f"Expected at least 3 poll logs, found: {poll_logs}"
    print(f"Verified poll logs: {poll_logs}")
    print("ALL TESTS PASSED SUCCESSFULLY!")

    unittest.main()
