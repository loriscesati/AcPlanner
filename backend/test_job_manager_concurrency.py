import sys
import os
import threading
import time
import random
import logging

sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from services.job_manager import JobManager, JobStatus

logging.basicConfig(level=logging.INFO)

def test_preemption_and_readers():
    """
    Test preemption: Job 1 is started, then Job 2 is started while Job 1 is in progress.
    Concurrent reader threads poll get_job and is_job_active.
    Job 1 must end up FAILED with 'Sostituito da un nuovo calcolo.'
    Job 2 must be the active job.
    Final state: exactly 1 active, exactly 1 FAILED-sostituito.
    """
    jm = JobManager()
    errors = []
    barrier = threading.Barrier(2)
    job1_id = None
    job2_id = None

    stop_readers = threading.Event()

    def reader(reader_id):
        try:
            while not stop_readers.is_set():
                if jm.active_job_id:
                    job = jm.get_job(jm.active_job_id)
                    if job:
                        _ = job.get("status")
                        _ = jm.is_job_active(job["job_id"])
                time.sleep(0.001)
        except Exception as e:
            errors.append(f"Reader {reader_id} error: {e}")

    def worker_1():
        nonlocal job1_id
        try:
            job1_id = jm.create_job()
            barrier.wait() # Synced with worker 2
            for p in range(1, 50, 10):
                jm.update_job(job1_id, status=JobStatus.PROCESSING, progress=p)
                time.sleep(0.005)
            # Try to mark as done
            jm.update_job(job1_id, status=JobStatus.DONE, progress=100)
        except Exception as e:
            errors.append(f"Worker 1 error: {e}")

    def worker_2():
        nonlocal job2_id
        try:
            barrier.wait() # Wait for worker 1 to have created job1
            time.sleep(0.01) # Let worker 1 make some progress
            job2_id = jm.create_job() # Supersedes job 1!
            for p in range(1, 100, 20):
                jm.update_job(job2_id, status=JobStatus.PROCESSING, progress=p)
                time.sleep(0.003)
            jm.update_job(job2_id, status=JobStatus.DONE, progress=100)
        except Exception as e:
            errors.append(f"Worker 2 error: {e}")

    readers = [threading.Thread(target=reader, args=(i,)) for i in range(10)]
    for r in readers:
        r.start()

    w1 = threading.Thread(target=worker_1)
    w2 = threading.Thread(target=worker_2)
    w1.start()
    w2.start()

    w1.join()
    w2.join()
    stop_readers.set()
    for r in readers:
        r.join()

    assert not errors, f"Errors: {errors}"
    assert jm.active_job_id == job2_id, f"Expected active job to be {job2_id}, got {jm.active_job_id}"

    j1 = jm.get_job(job1_id)
    assert j1 is not None
    assert j1["status"] == JobStatus.FAILED, f"Job 1 should be FAILED, got {j1['status']}"
    assert j1["error"] == "Sostituito da un nuovo calcolo.", f"Job 1 error mismatch: {j1.get('error')}"

    j2 = jm.get_job(job2_id)
    assert j2 is not None
    assert j2["status"] == JobStatus.DONE
    assert j2["error"] is None

    # Count: esattamente uno attivo, al più uno FAILED-sostituito
    active_count = sum(1 for jid, j in jm.jobs.items() if jm.is_job_active(jid))
    failed_replaced_count = sum(1 for j in jm.jobs.values() if j.get("error") == "Sostituito da un nuovo calcolo.")
    assert active_count == 1
    assert failed_replaced_count == 1
    print("PASS: test_preemption_and_readers passed cleanly (1 attivo, 1 FAILED-sostituito).")

def test_high_concurrency_stress():
    """
    Stress test with 20 threads performing interleaved create_job, update_job, get_job, is_job_active.
    Asserts no KeyError, no exceptions, and consistent final state.
    """
    jm = JobManager()
    num_threads = 20
    errors = []

    def worker(worker_id):
        try:
            for _ in range(10):
                jid = jm.create_job()
                for p in range(0, 100, 25):
                    jm.update_job(jid, status=JobStatus.PROCESSING, progress=p)
                    job = jm.get_job(jid)
                    assert job is not None
                    _ = jm.is_job_active(jid)
                    time.sleep(0.001)
                jm.update_job(jid, status=JobStatus.DONE, progress=100)
        except Exception as e:
            errors.append(f"Worker {worker_id} error: {e}")

    threads = [threading.Thread(target=worker, args=(i,)) for i in range(num_threads)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()

    assert not errors, f"Errors: {errors}"
    assert jm.active_job_id in jm.jobs
    assert jm.is_job_active(jm.active_job_id)
    for jid, job in jm.jobs.items():
        if job.get("status") == JobStatus.FAILED:
            assert job.get("error") == "Sostituito da un nuovo calcolo."
        elif job.get("status") != JobStatus.DONE:
            # Active job may be in DONE or PROCESSING depending on final update
            assert jid == jm.active_job_id
    print(f"PASS: test_high_concurrency_stress passed with {num_threads} threads and {len(jm.jobs)} jobs.")

if __name__ == "__main__":
    test_preemption_and_readers()
    test_high_concurrency_stress()
    print("ALL CONCURRENCY TESTS PASSED!")
