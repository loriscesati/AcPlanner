import sys
import os
import tracemalloc

sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from services.job_manager import JobManager, JobStatus, KEEP_FULL_PAYLOAD_JOBS

def test_pruning_and_memory():
    tracemalloc.start()
    jm = JobManager()
    jm.max_jobs_history = 200 # allow keeping 150 in history so we can verify pruned summaries

    mem_history = []
    created_job_ids = []

    # 1MB dummy payload
    payload_chunk = [{"col_" + str(c): "A" * 1000 for c in range(10)} for _ in range(100)]

    for i in range(150):
        jid = jm.create_job()
        created_job_ids.append(jid)
        jm.update_job(
            jid,
            status=JobStatus.DONE,
            gantt_grid=list(payload_chunk),
            formatted_results=list(payload_chunk),
            schedule=list(payload_chunk),
            tasks=list(payload_chunk)
        )
        current_mem, peak_mem = tracemalloc.get_traced_memory()
        mem_history.append(current_mem)

    # Now create one more job so all 150 previous jobs are evaluated by create_job
    active_jid = jm.create_job()
    current_mem, peak_mem = tracemalloc.get_traced_memory()
    tracemalloc.stop()

    print(f"Memory after 4 jobs:  {mem_history[3] / (1024 * 1024):.2f} MB")
    print(f"Memory after 10 jobs: {mem_history[9] / (1024 * 1024):.2f} MB")
    print(f"Memory after 50 jobs: {mem_history[49] / (1024 * 1024):.2f} MB")
    print(f"Memory after 100 jobs:{mem_history[99] / (1024 * 1024):.2f} MB")
    print(f"Memory after 150 jobs:{mem_history[149] / (1024 * 1024):.2f} MB")
    print(f"Memory with active:   {current_mem / (1024 * 1024):.2f} MB")

    # 1. Verifica che la memoria NON cresca linearmente (se crescesse linearmente, a 150 jobs avremmo >100MB)
    # Dovrebbe rimanere stabile intorno alla dimensione di K+1 payload (~3-10MB max per overhead python)
    assert (mem_history[149] - mem_history[3]) < 5 * 1024 * 1024, (
        f"Memory grew linearly: delta={mem_history[149] - mem_history[3]}"
    )
    assert mem_history[149] < 15 * 1024 * 1024, f"Memory exceeded 15MB: {mem_history[149]}"

    # 2. Verifica che il job attivo abbia il payload
    active_job = jm.get_job(active_jid)
    assert active_job is not None
    assert active_job["status"] == JobStatus.QUEUED
    assert not active_job.get("pruned", False)

    # 3. Verifica che gli ultimi 3 job abbiano il payload COMPLETO
    recent_3 = created_job_ids[-KEEP_FULL_PAYLOAD_JOBS:]
    assert len(recent_3) == 3
    for r_jid in recent_3:
        r_job = jm.get_job(r_jid)
        assert r_job is not None
        assert not r_job.get("pruned", False)
        assert r_job.get("gantt_grid") is not None
        assert r_job.get("formatted_results") is not None
        assert r_job.get("schedule") is not None
        assert r_job.get("tasks") is not None

    # 4. Verifica che tutti i job precedenti (1..147) siano stati potati (pruned)
    pruned_jobs = created_job_ids[:-KEEP_FULL_PAYLOAD_JOBS]
    assert len(pruned_jobs) == 147
    for p_jid in pruned_jobs:
        p_job = jm.get_job(p_jid)
        assert p_job is not None
        assert p_job.get("pruned") is True
        assert "gantt_grid" not in p_job or p_job["gantt_grid"] is None
        assert "formatted_results" not in p_job or p_job["formatted_results"] is None
        assert "schedule" not in p_job or p_job["schedule"] is None
        assert "tasks" not in p_job or p_job["tasks"] is None
        assert p_job.get("status") == JobStatus.DONE

    print("ALL PRUNING AND MEMORY TESTS PASSED!")


def test_solver_diagnostics_lifecycle():
    """
    Caratterizza la persistenza di solverDiagnostics sul job completato e il
    comportamento quando il job è full, pruned o missing (rimosso da history).
    """
    jm = JobManager()
    jm.max_jobs_history = 4
    jm.keep_full_payload_jobs = 1

    dummy_diagnostics = {
        "status": "OPTIMAL",
        "wall_time": 0.05,
        "branches": 42,
        "conflicts": 0,
    }

    # 1. Stato FULL: job terminale non potato
    jid1 = jm.create_job()
    exc_full = False
    try:
        jm.update_job(
            jid1,
            status=JobStatus.DONE,
            progress=100,
            solverDiagnostics=dummy_diagnostics,
        )
    except Exception:
        exc_full = True

    job_full = jm.get_job(jid1)
    diag_full = (
        job_full is not None
        and job_full.get("solverDiagnostics") == dummy_diagnostics
    )
    print(
        f"[JOB_DIAGNOSTICS_TEST] state=full "
        f"diagnostics_present={'true' if diag_full else 'false'} "
        f"exception={'true' if exc_full else 'false'}"
    )
    assert not exc_full, "update_job non deve sollevare eccezioni su job valido"
    assert diag_full, "solverDiagnostics deve essere conservato nel job terminale"

    # 2. Stato PRUNED: job potato da nuovi calcoli successivi
    for _ in range(2):
        other_jid = jm.create_job()
        jm.update_job(other_jid, status=JobStatus.DONE)

    job_pruned = jm.get_job(jid1)
    assert job_pruned is not None, "jid1 deve essere ancora presente nella history"
    assert job_pruned.get("pruned") is True, "jid1 deve risultare potato (pruned=True)"

    # Tentativo tardivo di update_job con solverDiagnostics su job potato
    exc_pruned = False
    try:
        jm.update_job(jid1, solverDiagnostics={"branches": 99999})
    except Exception:
        exc_pruned = True

    job_pruned_after = jm.get_job(jid1)
    diag_pruned = (
        job_pruned_after is not None
        and job_pruned_after.get("solverDiagnostics") is not None
    )
    print(
        f"[JOB_DIAGNOSTICS_TEST] state=pruned "
        f"diagnostics_present={'true' if diag_pruned else 'false'} "
        f"exception={'true' if exc_pruned else 'false'}"
    )
    assert not exc_pruned, "update_job non deve fallire su job potato"
    assert not diag_pruned, "update_job su job potato non deve reinserire solverDiagnostics"

    # 3. Stato MISSING: job del tutto rimosso dalla cronologia per superamento max_jobs_history
    for _ in range(10):
        evict_jid = jm.create_job()
        jm.update_job(evict_jid, status=JobStatus.DONE)

    assert jm.get_job(jid1) is None, "jid1 deve essere stato completamente rimosso dalla history"

    exc_missing = False
    try:
        jm.update_job(jid1, solverDiagnostics={"branches": 99999})
    except Exception:
        exc_missing = True

    diag_missing = False
    print(
        f"[JOB_DIAGNOSTICS_TEST] state=missing "
        f"diagnostics_present={'true' if diag_missing else 'false'} "
        f"exception={'true' if exc_missing else 'false'}"
    )
    assert not exc_missing, "update_job non deve sollevare KeyError su job rimosso"

    # 4. Verifica deterministica del pattern di scrittura diretta stile main.py (jobs[jid]["solverDiagnostics"] = ...)
    direct_write_key_error = False
    try:
        jm.jobs[jid1]["solverDiagnostics"] = dummy_diagnostics
    except KeyError:
        direct_write_key_error = True

    assert direct_write_key_error, (
        "La scrittura diretta jm.jobs[jid]['solverDiagnostics'] = ... DEVE sollevare KeyError su job mancante"
    )


if __name__ == "__main__":
    test_pruning_and_memory()
    test_solver_diagnostics_lifecycle()
