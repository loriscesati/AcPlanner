import sys
import os
import json
import logging

sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from models import OptimizationRequest, GlobalSettings, TaskInput, CapacityModifier, OvertimeConfig
from services.job_manager import job_manager, JobStatus
import asyncio
from fastapi import BackgroundTasks
from main import optimize_planning

# Configure logging capture
log_records = []
class ListHandler(logging.Handler):
    def emit(self, record):
        log_records.append(record.getMessage())

handler = ListHandler()
logging.getLogger("acplanner.main").addHandler(handler)
logging.getLogger("acplanner.main").setLevel(logging.DEBUG)

def test_reuse_flow():
    tasks = [
        TaskInput(
            ID_Task="Cantiere_Alpha",
            W_j=16.0,
            Due_Date="2026-05-30"
        ),
        TaskInput(
            ID_Task="Cantiere_Beta",
            W_j=8.0,
            Due_Date="2026-05-30"
        )
    ]
    req = OptimizationRequest(
        start_date="2605",
        horizon_days=31,
        settings=GlobalSettings(
            N_max=6,
            N_vans=4,
            H_max=8.0,
            max_time_in_seconds=60
        ),
        tasks=tasks,
        capacity_modifiers=[]
    )

    async def run_flow():
        bg = BackgroundTasks()
        resp = await optimize_planning(req, bg)
        jid = resp["job_id"]
        await bg()
        return jid

    jid = asyncio.run(run_flow())

    job = job_manager.get_job(jid)
    assert job is not None
    assert job["status"] == JobStatus.DONE, f"Expected DONE, got {job['status']}"

    # Verify that "reused formatted_results" and "reused kpis" appear in logs
    reused_formatted = any("reused formatted_results" in msg for msg in log_records)
    reused_kpis = any("reused kpis" in msg for msg in log_records)

    assert reused_formatted, f"Log did not contain 'reused formatted_results'! Logs: {log_records}"
    assert reused_kpis, f"Log did not contain 'reused kpis'! Logs: {log_records}"

    print("PASS: Verified 'reused' in logs for both formatted_results and kpis!")
    print(f"Job completed successfully: {jid}")


def test_standby_status_contract():
    from fastapi.testclient import TestClient
    from main import app

    client = TestClient(app)

    task_active = TaskInput(
        ID_Task="Cantiere_Attivo_1",
        W_j=8.0,
        Due_Date="2026-05-30",
        IsStandby=False,
    )
    task_standby = TaskInput(
        ID_Task="Cantiere_In_Standby_2",
        W_j=8.0,
        Due_Date="2026-05-30",
        IsStandby=True,
    )

    input_tasks = [task_active, task_standby]
    input_ids = [t.ID_Task for t in input_tasks]
    candidate_ids = [
        t.ID_Task for t in input_tasks if not getattr(t, "Is_Standby", False)
    ]
    excluded_task_ids = [
        t.ID_Task for t in input_tasks if getattr(t, "Is_Standby", False)
    ]

    payload = {
        "start_date": "2605",
        "settings": {
            "N_max": 4,
            "N_vans": 2,
            "H_max": 8.0,
            "max_time_in_seconds": 60,
        },
        "tasks": [t.model_dump(by_alias=True) for t in input_tasks],
        "capacity_modifiers": [],
    }

    # 1. Chiamata reale POST /optimize
    post_resp = client.post("/optimize", json=payload)
    assert (
        post_resp.status_code == 200
    ), f"POST /optimize fallita: {post_resp.text}"
    job_id = post_resp.json()["job_id"]
    assert job_id, "Job ID mancante nella risposta di /optimize"

    # 2. Chiamata reale GET /status/{job_id}
    status_resp = client.get(f"/status/{job_id}")
    assert status_resp.status_code == 200, f"GET /status fallita: {status_resp.text}"
    job_data = status_resp.json()
    assert job_data.get("status") in [
        JobStatus.DONE,
        JobStatus.OPTIMAL,
        JobStatus.FEASIBLE,
    ], f"Stato job non terminale: {job_data.get('status')}"

    # 3. Analisi dei campi restituiti
    returned_tasks = job_data.get("tasks") or []
    returned_task_ids = [t["ID_Task"] for t in returned_tasks]

    schedule = job_data.get("schedule") or []
    scheduled_task_ids = set(e["task_id"] for e in schedule)
    standby_scheduled = any(tid in scheduled_task_ids for tid in excluded_task_ids)

    # 4. LOG RICHIESTO DAL CONTRATTO
    print(
        f"[STANDBY_STATUS_CONTRACT] input={len(input_ids)} "
        f"candidates={len(candidate_ids)} returned={len(returned_task_ids)} "
        f"standby_scheduled={'true' if standby_scheduled else 'false'}"
    )

    # 5. Asserzioni sul contratto effettivo
    # Il task in stand-by non deve entrare nello schedule del solver
    assert not standby_scheduled, (
        f"Il task in stand-by {excluded_task_ids} non deve essere pianificato nello schedule!"
    )

    # Il task attivo deve essere presente nei candidati e nei task restituiti
    assert "Cantiere_Attivo_1" in candidate_ids
    assert "Cantiere_Attivo_1" in returned_task_ids

    # Il task in stand-by è stato escluso dai candidati prima del solver
    assert "Cantiere_In_Standby_2" in excluded_task_ids
    assert "Cantiere_In_Standby_2" not in candidate_ids

    # Nel contratto attuale, JobStatusResponse.tasks restituisce i task candidati arricchiti con metriche solver
    assert returned_task_ids == candidate_ids, (
        f"Contratto task restituiti: attesi solo candidati {candidate_ids}, trovati {returned_task_ids}"
    )

    print("PASS: Verified standby status contract!")


def test_hmax_progress_contract():
    from fastapi.testclient import TestClient
    from main import app

    client = TestClient(app)

    # Caso minimo pianificabile con H_max=8.0, 1 task non ambiguo
    # W_j=8.0 con N_max_local_j=1 richiede esattamente 1 giorno da 8 ore con 1 tecnico
    task = TaskInput(
        ID_Task="Task_Hmax_8",
        W_j=8.0,
        Due_Date="2026-05-30",
        N_max_local_j=1,
        IsStandby=False,
    )

    payload = {
        "start_date": "2605",
        "settings": {
            "N_max": 2,
            "N_vans": 1,
            "H_max": 8.0,
            "max_time_in_seconds": 60,
        },
        "tasks": [task.model_dump(by_alias=True)],
        "capacity_modifiers": [],
    }

    # 1. Chiamata reale POST /optimize
    post_resp = client.post("/optimize", json=payload)
    assert (
        post_resp.status_code == 200
    ), f"POST /optimize fallita: {post_resp.text}"
    job_id = post_resp.json()["job_id"]
    assert job_id, "Job ID mancante"

    # 2. Chiamata reale GET /status/{job_id}
    status_resp = client.get(f"/status/{job_id}")
    assert status_resp.status_code == 200, f"GET /status fallita: {status_resp.text}"
    job_data = status_resp.json()
    assert job_data.get("status") in [
        JobStatus.DONE,
        JobStatus.OPTIMAL,
        JobStatus.FEASIBLE,
    ], f"Stato job non terminale: {job_data.get('status')}"

    # 2.1 Verifica diagnostiche solver (contratto HTTP terminale)
    is_terminal = job_data.get("status") in [
        JobStatus.DONE,
        "done",
        JobStatus.OPTIMAL,
        JobStatus.FEASIBLE,
    ]
    diag_present = (
        "solverDiagnostics" in job_data
        and job_data["solverDiagnostics"] is not None
        and len(job_data["solverDiagnostics"]) > 0
    )
    valid_shape = (
        diag_present
        and isinstance(job_data["solverDiagnostics"], dict)
        and "tasks" in job_data["solverDiagnostics"]
        and "global" in job_data["solverDiagnostics"]
        and isinstance(job_data["solverDiagnostics"]["tasks"], dict)
        and len(job_data["solverDiagnostics"]["tasks"]) > 0
        and isinstance(job_data["solverDiagnostics"]["global"], dict)
        and len(job_data["solverDiagnostics"]["global"]) > 0
    )

    print(
        f"[HTTP_DIAGNOSTICS_TEST] terminal={'true' if is_terminal else 'false'} "
        f"present={'true' if diag_present else 'false'} "
        f"shape={'valid' if valid_shape else 'invalid'}"
    )

    if not is_terminal:
        assert not diag_present, "solverDiagnostics non deve essere presente in payload non terminale"
    else:
        assert diag_present, "solverDiagnostics assente nella risposta terminale HTTP di /status"
        assert valid_shape, (
            f"solverDiagnostics ha una struttura non valida o incompleta: {job_data.get('solverDiagnostics')}"
        )

    # 3. Estrazione progresso del task nel payload di risposta
    returned_tasks = job_data.get("tasks") or []
    matching_task = next(
        (t for t in returned_tasks if t["ID_Task"] == "Task_Hmax_8"), None
    )
    assert matching_task is not None, "Task_Hmax_8 non trovato nei tasks restituiti"
    task_progress = matching_task.get("progress_real")

    # 4. Ore pianificate nello schedule grezzo
    schedule = job_data.get("schedule") or []
    task_schedule_entries = [e for e in schedule if e["task_id"] == "Task_Hmax_8"]
    planned_hours = sum(e["hours"] for e in task_schedule_entries)
    planned_dates = {e["date"] for e in task_schedule_entries}

    # 5. Progresso ed ore rappresentati negli slot/formatted_results (stesso ID e data, tecnici fungibili)
    formatted_results = job_data.get("formatted_results") or []
    gantt_slots = []
    for day in formatted_results:
        slots = day.get("slots") or []
        # Sanity check: slots.length == N_max (qui 2) e null = slot vuoto
        assert len(slots) == 2, f"Attesi 2 slot per giorno, trovati {len(slots)}"
        if day["date"] in planned_dates:
            for s in slots:
                if s and s.get("task_id") == "Task_Hmax_8":
                    gantt_slots.append(s)

    assert len(gantt_slots) > 0, "Nessuno slot trovato nel Gantt per Task_Hmax_8 nelle date pianificate"
    gantt_progress = gantt_slots[0].get("progress_real")

    # Verifica separata che la somma delle ore pianificate sia invariata
    formatted_hours = sum(s.get("hours", 0.0) for s in gantt_slots)
    assert abs(formatted_hours - planned_hours) < 1e-4, (
        f"Ore alterate tra schedule ({planned_hours}) e Gantt ({formatted_hours})"
    )

    comparable = True
    print(
        f"[HMAX_PROGRESS_CONTRACT] h_max=8.0 "
        f"task_progress={task_progress} gantt_progress={gantt_progress} "
        f"planned_hours={planned_hours} comparable={'true' if comparable else 'false'}"
    )

    # 6. Asserzione sul contratto: task progress vs Gantt progress
    assert task_progress == gantt_progress, (
        f"Incoerenza contratto progresso con H_max=8.0: "
        f"task_progress={task_progress} vs gantt_progress={gantt_progress}"
    )


def test_recompute_hmax_contract():
    from fastapi.testclient import TestClient
    from main import app

    client = TestClient(app)

    task_id = "Task_Recompute_Hmax_8"
    target_hours = 8.0
    scheduled_date = "2026-05-04"
    n_max = 2

    task = TaskInput(
        ID_Task=task_id,
        W_j=target_hours,
        Due_Date="2026-05-30",
        N_max_local_j=1,
        IsStandby=False,
    )

    payload = {
        "start_date": "2605",
        "settings": {
            "N_max": n_max,
            "N_vans": 1,
            "H_max": 8.0,
            "max_time_in_seconds": 60,
        },
        "tasks": [task.model_dump(by_alias=True)],
        "capacity_modifiers": [],
        "schedule": [
            {
                "task_id": task_id,
                "technician_id": "T1",
                "date": scheduled_date,
                "hours": target_hours,
            }
        ],
    }

    # 1. Chiamata reale POST /recompute
    post_resp = client.post("/recompute", json=payload)
    assert post_resp.status_code == 200, f"POST /recompute fallita: {post_resp.text}"
    job_data = post_resp.json()
    assert job_data.get("status") in [
        JobStatus.DONE,
        "done",
        JobStatus.OPTIMAL,
        JobStatus.FEASIBLE,
    ], f"Stato job non terminale: {job_data.get('status')}"

    # 2. Estrazione progresso del task nel payload di risposta
    returned_tasks = job_data.get("tasks") or []
    matching_task = next((t for t in returned_tasks if t["ID_Task"] == task_id), None)
    assert matching_task is not None, f"{task_id} non trovato nei tasks restituiti da /recompute"
    task_progress = matching_task.get("progress_real")

    # 3. Ore pianificate nello schedule grezzo restituito
    schedule = job_data.get("schedule") or []
    task_schedule_entries = [e for e in schedule if e["task_id"] == task_id]
    planned_hours = sum(e["hours"] for e in task_schedule_entries)
    planned_dates = {e["date"] for e in task_schedule_entries}
    assert scheduled_date in planned_dates, f"Data {scheduled_date} non presente nello schedule restituito"
    assert abs(planned_hours - target_hours) < 1e-4, f"Ore schedule alterate: {planned_hours} vs {target_hours}"

    # 4. Progresso ed ore rappresentati negli slot/formatted_results (stesso ID e data, tecnici fungibili)
    formatted_results = job_data.get("formatted_results") or []
    gantt_slots = []
    for day in formatted_results:
        slots = day.get("slots") or []
        # Sanity check: slots.length == N_max (qui 2) e null = slot vuoto
        assert len(slots) == n_max, f"Attesi {n_max} slot per giorno, trovati {len(slots)}"
        if day["date"] in planned_dates:
            for s in slots:
                if s and s.get("task_id") == task_id:
                    gantt_slots.append(s)

    assert len(gantt_slots) > 0, f"Nessuno slot trovato nel Gantt per {task_id} nelle date pianificate"
    gantt_progress = gantt_slots[0].get("progress_real")

    # Verifica che la somma delle ore pianificate nel Gantt coincida con lo schedule (8.0)
    formatted_hours = sum(s.get("hours", 0.0) for s in gantt_slots)
    assert abs(formatted_hours - planned_hours) < 1e-4, (
        f"Ore alterate tra schedule ({planned_hours}) e Gantt ({formatted_hours})"
    )

    print(
        f"[RECOMPUTE_HMAX_CONTRACT] h_max=8.0 "
        f"task_progress={task_progress} gantt_progress={gantt_progress} "
        f"planned_hours={planned_hours} status={post_resp.status_code}"
    )

    # 5. Asserzione sul contratto: task progress vs Gantt progress
    assert task_progress == gantt_progress, (
        f"Incoerenza contratto progresso in /recompute con H_max=8.0: "
        f"task_progress={task_progress} vs gantt_progress={gantt_progress}"
    )


def test_trasferta_closure_overtime_contract():
    """Test di contratto: una trasferta fissa su un feriale con
    chiusura_aziendale=True e straordinario da 3 tecnici deve
    completare il job senza BackendConsistencyError.

    Il bug è in main.py is_date_workable che controlla
    chiusura_aziendale PRIMA di straordinario, restituendo False
    anche se il giorno è riaperto con overtime. Questo fa fallire
    il post-processing della trasferta con BackendConsistencyError.
    """
    from fastapi.testclient import TestClient
    from main import app

    client = TestClient(app)

    # ── Parametri comuni ──
    task_id = "Trasferta_Closure_Test"
    reopened_date = "2026-05-08"  # venerdì, offset 7 da 2026-05-01
    h_max = 8.0
    n_max = 3

    # Task trasferta da 1 giorno: W_j=8.0 con N_max_local_j=1 → 1 giorno pieno
    task = TaskInput(
        ID_Task=task_id,
        W_j=h_max,
        Due_Date="2026-05-30",
        N_max_local_j=1,
        IsFixed=True,
        StartDate_User_j=reopened_date,
        Max_Deviation_j=0,
        IsTrasferta=True,
        IsStandby=False,
    )

    settings = {
        "N_max": n_max,
        "N_vans": 2,
        "H_max": h_max,
        "max_time_in_seconds": 60,
    }

    # ── Scenario A: giorno aperto, nessun modifier ──
    payload_control = {
        "start_date": "2605",
        "settings": settings,
        "tasks": [task.model_dump(by_alias=True)],
        "capacity_modifiers": [],
    }

    post_a = client.post("/optimize", json=payload_control)
    assert post_a.status_code == 200, f"POST /optimize (A) fallita: {post_a.text}"
    jid_a = post_a.json()["job_id"]

    status_a = client.get(f"/status/{jid_a}")
    assert status_a.status_code == 200
    job_a = status_a.json()
    control_status = job_a.get("status")

    # Scenario A deve completarsi (sanity del test)
    assert control_status in [
        JobStatus.DONE, JobStatus.OPTIMAL, JobStatus.FEASIBLE,
    ], f"Scenario A non terminale: {control_status}"

    # Verifica che la trasferta sia pianificata sulla data fissa
    sched_a = job_a.get("schedule") or []
    dates_a = {e["date"] for e in sched_a if e["task_id"] == task_id}
    assert reopened_date in dates_a, (
        f"Scenario A: trasferta non pianificata sul {reopened_date}. Date: {dates_a}"
    )

    # ── Scenario B: chiusura + straordinario sullo stesso giorno ──
    modifier_reopened = CapacityModifier(
        date=reopened_date,
        chiusura_aziendale=True,
        straordinario=OvertimeConfig(num_tecnici=3, mezza_giornata=False),
    )

    payload_reopened = {
        "start_date": "2605",
        "settings": settings,
        "tasks": [task.model_dump(by_alias=True)],
        "capacity_modifiers": [modifier_reopened.model_dump(by_alias=True)],
    }

    post_b = client.post("/optimize", json=payload_reopened)
    assert post_b.status_code == 200, f"POST /optimize (B) fallita: {post_b.text}"
    jid_b = post_b.json()["job_id"]

    status_b = client.get(f"/status/{jid_b}")
    assert status_b.status_code == 200
    job_b = status_b.json()
    reopened_status = job_b.get("status")

    # Determina lo schedule e la causa di fallimento
    sched_b = job_b.get("schedule") or []
    reopened_day_assignments = [
        e for e in sched_b
        if e.get("task_id") == task_id and e.get("date") == reopened_date
    ]
    scheduled_on_reopened = len(reopened_day_assignments) > 0
    reopened_day_hours = sum(e.get("hours", 0.0) for e in reopened_day_assignments)

    error_msg = job_b.get("error") or ""
    if reopened_status in [JobStatus.DONE, JobStatus.OPTIMAL, JobStatus.FEASIBLE]:
        failure_stage = "none"
    elif "Cantiere trasferta" in error_msg and "continuità" in error_msg:
        failure_stage = "postprocess"
    elif reopened_status in ["INFEASIBLE", "MODEL_INVALID", "TIMEOUT", "UNKNOWN"]:
        failure_stage = "solver"
    else:
        failure_stage = "other"

    # ── LOG ──
    print(
        f"[TRASFERTA_CLOSURE_CONTRACT]\n"
        f"control_status={control_status}\n"
        f"reopened_status={reopened_status}\n"
        f"scheduled_on_reopened_day={'yes' if scheduled_on_reopened else 'no'}\n"
        f"reopened_day_hours={reopened_day_hours}\n"
        f"failure_stage={failure_stage}",
        flush=True,
    )

    # ── Asserzioni ──
    assert control_status in [
        JobStatus.DONE, JobStatus.OPTIMAL, JobStatus.FEASIBLE,
    ], f"Controllo non risolvibile: {control_status}"

    assert reopened_status in [
        JobStatus.DONE, JobStatus.OPTIMAL, JobStatus.FEASIBLE,
    ], (
        f"Scenario B (chiusura+straordinario): atteso job completato, "
        f"ottenuto status={reopened_status} error={error_msg!r} "
        f"failure_stage={failure_stage}"
    )

    assert scheduled_on_reopened, (
        f"Scenario B: task {task_id} non assegnato sulla data riaperta {reopened_date}. "
        f"Date nello schedule: {[e.get('date') for e in sched_b]}"
    )

    assert reopened_day_hours > 0.0, (
        f"Scenario B: ore sulla data riaperta {reopened_date} devono essere positive, ottenuto {reopened_day_hours}"
    )

    all_reopened_assignments = [e for e in sched_b if e.get("date") == reopened_date]
    distinct_techs_reopened = {e.get("technician_id") for e in all_reopened_assignments}
    total_hours_reopened = sum(e.get("hours", 0.0) for e in all_reopened_assignments)
    overtime_tech_limit = modifier_reopened.straordinario.num_tecnici
    assert len(distinct_techs_reopened) <= overtime_tech_limit, (
        f"Scenario B: tecnici impiegati sulla data riaperta ({len(distinct_techs_reopened)}) "
        f"superano il limite di straordinario ({overtime_tech_limit})"
    )
    assert total_hours_reopened <= overtime_tech_limit * h_max, (
        f"Scenario B: ore totali sulla data riaperta ({total_hours_reopened}) "
        f"superano la capacità massima straordinaria ({overtime_tech_limit * h_max})"
    )


def test_optimize_weekday_overtime_http_422():
    """Verifica che POST /optimize rifiuti con 422 uno straordinario su feriale aperto."""
    from fastapi.testclient import TestClient
    from main import app
    from services.job_manager import job_manager

    client = TestClient(app)

    # 1. Payload invalido: mercoledì 2026-05-13 (feriale ordinario aperto) con straordinario
    payload_invalid = {
        "start_date": "2605",
        "settings": {
            "N_max": 2,
            "N_vans": 1,
            "H_max": 8.0,
            "max_time_in_seconds": 60,
        },
        "tasks": [
            {
                "ID_Task": "Task_HTTP_Test",
                "W_j": 8.0,
                "Due_Date": "2026-05-30",
                "N_max_local_j": 1,
                "IsStandby": False,
            }
        ],
        "capacity_modifiers": [
            {
                "date": "2026-05-13",
                "chiusura_aziendale": False,
                "straordinario": {
                    "num_tecnici": 3,
                    "mezza_giornata": False,
                },
            }
        ],
    }

    # Conta i job prima della richiesta per verificare che nessun job venga creato
    job_count_before = len(job_manager.jobs)

    resp_invalid = client.post("/optimize", json=payload_invalid)
    weekday_open_status = resp_invalid.status_code

    # Verifica assenza di job creato
    job_count_after = len(job_manager.jobs)
    assert job_count_after == job_count_before, (
        f"Richiesta 422 non deve creare alcun job nel job_manager (prima={job_count_before}, dopo={job_count_after})"
    )

    # 2. Controllo positivo: medesimo payload SENZA straordinario (schema valido)
    payload_control = {
        "start_date": "2605",
        "settings": {
            "N_max": 2,
            "N_vans": 1,
            "H_max": 8.0,
            "max_time_in_seconds": 60,
        },
        "tasks": [
            {
                "ID_Task": "Task_HTTP_Test",
                "W_j": 8.0,
                "Due_Date": "2026-05-30",
                "N_max_local_j": 1,
                "IsStandby": False,
            }
        ],
        "capacity_modifiers": [
            {
                "date": "2026-05-13",
                "chiusura_aziendale": False,
                "tecnico_indisponibile": 1,
            }
        ],
    }

    resp_control = client.post("/optimize", json=payload_control)
    control_status = resp_control.status_code

    # Log richiesto dal contratto
    print(
        f"[OVERTIME_HTTP_CONTRACT]\n"
        f"route=optimize\n"
        f"weekday_open_status={weekday_open_status}\n"
        f"control_status={control_status}",
        flush=True,
    )

    # Asserzioni
    assert weekday_open_status == 422, f"Atteso status 422 per /optimize con straordinario feriale aperto, ottenuto {weekday_open_status}"
    assert control_status == 200, (
        f"Atteso status 200 per il controllo positivo /optimize, ottenuto {control_status}: {resp_control.text}"
    )

    err_details = resp_invalid.json().get("detail", [])
    has_capacity_err = any(
        "capacity_modifiers" in loc or "straordinario" in str(err)
        for err in err_details
        for loc in [err.get("loc", [])]
    )
    assert has_capacity_err, f"L'errore 422 deve attribuire il problema a capacity_modifiers/straordinario: {err_details}"


def test_recompute_weekday_overtime_http_422():
    """Verifica che POST /recompute rifiuti con 422 uno straordinario su feriale aperto."""
    from fastapi.testclient import TestClient
    from main import app

    client = TestClient(app)

    task_id = "Task_Recompute_HTTP_Test"
    # 1. Payload invalido: mercoledì 2026-05-13 con straordinario
    payload_invalid = {
        "start_date": "2605",
        "settings": {
            "N_max": 2,
            "N_vans": 1,
            "H_max": 8.0,
            "max_time_in_seconds": 60,
        },
        "tasks": [
            {
                "ID_Task": task_id,
                "W_j": 8.0,
                "Due_Date": "2026-05-30",
                "N_max_local_j": 1,
                "IsStandby": False,
            }
        ],
        "capacity_modifiers": [
            {
                "date": "2026-05-13",
                "chiusura_aziendale": False,
                "straordinario": {
                    "num_tecnici": 3,
                    "mezza_giornata": False,
                },
            }
        ],
        "schedule": [
            {
                "task_id": task_id,
                "technician_id": "T1",
                "date": "2026-05-04",
                "hours": 8.0,
            }
        ],
    }

    resp_invalid = client.post("/recompute", json=payload_invalid)
    weekday_open_status = resp_invalid.status_code

    # 2. Controllo positivo: medesimo payload SENZA straordinario (schema valido)
    payload_control = {
        "start_date": "2605",
        "settings": {
            "N_max": 2,
            "N_vans": 1,
            "H_max": 8.0,
            "max_time_in_seconds": 60,
        },
        "tasks": [
            {
                "ID_Task": task_id,
                "W_j": 8.0,
                "Due_Date": "2026-05-30",
                "N_max_local_j": 1,
                "IsStandby": False,
            }
        ],
        "capacity_modifiers": [
            {
                "date": "2026-05-13",
                "chiusura_aziendale": False,
                "tecnico_indisponibile": 1,
            }
        ],
        "schedule": [
            {
                "task_id": task_id,
                "technician_id": "T1",
                "date": "2026-05-04",
                "hours": 8.0,
            }
        ],
    }

    resp_control = client.post("/recompute", json=payload_control)
    control_status = resp_control.status_code

    # Log richiesto dal contratto
    print(
        f"[OVERTIME_HTTP_CONTRACT]\n"
        f"route=recompute\n"
        f"weekday_open_status={weekday_open_status}\n"
        f"control_status={control_status}",
        flush=True,
    )

    # Asserzioni
    assert weekday_open_status == 422, f"Atteso status 422 per /recompute con straordinario feriale aperto, ottenuto {weekday_open_status}"
    assert control_status == 200, (
        f"Atteso status 200 per il controllo positivo /recompute, ottenuto {control_status}: {resp_control.text}"
    )

    err_details = resp_invalid.json().get("detail", [])
    has_capacity_err = any(
        "capacity_modifiers" in loc or "straordinario" in str(err)
        for err in err_details
        for loc in [err.get("loc", [])]
    )
    assert has_capacity_err, f"L'errore 422 deve attribuire il problema a capacity_modifiers/straordinario: {err_details}"


if __name__ == "__main__":
    test_reuse_flow()
    test_standby_status_contract()
    test_hmax_progress_contract()
    test_trasferta_closure_overtime_contract()
    test_optimize_weekday_overtime_http_422()
