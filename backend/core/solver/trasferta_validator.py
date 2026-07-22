import datetime
from typing import List, Dict, Any

def validate_trasferta_task(task: Any, settings: Any, workable_days_set: set, start_date: datetime.datetime, horizon_days: int) -> Dict[str, Any]:
    """
    Funzione pura di validazione per i cantieri trasferta.
    Valuta se esiste almeno una finestra valida che rispetti la continuità lavorativa.
    """
    task_id = getattr(task, 'ID_Task', '')
    is_trasferta = getattr(task, 'Is_Trasferta', False)

    if not is_trasferta:
        return {
            "task_id": task_id,
            "is_trasferta": False,
            "feasible": True,
            "required_consecutive_days": 0,
            "candidate_windows_examined": [],
            "blocking_days": [],
            "reason_code": "not_applicable",
            "human_message": "Cantiere non in trasferta."
        }

    h_max = settings.H_max
    profile = task.get_work_profile(h_max)
    required_consecutive_days = profile.days_pieni + (1 if profile.has_residuo else 0)

    if required_consecutive_days > horizon_days:
        msg = f"Cantiere {task_id} richiede {required_consecutive_days} giorni consecutivi, che supera la durata dell'orizzonte mensile ({horizon_days} giorni)."
        print(f"[TRASFERTA-CHECK] task={task_id} required_days={required_consecutive_days} feasible=false", flush=True)
        print(f"[TRASFERTA-CHECK] task={task_id} reason=EXCEEDS_HORIZON", flush=True)
        return {
            "task_id": task_id,
            "is_trasferta": True,
            "feasible": False,
            "required_consecutive_days": required_consecutive_days,
            "candidate_windows_examined": [],
            "blocking_days": [],
            "reason_code": "EXCEEDS_HORIZON",
            "human_message": msg
        }

    candidate_windows = []
    all_blocking_days = set()
    feasible = False

    for s in range(horizon_days - required_consecutive_days + 1):
        window_range = list(range(s, s + required_consecutive_days))
        non_workable_in_window = [d for d in window_range if d not in workable_days_set]

        window_start_date = start_date + datetime.timedelta(days=s)
        window_end_date = start_date + datetime.timedelta(days=s + required_consecutive_days - 1)
        window_str = f"{window_start_date.strftime('%Y-%m-%d')}..{window_end_date.strftime('%Y-%m-%d')}"
        candidate_windows.append(window_str)

        if not non_workable_in_window:
            feasible = True
            print(f"[TRASFERTA-CHECK] task={task_id} window={window_str} blocked_days=[]", flush=True)
        else:
            blocked_dates = []
            for d in non_workable_in_window:
                b_date = start_date + datetime.timedelta(days=d)
                blocked_dates.append(b_date.strftime('%Y-%m-%d'))
                all_blocking_days.add(b_date.strftime('%Y-%m-%d'))
            print(f"[TRASFERTA-CHECK] task={task_id} window={window_str} blocked_days={blocked_dates}", flush=True)

    print(f"[TRASFERTA-CHECK] task={task_id} required_days={required_consecutive_days} feasible={str(feasible).lower()}", flush=True)

    if feasible:
        return {
            "task_id": task_id,
            "is_trasferta": True,
            "feasible": True,
            "required_consecutive_days": required_consecutive_days,
            "candidate_windows_examined": candidate_windows,
            "blocking_days": [],
            "reason_code": "OK",
            "human_message": "Finestra valida trovata."
        }
    else:
        blocking_list = sorted(list(all_blocking_days))
        reason_code = "NO_VALID_WINDOW"
        print(f"[TRASFERTA-CHECK] task={task_id} reason={reason_code}", flush=True)

        msg = (
            f"Errore di continuità per il cantiere in trasferta {task_id}: "
            f"richiede {required_consecutive_days} giorni consecutivi di lavoro continuo, "
            f"ma non esiste alcuna finestra libera da weekend o giorni non lavorabili. "
            f"I giorni che bloccano le finestre candidate sono: {', '.join(blocking_list)}."
        )
        return {
            "task_id": task_id,
            "is_trasferta": True,
            "feasible": False,
            "required_consecutive_days": required_consecutive_days,
            "candidate_windows_examined": candidate_windows,
            "blocking_days": blocking_list,
            "reason_code": reason_code,
            "human_message": msg
        }
