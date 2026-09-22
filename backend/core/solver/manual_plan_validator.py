import datetime
import logging
from typing import Dict, List, Any
from models import OptimizationRequest, SolverConstantsRegistry

logger = logging.getLogger(__name__)

def validate_manual_schedule(
    request: OptimizationRequest,
    manual_schedule: Dict[str, Any]
) -> Dict[str, Any]:
    """
    Funzione diagnostica opzionale che accetta una schedulazione manuale ed esegue
    soltanto controlli sui vincoli hard del modello.

    Input manual_schedule puo essere:
    - Dict[task_id, List[Dict]]: e.g. {"T_001": [{"date": "2026-08-03", "techs": 2, "vans": 1}, ...]}
    - Dict["assignments", List[Dict]]: e.g. {"assignments": [{"task_id": "T_001", "date": "2026-08-03", "techs": 2, "vans": 1}, ...]}

    Output:
    - {"status": "PASS", "message": "..."}
    - {"status": "FAIL", "violations": [{"task_id": ..., "date": ..., "constraint": ..., "requested": ..., "available": ..., "message": ...}]}
    """
    violations = []

    # 1. Normalizzazione assignments
    assignments = []
    if isinstance(manual_schedule, dict) and "assignments" in manual_schedule:
        assignments = manual_schedule["assignments"]
    elif isinstance(manual_schedule, dict):
        for tid, days in manual_schedule.items():
            if isinstance(days, list):
                for ditem in days:
                    assignments.append({
                        "task_id": tid,
                        "date": ditem.get("date"),
                        "techs": ditem.get("techs", 1),
                        "vans": ditem.get("vans", 1),
                        "hours": ditem.get("hours", request.settings.H_max)
                    })

    tasks_map = {t.ID_Task: t for t in request.tasks}
    h_max = request.settings.H_max
    n_max = request.settings.N_max
    n_vans = request.settings.N_vans
    fleet_ratio = SolverConstantsRegistry.CONST_FLEET_RATIO_DEFAULT
    mods_map = {m.date: m for m in getattr(request, 'capacity_modifiers', [])}

    # Tracciamento uso giornaliero
    date_usage = {}
    task_hours_assigned = {}
    task_start_dates = {}

    for item in assignments:
        tid = item.get("task_id")
        dt_str = item.get("date")
        techs = item.get("techs", 1)
        vans = item.get("vans", (techs + fleet_ratio - 1) // fleet_ratio)
        hours = item.get("hours", h_max)

        if dt_str not in date_usage:
            date_usage[dt_str] = {"techs": 0, "vans": 0, "tasks": []}
        date_usage[dt_str]["techs"] += techs
        date_usage[dt_str]["vans"] += vans
        date_usage[dt_str]["tasks"].append(tid)

        task_hours_assigned[tid] = task_hours_assigned.get(tid, 0.0) + hours * techs
        if tid not in task_start_dates or dt_str < task_start_dates[tid]:
            task_start_dates[tid] = dt_str

    # CONTROLLO 1: Capacita tecnici e furgoni giornaliera
    for dt_str, usage in sorted(date_usage.items()):
        mod = mods_map.get(dt_str)
        is_closed = mod.chiusura_aziendale if mod else False
        is_weekend = False
        try:
            d_obj = datetime.datetime.strptime(dt_str, "%Y-%m-%d")
            is_weekend = d_obj.weekday() >= 5
        except (ValueError, TypeError) as exc:
            logger.warning(
                f"[MANUAL-VALIDATOR] data non interpretabile task={', '.join(usage['tasks'])} "
                f"valore={dt_str!r} ({exc}): vincolo non verificato"
            )

        if is_closed:
            violations.append({
                "task_id": ", ".join(usage["tasks"]),
                "date": dt_str,
                "constraint": "calendar_and_capacity",
                "requested": usage["techs"],
                "available": 0,
                "message": f"Attivita pianificata il {dt_str} in giorno di chiusura aziendale."
            })
            continue

        if is_weekend and not (mod and mod.straordinario):
            violations.append({
                "task_id": ", ".join(usage["tasks"]),
                "date": dt_str,
                "constraint": "calendar_and_capacity",
                "requested": usage["techs"],
                "available": 0,
                "message": f"Attivita pianificata il {dt_str} nel weekend senza straordinario autorizzato."
            })
            continue

        assenti = (mod.tecnico_indisponibile if mod else 0)
        in_demo = (mod.demo if mod else 0)
        meccanico = (mod.meccanico if mod else 0)

        avail_techs = max(0, n_max - assenti - in_demo)
        avail_vans = max(0, n_vans - in_demo - meccanico)

        if mod and mod.straordinario:
            avail_techs = mod.straordinario.num_tecnici

        if usage["techs"] > avail_techs:
            violations.append({
                "task_id": ", ".join(usage["tasks"]),
                "date": dt_str,
                "constraint": "calendar_and_capacity",
                "requested": usage["techs"],
                "available": avail_techs,
                "message": f"Superata capacita tecnici il {dt_str}: richiesti {usage['techs']}, disponibili {avail_techs}."
            })

        if usage["vans"] > avail_vans:
            violations.append({
                "task_id": ", ".join(usage["tasks"]),
                "date": dt_str,
                "constraint": "workforce_and_vans",
                "requested": usage["vans"],
                "available": avail_vans,
                "message": f"Superata capacita furgoni il {dt_str}: richiesti {usage['vans']}, disponibili {avail_vans}."
            })

    # CONTROLLO 2: Date fisse e Scadenze
    for tid, task in tasks_map.items():
        if task.IsFixed and task.StartDate_User_j:
            fixed_date_str = task.StartDate_User_j.split('T')[0]
            start_assigned = task_start_dates.get(tid)
            if start_assigned:
                max_dev = task.Max_Deviation_j or 0
                try:
                    dt_fixed = datetime.datetime.strptime(fixed_date_str, "%Y-%m-%d")
                    dt_assigned = datetime.datetime.strptime(start_assigned, "%Y-%m-%d")
                    dev = abs((dt_assigned - dt_fixed).days)
                    if dev > max_dev:
                        violations.append({
                            "task_id": tid,
                            "date": start_assigned,
                            "constraint": "fixed_date",
                            "requested": start_assigned,
                            "available": f"{fixed_date_str} (dev max {max_dev})",
                            "message": f"Task {tid} avviato il {start_assigned}, violando la data fissa {fixed_date_str} (dev max {max_dev})."
                        })
                except (ValueError, TypeError) as exc:
                    logger.warning(
                        f"[MANUAL-VALIDATOR] data non interpretabile task={tid} "
                        f"valore=fixed={fixed_date_str!r}, assigned={start_assigned!r} ({exc}): vincolo non verificato"
                    )

        if task.Due_Date:
            due_date_str = task.Due_Date.split('T')[0]
            assigned_days = [item.get("date") for item in assignments if item.get("task_id") == tid]
            if assigned_days:
                max_assigned_date = max(assigned_days)
                if max_assigned_date > due_date_str:
                    violations.append({
                        "task_id": tid,
                        "date": max_assigned_date,
                        "constraint": "deadlines",
                        "requested": max_assigned_date,
                        "available": f"Scadenza {due_date_str}",
                        "message": f"Task {tid} termina il {max_assigned_date}, oltre la scadenza fissata il {due_date_str}."
                    })

    if violations:
        return {
            "status": "FAIL",
            "message": f"Trovate {len(violations)} violazioni di vincoli hard nel piano manuale.",
            "violations": violations
        }

    return {
        "status": "PASS",
        "message": "Il piano manuale e compatibile con tutti gli hard constraint verificati."
    }
