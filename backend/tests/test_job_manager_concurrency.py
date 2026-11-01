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


def test_stop_job_contract():
    """
    Test deterministico del contratto atomico di JobManager.stop_job:
    1. missing: segnala assenza senza KeyError ((False, None)).
    2. active (QUEUED/PROCESSING): richiede stop atomico ((True, 'stopping')),
       imposta user_stopped=True e is_job_active=False.
    3. terminal (DONE/FAILED): non muta il job e restituisce lo stato effettivo.
    4. race: interleaving deterministico tra update_job(status=DONE) e stop_job con Barrier,
       asserendo linearizzabilità (nessun stato ibrido).
    5. evicted: se il job è stato rimosso dalla history per limite di memoria,
       stop_job ritorna (False, None) senza sollevare KeyError.
    """
    # 1. Caso missing
    jm = JobManager()
    accepted, status = jm.stop_job("non-existent-job-id")
    print(
        f"[JOB_STOP_CONTRACT] case=missing "
        f"accepted={'true' if accepted else 'false'} status={status}"
    )
    assert accepted is False, "stop_job su job inesistente non deve essere accettato"
    assert status is None, "stop_job su job inesistente deve restituire status None"
    assert jm.get_job("non-existent-job-id") is None

    # 2. Caso active (QUEUED e PROCESSING)
    jid_queued = jm.create_job()
    accepted_q, status_q = jm.stop_job(jid_queued)
    job_q = jm.get_job(jid_queued)
    assert accepted_q is True
    assert status_q == "stopping"
    assert job_q.get("user_stopped") is True
    assert jm.is_job_active(jid_queued) is False

    jid_proc = jm.create_job()
    jm.update_job(jid_proc, status=JobStatus.PROCESSING, progress=30)
    accepted_p, status_p = jm.stop_job(jid_proc)
    job_p = jm.get_job(jid_proc)
    print(
        f"[JOB_STOP_CONTRACT] case=active "
        f"accepted={'true' if accepted_p else 'false'} status={status_p}"
    )
    assert accepted_p is True, "stop_job su job PROCESSING deve essere accettato"
    assert status_p == "stopping", "status di stop deve essere 'stopping'"
    assert job_p.get("user_stopped") is True, "user_stopped deve essere impostato a True"
    assert jm.is_job_active(jid_proc) is False, "is_job_active deve essere False dopo lo stop"

    # 3. Caso terminal (DONE e FAILED)
    jid_done = jm.create_job()
    jm.update_job(jid_done, status=JobStatus.DONE, progress=100)
    accepted_d, status_d = jm.stop_job(jid_done)
    job_d = jm.get_job(jid_done)
    print(
        f"[JOB_STOP_CONTRACT] case=terminal "
        f"accepted={'true' if accepted_d else 'false'} status={status_d}"
    )
    assert accepted_d is False, "stop_job su job DONE non deve essere accettato"
    assert status_d == JobStatus.DONE, "stop_job su job DONE deve restituire lo stato 'done'"
    assert job_d.get("user_stopped") is not True, "job DONE non deve avere user_stopped impostato a True"

    jid_failed = jm.create_job()
    jm.update_job(jid_failed, status=JobStatus.FAILED, error="Calcolo non riuscito")
    accepted_f, status_f = jm.stop_job(jid_failed)
    job_f = jm.get_job(jid_failed)
    assert accepted_f is False, "stop_job su job FAILED non deve essere accettato"
    assert status_f == JobStatus.FAILED, "stop_job su job FAILED deve restituire lo stato 'failed'"
    assert job_f.get("user_stopped") is not True

    # 4. Caso race (interleaving deterministico tra update_job(status=DONE) e stop_job con Barrier)
    jm_race = JobManager()
    jid_race = jm_race.create_job()
    jm_race.update_job(jid_race, status=JobStatus.PROCESSING, progress=99)

    barrier = threading.Barrier(2)
    race_outcome = {}

    def worker_done():
        barrier.wait()
        jm_race.update_job(jid_race, status=JobStatus.DONE, progress=100)

    def worker_stop():
        barrier.wait()
        race_outcome["res"] = jm_race.stop_job(jid_race)

    t_done = threading.Thread(target=worker_done)
    t_stop = threading.Thread(target=worker_stop)
    t_done.start()
    t_stop.start()
    t_done.join()
    t_stop.join()

    acc_race, stat_race = race_outcome["res"]
    job_final = jm_race.get_job(jid_race)
    print(
        f"[JOB_STOP_CONTRACT] case=race "
        f"accepted={'true' if acc_race else 'false'} status={stat_race}"
    )
    # L'esito deve essere linearizzabile:
    # O lo stop vince (accepted=True, status="stopping", user_stopped=True)
    # Oppure la finalizzazione vince (accepted=False, status=JobStatus.DONE, user_stopped is not True)
    if acc_race:
        assert stat_race == "stopping"
        assert job_final.get("user_stopped") is True
    else:
        assert stat_race == JobStatus.DONE
        assert job_final.get("user_stopped") is not True

    # 5. Caso evicted (job espulso dalla cronologia per superamento max_jobs_history)
    jm_evict = JobManager()
    jm_evict.max_jobs_history = 3
    evicted_jid = jm_evict.create_job()
    jm_evict.update_job(evicted_jid, status=JobStatus.DONE)

    # Crea ulteriori job per forzare l'eviction di evicted_jid
    for _ in range(5):
        j = jm_evict.create_job()
        jm_evict.update_job(j, status=JobStatus.DONE)

    assert jm_evict.get_job(evicted_jid) is None, "Il job deve essere stato rimosso dalla history"

    acc_evict, stat_evict = jm_evict.stop_job(evicted_jid)
    print(
        f"[JOB_STOP_CONTRACT] case=evicted "
        f"accepted={'true' if acc_evict else 'false'} status={stat_evict}"
    )
    assert acc_evict is False, "stop_job su job potato/evicted non deve essere accettato"
    assert stat_evict is None, "stop_job su job potato/evicted deve restituire None"


def test_http_stop_contract():
    """
    Test delle risposte HTTP dell'endpoint POST /optimize/stop/{job_id}
    usando un JobManager isolato montato su main.job_manager e ripristinato in finally.
    """
    from fastapi.testclient import TestClient
    import main

    client = TestClient(main.app)
    original_jm = main.job_manager
    isolated_jm = JobManager()
    main.job_manager = isolated_jm

    try:
        # 1. Caso missing
        res_missing = client.post("/optimize/stop/non-existent-uuid")
        print(f"[HTTP_STOP_CONTRACT] case=missing http={res_missing.status_code} status={res_missing.json().get('status')}")
        assert res_missing.status_code == 404, f"Atteso 404 per missing, ottenuto {res_missing.status_code}"
        assert res_missing.json() == {"detail": "Job non trovato"}

        # 2. Caso queued
        jid_q = isolated_jm.create_job()
        res_q = client.post(f"/optimize/stop/{jid_q}")
        print(f"[HTTP_STOP_CONTRACT] case=queued http={res_q.status_code} status={res_q.json().get('status')}")
        assert res_q.status_code == 200
        assert res_q.json() == {"status": "stopping", "message": "Richiesta di arresto inviata."}
        job_q = isolated_jm.get_job(jid_q)
        assert job_q is not None
        assert job_q.get("user_stopped") is True
        assert isolated_jm.is_job_active(jid_q) is False

        # 3. Caso processing
        jid_p = isolated_jm.create_job()
        isolated_jm.update_job(jid_p, status=JobStatus.PROCESSING, progress=50)
        res_p = client.post(f"/optimize/stop/{jid_p}")
        print(f"[HTTP_STOP_CONTRACT] case=processing http={res_p.status_code} status={res_p.json().get('status')}")
        assert res_p.status_code == 200
        assert res_p.json() == {"status": "stopping", "message": "Richiesta di arresto inviata."}
        job_p = isolated_jm.get_job(jid_p)
        assert job_p is not None
        assert job_p.get("user_stopped") is True
        assert isolated_jm.is_job_active(jid_p) is False

        # 4. Caso done
        jid_d = isolated_jm.create_job()
        isolated_jm.update_job(jid_d, status=JobStatus.DONE, progress=100)
        job_d_before = dict(isolated_jm.get_job(jid_d))
        res_d = client.post(f"/optimize/stop/{jid_d}")
        print(f"[HTTP_STOP_CONTRACT] case=done http={res_d.status_code} status={res_d.json().get('status')}")
        assert res_d.status_code == 200
        assert res_d.json() == {"status": "done", "message": "Il job non è in esecuzione."}
        job_d = isolated_jm.get_job(jid_d)
        assert job_d is not None
        assert job_d.get("user_stopped") is not True
        assert job_d == job_d_before, "Lo stop non deve mutare un job già terminato (DONE)"

        # 5. Caso failed
        jid_f = isolated_jm.create_job()
        isolated_jm.update_job(jid_f, status=JobStatus.FAILED, error="Timeout calcolo")
        job_f_before = dict(isolated_jm.get_job(jid_f))
        res_f = client.post(f"/optimize/stop/{jid_f}")
        print(f"[HTTP_STOP_CONTRACT] case=failed http={res_f.status_code} status={res_f.json().get('status')}")
        assert res_f.status_code == 200
        assert res_f.json() == {"status": "failed", "message": "Il job non è in esecuzione."}
        job_f = isolated_jm.get_job(jid_f)
        assert job_f is not None
        assert job_f.get("user_stopped") is not True
        assert job_f == job_f_before, "Lo stop non deve mutare un job già terminato (FAILED)"

        # 6. Caso evicted (job espulso dalla cronologia per superamento max_jobs_history)
        isolated_jm.max_jobs_history = 2
        jid_evict = isolated_jm.create_job()
        isolated_jm.update_job(jid_evict, status=JobStatus.DONE)
        for _ in range(3):
            j = isolated_jm.create_job()
            isolated_jm.update_job(j, status=JobStatus.DONE)
        assert isolated_jm.get_job(jid_evict) is None, "Il job deve essere stato rimosso dalla history"

        res_evict = client.post(f"/optimize/stop/{jid_evict}")
        print(f"[HTTP_STOP_CONTRACT] case=evicted http={res_evict.status_code} status={res_evict.json().get('status')}")
        assert res_evict.status_code == 404, f"Atteso 404 per evicted, ottenuto {res_evict.status_code}"
        assert res_evict.json() == {"detail": "Job non trovato"}

    finally:
        main.job_manager = original_jm


def test_http_stop_atomic_delegation_contract():
    """
    Verifica che POST /optimize/stop/{job_id} deleghi l'arresto al metodo atomico
    JobManager.stop_job anziché scrivere direttamente nel dizionario dei job.
    """
    from fastapi.testclient import TestClient
    import main

    client = TestClient(main.app)
    original_jm = main.job_manager
    isolated_jm = JobManager()
    main.job_manager = isolated_jm

    stop_calls = []
    real_stop_job = isolated_jm.stop_job

    def spy_stop_job(job_id: str):
        stop_calls.append(job_id)
        return real_stop_job(job_id)

    isolated_jm.stop_job = spy_stop_job

    try:
        jid = isolated_jm.create_job()
        isolated_jm.update_job(jid, status=JobStatus.PROCESSING, progress=40)

        res = client.post(f"/optimize/stop/{jid}")
        route_status = res.status_code
        manager_stop_called = "yes" if jid in stop_calls else "no"
        active_after_stop = "yes" if isolated_jm.is_job_active(jid) else "no"

        print("[JOB_STOP_ATOMIC_CONTRACT]")
        print(f"route_status={route_status}")
        print(f"manager_stop_called={manager_stop_called}")
        print(f"active_after_stop={active_after_stop}")

        assert route_status == 200, f"Atteso 200, ottenuto {route_status}"
        assert res.json().get("status") == "stopping"
        assert not isolated_jm.is_job_active(jid), "Il job non deve risultare attivo dopo lo stop"

        # Asserzione contrattuale: POST /optimize/stop deve invocare isolated_jm.stop_job(jid)
        assert stop_calls == [jid], (
            f"POST /optimize/stop/{jid} non ha invocato JobManager.stop_job({jid!r}). "
            f"Chiamate registrate dallo spy: {stop_calls}. La route accede direttamente a job_manager.jobs."
        )
    finally:
        main.job_manager = original_jm


if __name__ == "__main__":
    test_preemption_and_readers()
    test_high_concurrency_stress()
    test_stop_job_contract()
    test_http_stop_contract()
    test_http_stop_atomic_delegation_contract()
    print("ALL CONCURRENCY TESTS PASSED!")
