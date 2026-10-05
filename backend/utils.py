import datetime
import math
from collections import defaultdict
from time import perf_counter
from typing import List, Dict, Any, Optional, Set

from core.logger import get_logger

logger = get_logger('UTILS')

# Costanti di allineamento e tolleranza (layout_solver.py deprecato e disattivato)
COMPLETION_THRESHOLD = 0.99
HOURS_COMPLETION_TOLERANCE = 0.99
HOURS_ROUND_PRECISION = 2
PROGRESS_ROUND_PRECISION = 4
FLOAT_TOLERANCE = 1e-4
DEFAULT_SHIFT_HOURS = 6.0


def _compute_task_progress_data(
    schedule: List[Dict[str, Any]],
    completed_task_ids: List[str],
    task_map: Dict[str, Any],
    h_max: Optional[float] = None
) -> Dict[str, Any]:
    """Pre-calcola il progresso di completamento e gli indicatori reale/solver per ogni cantiere."""
    t0 = perf_counter()
    shift_hours = DEFAULT_SHIFT_HOURS
    if h_max is not None and isinstance(h_max, (int, float)) and math.isfinite(h_max) and h_max > 0:
        shift_hours = float(h_max)

    task_dates = defaultdict(set)
    task_slots = defaultdict(int)
    for e in schedule:
        tid = e['task_id']
        task_dates[tid].add(e['date'])
        task_slots[tid] += 1

    task_prog_data = {}
    for tid in task_dates:
        task = task_map.get(tid)
        target_days = 0
        if task:
            if getattr(task, 'custom_vector', None):
                target_days = len(task.custom_vector)
            else:
                cap = task.get_cap_tecnici(shift_hours)
                if cap > 0:
                    target_days = int(math.ceil(task.W_j / (cap * shift_hours)))
        if target_days <= 0:
            # task orfano o a zero ore: progresso ignoto, MAI 100%
            slots_count = task_slots[tid]
            logger.warning(
                f"[KPI] task={tid} orfano o W_j<=0 (trovati {slots_count} slot nello schedule), "
                f"progresso impostato a 0.0"
            )
            target_days = None

        if target_days is None:
            prog = 0.0
        else:
            worked_days = len(task_dates[tid])
            prog = round(worked_days / target_days, PROGRESS_ROUND_PRECISION)

        is_solver = tid in completed_task_ids
        is_real = is_solver or (prog >= COMPLETION_THRESHOLD)
        task_prog_data[tid] = (is_solver, is_real, prog)

    elapsed = perf_counter() - t0
    logger.debug(
        f"[_compute_task_progress_data] schedule_len={len(schedule)}, "
        f"unique_tasks={len(task_dates)}, elapsed={elapsed:.6f}s"
    )
    return task_prog_data


def _allocate_visual_continuity_lanes(
    entries_by_task: Dict[str, List[Dict[str, Any]]],
    task_fabbisogno: Dict[str, int],
    mappa_corsie_ieri: Dict[str, List[int]],
    slots_oggi: List[Any],
    mappa_corsie_oggi: Dict[str, List[int]],
    limit: int,
    task_prog_data: Dict[str, Any]
) -> None:
    """Fase 1: Ricolloca i task attivi nelle stesse corsie in cui si trovavano il giorno precedente per continuità visiva."""
    for tid in entries_by_task:
        if tid in mappa_corsie_ieri:
            for indice in mappa_corsie_ieri[tid]:
                if indice < limit and slots_oggi[indice] is None and task_fabbisogno[tid] > 0:
                    e = entries_by_task[tid].pop(0)
                    is_solver, is_real, prog = task_prog_data[tid]
                    slots_oggi[indice] = {
                        "task_id": tid,
                        "hours": round(e['hours'], HOURS_ROUND_PRECISION),
                        "tech": str(indice + 1),
                        "is_completed_solver": is_solver,
                        "is_completed_real": is_real,
                        "progress_real": round(prog, PROGRESS_ROUND_PRECISION)
                    }
                    mappa_corsie_oggi.setdefault(tid, []).append(indice)
                    task_fabbisogno[tid] -= 1


def _fill_remaining_available_lanes(
    entries_by_task: Dict[str, List[Dict[str, Any]]],
    task_fabbisogno: Dict[str, int],
    slots_oggi: List[Any],
    mappa_corsie_oggi: Dict[str, List[int]],
    limit: int,
    task_prog_data: Dict[str, Any]
) -> None:
    """Fase 2: Assegna le prime corsie trasversali disponibili per i fabbisogni rimanenti dei cantieri."""
    for tid, fabbisogno in list(task_fabbisogno.items()):
        while fabbisogno > 0 and len(entries_by_task[tid]) > 0:
            assigned_slot = None
            for i in range(limit):
                if slots_oggi[i] is None:
                    assigned_slot = i
                    break

            if assigned_slot is None:
                break

            e = entries_by_task[tid].pop(0)
            is_solver, is_real, prog = task_prog_data[tid]

            slots_oggi[assigned_slot] = {
                "task_id": tid,
                "hours": round(e['hours'], HOURS_ROUND_PRECISION),
                "tech": str(assigned_slot + 1),
                "is_completed_solver": is_solver,
                "is_completed_real": is_real,
                "progress_real": round(prog, PROGRESS_ROUND_PRECISION)
            }
            mappa_corsie_oggi.setdefault(tid, []).append(assigned_slot)
            fabbisogno -= 1
            task_fabbisogno[tid] = fabbisogno


def align_schedule_to_matrix(
    schedule: List[Dict[str, Any]],
    completed_task_ids: List[str],
    start_date_str: str,
    horizon_days: int,
    tasks: List[Any] = None,
    n_max: int = 10,
    techs_available: List[int] = None,
    h_max: Optional[float] = None
) -> List[Dict[str, Any]]:
    """
    Mappa i dati pianificati sull'asse Y (corsie del Gantt) garantendo
    continuità visiva e cardinalità multipla, traducendo fedelmente il modello greedy.
    """
    source = "provided" if (h_max is not None and isinstance(h_max, (int, float)) and math.isfinite(h_max) and h_max > 0) else "legacy_default"
    effective_h_max = float(h_max) if source == "provided" else DEFAULT_SHIFT_HOURS
    if h_max is not None and source == "legacy_default":
        logger.warning(f"[HMAX_PROGRESS] Valore h_max non valido ({h_max!r}), fallback a legacy_default={DEFAULT_SHIFT_HOURS}")
    logger.debug(f"[HMAX_PROGRESS] source={source} h_max={effective_h_max}")

    completed_task_ids = completed_task_ids or []
    techs_available = techs_available or [n_max] * horizon_days
    base_date = datetime.datetime(2000 + int(start_date_str[:2]), int(start_date_str[2:]), 1)

    task_map = {t.ID_Task: t for t in tasks} if tasks else {}
    task_prog_data = _compute_task_progress_data(schedule, completed_task_ids, task_map, h_max=effective_h_max)

    day_entries = defaultdict(list)
    for e in schedule:
        day_entries[e['date']].append(e)

    matrice_finale = []
    mappa_corsie_ieri = {}

    for d in range(horizon_days):
        curr_date_str = (base_date + datetime.timedelta(days=d)).strftime("%Y-%m-%d")
        entries = day_entries[curr_date_str]
        limit = n_max
        if len(entries) > n_max:
            logger.critical(f"[MATRIX-LIMIT-HARD] d={curr_date_str} len(entries)={len(entries)} > n_max={n_max}! Capping to n_max.")
            entries = entries[:n_max]

        slots_oggi = [None] * limit
        mappa_corsie_oggi = {}

        entries_by_task = defaultdict(list)
        for e in entries:
            entries_by_task[e['task_id']].append(e)

        task_fabbisogno = {tid: len(entries_by_task[tid]) for tid in entries_by_task}

        _allocate_visual_continuity_lanes(
            entries_by_task, task_fabbisogno, mappa_corsie_ieri,
            slots_oggi, mappa_corsie_oggi, limit, task_prog_data
        )

        _fill_remaining_available_lanes(
            entries_by_task, task_fabbisogno, slots_oggi,
            mappa_corsie_oggi, limit, task_prog_data
        )

        matrice_finale.append({"date": curr_date_str, "slots": slots_oggi})
        mappa_corsie_ieri = mappa_corsie_oggi

    # Validazione di sicurezza post-processing (Sanity Check)
    if not validate_post_processing(schedule, matrice_finale, n_max, techs_available):
        logger.critical("POSTPROC_VALIDATE_FAIL Sanity Check FAILED. Emergency fallback to raw mapping.")
        return fallback_raw_mapping(schedule, n_max, horizon_days, base_date, completed_task_ids, task_map, techs_available, h_max=effective_h_max)

    return matrice_finale

def validate_post_processing(raw_schedule: List[Dict[str, Any]], formatted_results: List[Dict[str, Any]], n_max: int, techs_available: List[int]) -> bool:
    """Verifica l'integrità assoluta dei dati."""
    try:
        raw_hours = defaultdict(lambda: defaultdict(float))
        for e in raw_schedule: raw_hours[e['date']][e['task_id']] += e['hours']
        
        for idx, day in enumerate(formatted_results):
            d_str, slots = day['date'], day['slots']
            if len(slots) < n_max: return False
            
            fmt_hours = defaultdict(float)
            for slot in filter(None, slots):
                fmt_hours[slot['task_id']] += slot['hours']
            
            if (set(raw_hours[d_str].keys()) != set(fmt_hours.keys()) or 
                any(abs(raw_hours[d_str][t] - fmt_hours[t]) > FLOAT_TOLERANCE for t in raw_hours[d_str])):
                logger.error(f"POSTPROC_VALIDATE_ERR_INTEGRITY Integrity check failed on {d_str}")
                return False
        return True
    except Exception as e:
        logger.error(f"POSTPROC_VALIDATE_ERR_EXCEPTION Validation Exception: {e}")
        return False

def fallback_raw_mapping(schedule, n_max, horizon_days, base_date, completed_ids, task_map, techs_available, h_max: Optional[float] = None):
    """Mappatura di tempo reale 1:1 flattata."""
    t0 = perf_counter()
    shift_hours = DEFAULT_SHIFT_HOURS
    if h_max is not None and isinstance(h_max, (int, float)) and math.isfinite(h_max) and h_max > 0:
        shift_hours = float(h_max)

    task_dates = defaultdict(set)
    task_slots = defaultdict(int)
    day_map = defaultdict(list)
    ore_fatte_per_task_tot = defaultdict(float)

    for e in schedule:
        tid = e['task_id']
        task_dates[tid].add(e['date'])
        task_slots[tid] += 1
        day_map[e['date']].append(e)
        ore_fatte_per_task_tot[tid] += e['hours']

    results = []
    for d in range(horizon_days):
        d_str = (base_date + datetime.timedelta(days=d)).strftime("%Y-%m-%d")
        entries = day_map[d_str]
        row_size = max(n_max, len(entries))
        slots = [None] * row_size
        used_indices = set()

        for e in entries:
            try:
                t_idx = int(str(e['technician_id']).replace("T", "")) - 1
            except (ValueError, TypeError, KeyError) as exc:
                logger.warning(
                    f"[ALIGN] task={e.get('task_id')} technician_id anomalo={e.get('technician_id')!r} "
                    f"({exc}): slot assegnato alla corsia 1"
                )
                t_idx = 0

            if t_idx < 0 or t_idx >= row_size or t_idx in used_indices:
                t_idx = next((i for i in range(row_size) if i not in used_indices), None)
                if t_idx is None:
                    logger.warning(
                        f"[FALLBACK-OVERFLOW] Riga satura: task={e['task_id']}, giorno={d_str}, "
                        f"row_size={row_size}, len(used_indices)={len(used_indices)}. Aggiunta nuovo slot in fondo alla riga."
                    )
                    t_idx = row_size
                    slots.append(None)
                    row_size = len(slots)

            used_indices.add(t_idx)
            tid = e['task_id']
            
            # Calcolo progresso vettoriale
            task = task_map.get(tid) if task_map else None
            target_days = 0
            if task:
                if getattr(task, 'custom_vector', None):
                    target_days = len(task.custom_vector)
                else:
                    cap = task.get_cap_tecnici(shift_hours)
                    if cap > 0:
                        target_days = int(math.ceil(task.W_j / (cap * shift_hours)))
            if target_days <= 0:
                target_days = len(task_dates[tid]) or 1
                
            worked_days = len(task_dates[tid])
            prog = round(worked_days / target_days, 4)
            
            is_completed_solver = tid in completed_ids
            is_completed_real = prog >= 0.99
            slots[t_idx] = {
                "task_id": tid,
                "hours": round(e['hours'], 2),
                "tech": str(t_idx + 1),
                "is_completed_solver": is_completed_solver,
                "is_completed_real": is_completed_real,
                "progress_real": round(prog, 4)
            }
        results.append({"date": d_str, "slots": slots})

    elapsed = perf_counter() - t0
    logger.debug(
        f"[fallback_raw_mapping] schedule_len={len(schedule)}, "
        f"unique_tasks={len(task_dates)}, elapsed={elapsed:.6f}s"
    )
    return results

def calculate_kpis_python(
    tasks,
    schedule: List[Dict[str, Any]],
    n_max: int,
    n_vans: int,
    h_max: float,
    capacity_modifiers: List[Any],
    start_date_str: str,
    horizon_days: int
) -> Dict[str, Any]:
    if not schedule or not tasks:
        return {
            "plannedHours": 0.0,
            "theoreticalCapacity": 0.0,
            "saturationIndex": 0.0,
            "completionRate": 0.0,
            "completedTasks": 0,
            "totalProjects": len(tasks),
            "vansAvailable": float(n_vans),
            "vansTotal": n_vans,
            "vansUtilization": 0.0,
            "warningMezzi": n_max > (n_vans * 2.0),
            "isCapacityZero": True,
            "isTaskTotalZero": len(tasks) == 0,
            "totalNeededDays": 0,
            "totalPlannedDays": 0,
            "overbooked_days": 0,
        }

    # Deduzione dinamica mese primario con parsing singolo della data
    t0_date_parse = perf_counter()
    parsed = []
    for e in schedule:
        dt = datetime.datetime.strptime(e['date'], "%Y-%m-%d")
        parsed.append((e, dt))
    dates = [dt for _, dt in parsed]
    oldest = min(dates)
    primary_month = oldest.month
    primary_year = oldest.year

    # Filtro schedule mese primario
    primary_schedule = [
        e for e, dt in parsed
        if dt.month == primary_month and dt.year == primary_year
    ]
    elapsed_date_parse = perf_counter() - t0_date_parse
    logger.debug(
        f"[calculate_kpis_python:date_parse] schedule_len={len(schedule)}, "
        f"elapsed={elapsed_date_parse:.6f}s"
    )

    # Conteggio workedDays, planned slots e planned hours per task
    worked_days = 0
    special_states = {'assente', 'ferie', 'meccanico', 'demo', '__idle__', ''}
    primary_task_planned_slots = {}
    primary_task_planned_hours = {}
    for e in primary_schedule:
        tid = e['task_id']
        if tid.lower() not in special_states:
            worked_days += 1
            primary_task_planned_slots[tid] = primary_task_planned_slots.get(tid, 0) + 1
            primary_task_planned_hours[tid] = primary_task_planned_hours.get(tid, 0.0) + float(e.get('hours', 0.0))

    # Ultimo giorno del mese primario (gestisce correttamente dicembre)
    next_month = primary_month % 12 + 1
    next_year = primary_year + 1 if primary_month == 12 else primary_year
    last_day = datetime.datetime(next_year, next_month, 1) - datetime.timedelta(days=1)
    
    # modifiers map: date_str -> CapacityModifier
    mods_map = {m.date: m for m in capacity_modifiers}

    # --- Calcolo saturazione: giornate-tecnico pianificate / giornate-tecnico disponibili ---
    # Per ogni giorno del mese primario:
    #   disponibili = n_max - tecnico_indisponibile - demo  (se giorno lavorativo o straordinario)
    #              + straordinario.num_tecnici              (se weekend/festivo con straordinario)
    #   se chiusura_aziendale → disponibili = 0
    #
    #   pianificate = numero di slot nello schedule assegnati a cantieri reali (non special)
    
    # Mappa schedule primario per data: date_str -> conteggio slot cantiere
    slots_by_day: Dict[str, int] = {}
    for e in primary_schedule:
        tid = e['task_id']
        if tid.lower() not in special_states:
            d_str = e['date']
            slots_by_day[d_str] = slots_by_day.get(d_str, 0) + 1

    planned_tech_slots = 0   # numeratore
    available_tech_slots = 0  # denominatore
    overbooked_days = 0

    for i in range(1, last_day.day + 1):
        dt = datetime.datetime(primary_year, primary_month, i)
        dt_str = dt.strftime("%Y-%m-%d")
        mod = mods_map.get(dt_str)
        is_weekend = dt.weekday() >= 5
        is_closed = mod.chiusura_aziendale if mod else False
        planned_day = slots_by_day.get(dt_str, 0)

        if is_closed:
            if mod and mod.straordinario:
                day_available = mod.straordinario.num_tecnici
                logger.debug(
                    f"[KPI_CAPACITY] mode=closed_overtime techs={day_available} month_scope=M1"
                )
                available_tech_slots += day_available
                planned_tech_slots += planned_day
                if planned_day > day_available:
                    overbooked_days += 1
                    logger.warning(
                        f"[KPI] overbooking giorno={dt_str}: pianificati={planned_day} disponibili={day_available}"
                    )
            continue

        if is_weekend:
            # Weekend: disponibili solo se c'è straordinario
            if mod and mod.straordinario:
                day_available = mod.straordinario.num_tecnici
                available_tech_slots += day_available
                planned_tech_slots += planned_day
                if planned_day > day_available:
                    overbooked_days += 1
                    logger.warning(
                        f"[KPI] overbooking giorno={dt_str}: pianificati={planned_day} disponibili={day_available}"
                    )
        else:
            # Giorno lavorativo ordinario
            assenti = (mod.tecnico_indisponibile if mod else 0)
            in_demo = (mod.demo if mod else 0)
            day_available = max(0, n_max - assenti - in_demo)
            available_tech_slots += day_available
            planned_tech_slots += planned_day
            if planned_day > day_available:
                overbooked_days += 1
                logger.warning(
                    f"[KPI] overbooking giorno={dt_str}: pianificati={planned_day} disponibili={day_available}"
                )

    # Saturazione = pianificate / disponibili (%)
    saturation_index = (planned_tech_slots / available_tech_slots * 100.0) if available_tech_slots > 0 else 0.0
    saturation_index = max(0.0, saturation_index)

    possible_work_days = available_tech_slots  # retrocompatibilità per theoreticalCapacity
    is_capacity_zero = available_tech_slots <= 0

    # Completamento famiglie / progetti
    def get_base_id(tid: str, all_task_ids: Optional[Set[str]] = None) -> str:
        if tid.endswith('_A') or tid.endswith('_B'):
            base = tid[:-2]
            if all_task_ids is not None:
                sibling = base + ('_B' if tid.endswith('_A') else '_A')
                if sibling in all_task_ids:
                    return base
                # nessun sibling reale: il suffisso è parte del codice cantiere
                logger.info(
                    f"[KPI-BASE-ID] Suffisso _A/_B ignorato per assenza di sibling: "
                    f"tid={tid}, base_candidata={base}"
                )
                return tid
            return base   # comportamento legacy se il set non è passato
        if tid.endswith('_C'):
            logger.warning(
                f"[KPI-BASE-ID] Task con suffisso non canonico _C: tid={tid}. "
                f"Trattato come famiglia separata."
            )
        return tid

    all_tids = set(t.ID_Task for t in tasks)
    families = {}
    for t in tasks:
        base_id = get_base_id(t.ID_Task, all_tids)
        families.setdefault(base_id, []).append(t)

    completed_count = 0
    total_needed = 0
    total_planned = 0

    for base_id, family in families.items():
        family_completed = True
        incomplete_details = []
        for task in family:
            wj = task.W_j
            needed = int(math.ceil(wj / h_max))
            planned = primary_task_planned_slots.get(task.ID_Task, 0)
            ore_pianificate = primary_task_planned_hours.get(task.ID_Task, 0.0)

            total_needed += needed
            total_planned += min(planned, needed)

            if wj > 0 and ore_pianificate < (HOURS_COMPLETION_TOLERANCE * wj):
                family_completed = False
                incomplete_details.append({
                    "task": task.ID_Task,
                    "wj": wj,
                    "ore_pianificate": ore_pianificate,
                    "ratio_ore": round(ore_pianificate / wj, 4),
                    "slots_planned": planned,
                    "slots_needed": needed,
                    "ratio_giorni": round(planned / needed, 4) if needed > 0 else 0.0
                })

        if family_completed and family:
            completed_count += 1
        elif family and incomplete_details:
            logger.debug(
                f"[KPI-FAMILY-INCOMPLETE] famiglia={base_id} dettagli={incomplete_details}"
            )

    completion_rate = (total_planned / total_needed) if total_needed > 0 else 0.0
    completion_rate = min(1.0, max(0.0, completion_rate))

    # Furgoni
    total_vans_used = 0
    working_days_count_for_vans = 0
    if primary_schedule:
        tasks_by_day = {}
        for e in primary_schedule:
            if e['task_id'].lower() not in special_states:
                dt_str = e['date']
                tasks_by_day.setdefault(dt_str, set()).add(e['task_id'])

        for i in range(1, last_day.day + 1):
            dt = datetime.datetime(primary_year, primary_month, i)
            dt_str = dt.strftime("%Y-%m-%d")
            tasks_on_day = tasks_by_day.get(dt_str, set())
            mod = mods_map.get(dt_str)
            is_weekend = dt.weekday() >= 5
            is_closed = mod.chiusura_aziendale if mod else False
            has_overtime = (mod.straordinario is not None) if mod else False

            if tasks_on_day or (not is_weekend and not is_closed) or has_overtime:
                total_vans_used += len(tasks_on_day)
                working_days_count_for_vans += 1

    # Calcolo dei task multi-blocco con parsing data robusto (SSOT)
    if isinstance(start_date_str, (datetime.date, datetime.datetime)):
        base_date = datetime.datetime(start_date_str.year, start_date_str.month, 1)
    elif "-" in str(start_date_str):
        parts = str(start_date_str).split("T")[0].split("-")
        base_date = datetime.datetime(int(parts[0]), int(parts[1]), 1)
    else:
        s_str = str(start_date_str)
        yy = int(s_str[:2])
        mm = int(s_str[2:])
        base_date = datetime.datetime(2000 + yy, mm, 1)

    workable_dates = []
    for d in range(horizon_days):
        dt = base_date + datetime.timedelta(days=d)
        dt_str = dt.strftime("%Y-%m-%d")
        mod = mods_map.get(dt_str)
        is_weekend = dt.weekday() >= 5
        is_closed = mod.chiusura_aziendale if mod else False
        has_overtime = (mod.straordinario is not None) if mod else False
        if (not is_weekend and not is_closed) or has_overtime:
            workable_dates.append(dt_str)

    workable_index_map = {date: idx for idx, date in enumerate(workable_dates)}

    task_dates = {}
    for e in schedule:
        tid = e['task_id']
        if tid.lower() not in special_states:
            task_dates.setdefault(tid, set()).add(e['date'])

    tasks_with_multi_block = 0
    for tid, dates_set in task_dates.items():
        indices = sorted([workable_index_map[d] for d in dates_set if d in workable_index_map])
        blocks_count = 0
        if indices:
            blocks_count = 1
            for idx in range(1, len(indices)):
                if indices[idx] - indices[idx-1] > 1:
                    blocks_count += 1
        if blocks_count > 1:
            tasks_with_multi_block += 1

    avg_vans_used = (total_vans_used / working_days_count_for_vans) if working_days_count_for_vans > 0 else 0.0
    avg_free_vans = min(float(n_vans), max(0.0, n_vans - avg_vans_used))
    vans_utilization = (avg_vans_used / n_vans) if n_vans > 0 else 0.0
    vans_utilization = min(1.0, max(0.0, vans_utilization))

    return {
        "plannedHours": sum(e['hours'] for e in primary_schedule if e['task_id'].lower() not in special_states),
        "theoreticalCapacity": float(possible_work_days),
        "saturationIndex": round(saturation_index, 2),
        "completionRate": round(completion_rate, 4),
        "completedTasks": completed_count,
        "totalProjects": len(families),
        "vansAvailable": round(avg_free_vans, 2),
        "vansTotal": n_vans,
        "vansUtilization": round(vans_utilization, 4),
        "warningMezzi": n_max > (n_vans * 2),
        "isCapacityZero": is_capacity_zero,
        "isTaskTotalZero": len(tasks) == 0,
        "totalNeededDays": total_needed,
        "totalPlannedDays": total_planned,
        "tasksWithMultiBlock": tasks_with_multi_block,
        "overbooked_days": overbooked_days,
    }

def calculate_gantt_grid_python(
    formatted_results: List[Dict[str, Any]],
    n_max: int,
    capacity_modifiers: List[Any],
    start_date_str: str,
    horizon_days: int
) -> List[Dict[str, Any]]:
    # 1. Calcola max_cols
    max_cols = n_max
    for day_data in formatted_results:
        slots = day_data.get('slots', [])
        if slots and len(slots) > max_cols:
            max_cols = len(slots)

    # 2. Crea la mappa delle assenze per giorno
    absences_by_day = {}
    mods_map = {m.date: m for m in capacity_modifiers}
    
    if isinstance(start_date_str, (datetime.date, datetime.datetime)):
        base_date = datetime.datetime(start_date_str.year, start_date_str.month, 1)
    elif "-" in str(start_date_str):
        parts = str(start_date_str).split("T")[0].split("-")
        base_date = datetime.datetime(int(parts[0]), int(parts[1]), 1)
    else:
        s_str = str(start_date_str)
        yy = int(s_str[:2])
        mm = int(s_str[2:])
        base_date = datetime.datetime(2000 + yy, mm, 1)

    for d in range(horizon_days):
        dt_str = (base_date + datetime.timedelta(days=d)).strftime("%Y-%m-%d")
        mod = mods_map.get(dt_str)
        day_absences = []
        if mod:
            if mod.chiusura_aziendale:
                for i in range(max_cols):
                    day_absences.append({
                        "techId": "All",
                        "type": "companyClose",
                        "label": "Chiusura"
                    })
            else:
                for i in range(mod.tecnico_indisponibile):
                    day_absences.append({"techId": "All", "type": "absence", "label": "Assente"})
                for i in range(mod.demo):
                    day_absences.append({"techId": "All", "type": "demo", "label": "Demo"})
        if day_absences:
            absences_by_day[dt_str] = day_absences

    # 3. Generazione giorni e celle
    completed_task_ids = set()
    days = []

    for day_data in formatted_results:
        dt_str = day_data['date']
        slots = day_data.get('slots', []) or []
        
        cells = []
        day_abs = absences_by_day.get(dt_str, [])
        absence_idx = 0
        
        for i in range(max_cols):
            slot_data = slots[i] if i < len(slots) else None
            
            if slot_data is not None and isinstance(slot_data, dict):
                tid = slot_data.get('task_id')
                hours = float(slot_data.get('hours') or 0.0)
                tech_id = slot_data.get('tech')
                prog = float(slot_data.get('progress_real') or 0.0)
                is_completed_real = bool(slot_data.get('is_completed_real') or False)
                
                if tid and prog >= 0.99:
                    base_id = tid[:-2] if (tid.endswith('_A') or tid.endswith('_B')) else tid
                    completed_task_ids.add(base_id)
                
                if tid is None and hours > 0:
                    cells.append({
                        "colIndex": i,
                        "type": "error",
                        "errorMsg": "ID Task mancante",
                        "hours": hours
                    })
                else:
                    cells.append({
                        "colIndex": i,
                        "type": "nullSlot" if tid is None else "task",
                        "taskId": tid,
                        "hours": hours,
                        "techId": tech_id,
                        "showCompletionBorder": False,
                        "isCompletedReal": is_completed_real,
                        "progress": prog
                    })
            else:
                if absence_idx < len(day_abs):
                    abs_cell = day_abs[absence_idx]
                    absence_idx += 1
                    cells.append({
                        "colIndex": i,
                        "type": abs_cell['type'],
                        "techId": abs_cell['techId'],
                        "absenceLabel": abs_cell['label']
                    })
                else:
                    cells.append({
                        "colIndex": i,
                        "type": "nullSlot"
                    })
        
        cells.sort(key=lambda c: c['colIndex'])
        days.append({"date": dt_str, "cells": cells})

    # 4. showCompletionBorder (Backward Pass)
    marked_base_ids = set()
    for r in range(len(days) - 1, -1, -1):
        for c in range(len(days[r]['cells'])):
            cell = days[r]['cells'][c]
            tid = cell.get('taskId')
            if tid:
                base_id = tid[:-2] if (tid.endswith('_A') or tid.endswith('_B')) else tid
                if base_id in completed_task_ids and base_id not in marked_base_ids:
                    cell['showCompletionBorder'] = True
                    marked_base_ids.add(base_id)

    def get_cell_at_row_col(days_list, row_idx, col_idx):
        if row_idx < 0 or row_idx >= len(days_list):
            return None
        for cell in days_list[row_idx]['cells']:
            if cell['colIndex'] == col_idx:
                return cell
        return None

    def is_workable_day(day):
        return not all(c['type'] in ('companyClose', 'holiday') for c in day['cells'])

    # 5. Calcolo adiacenze e pause/riprese
    for r in range(len(days)):
        for c in range(len(days[r]['cells'])):
            cell = days[r]['cells'][c]
            tid = cell.get('taskId')
            if not tid or cell['type'] != 'task':
                continue
            
            has_top = False
            if r > 0:
                top_cell = get_cell_at_row_col(days, r - 1, cell['colIndex'])
                if top_cell and top_cell.get('taskId') == tid and top_cell['type'] == 'task':
                    has_top = True
            
            has_bottom = False
            if r < len(days) - 1:
                bottom_cell = get_cell_at_row_col(days, r + 1, cell['colIndex'])
                if bottom_cell and bottom_cell.get('taskId') == tid and bottom_cell['type'] == 'task':
                    has_bottom = True
            
            has_left = False
            if c > 0:
                left_cell = days[r]['cells'][c - 1]
                if left_cell.get('taskId') == tid and left_cell['type'] == 'task':
                    has_left = True
            
            has_right = False
            if c < len(days[r]['cells']) - 1:
                right_cell = days[r]['cells'][c + 1]
                if right_cell.get('taskId') == tid and right_cell['type'] == 'task':
                    has_right = True

            pause_after = False
            if not has_bottom:
                nr = r + 1
                while nr < len(days) and not is_workable_day(days[nr]):
                    nr += 1
                if nr < len(days):
                    has_task_on_next = any(x.get('taskId') == tid and x['type'] == 'task' for x in days[nr]['cells'])
                    if not has_task_on_next:
                        appears_later = False
                        for fr in range(nr + 1, len(days)):
                            if any(x.get('taskId') == tid and x['type'] == 'task' for x in days[fr]['cells']):
                                appears_later = True
                                break
                        if appears_later:
                            pause_after = True

            resume_before = False
            if not has_top:
                pr = r - 1
                while pr >= 0 and not is_workable_day(days[pr]):
                    pr -= 1
                if pr >= 0:
                    has_task_on_prev = any(x.get('taskId') == tid and x['type'] == 'task' for x in days[pr]['cells'])
                    if not has_task_on_prev:
                        appears_before = False
                        for fr in range(pr - 1, -1, -1):
                            if any(x.get('taskId') == tid and x['type'] == 'task' for x in days[fr]['cells']):
                                appears_before = True
                                break
                        if appears_before:
                            resume_before = True

            cell['hasTop'] = has_top
            cell['hasBottom'] = has_bottom
            cell['hasLeft'] = has_left
            cell['hasRight'] = has_right
            cell['pauseAfter'] = pause_after
            cell['resumeBefore'] = resume_before

    return days

class BackendConsistencyError(Exception):
    def __init__(self, message: str):
        super().__init__(message)
        self.message = message

def perform_sanity_check(gantt_grid: List[Dict[str, Any]], kpis: Dict[str, Any]) -> None:
    # Deduzione dinamica del mese primario dal gantt_grid
    all_dates = [datetime.datetime.strptime(day['date'], "%Y-%m-%d") for day in gantt_grid]
    if not all_dates:
        return
    oldest = min(all_dates)
    primary_month = oldest.month
    primary_year = oldest.year

    # 1. Somma delle ore nei task coerente con plannedHours nei KPIs (solo per il mese primario)
    total_gantt_hours = 0.0
    for day in gantt_grid:
        dt = datetime.datetime.strptime(day['date'], "%Y-%m-%d")
        if dt.month == primary_month and dt.year == primary_year:
            for cell in day.get('cells', []):
                if cell.get('type') == 'task' and cell.get('hours') is not None:
                    total_gantt_hours += float(cell['hours'])

    planned_hours_kpi = float(kpis.get('plannedHours', 0.0))
    if abs(total_gantt_hours - planned_hours_kpi) > 1e-2:
        raise BackendConsistencyError(
            f"Inconsistenza ore pianificate: Totale ore nel Gantt ({total_gantt_hours:.2f}h) "
            f"non corrisponde al valore calcolato nei KPI ({planned_hours_kpi:.2f}h)."
        )

    # 2. Controllo coerenza blocchi
    # Un blocco è una sequenza contigua di giorni workable in cui il task è presente.
    # Calcoliamo i blocchi basandoci sulle date in cui il task compare nel Gantt.
    task_dates_gantt = {}
    for day in gantt_grid:
        d_str = day['date']
        for cell in day.get('cells', []):
            if cell.get('type') == 'task':
                tid = cell.get('taskId')
                if tid:
                    task_dates_gantt.setdefault(tid, set()).add(d_str)

    # Costruisci l'asse dei giorni workable ordinati per verificare la contiguità temporale
    all_dates_sorted = sorted(day['date'] for day in gantt_grid)
    workable_dates_sorted = []
    for d_str in all_dates_sorted:
        dt = datetime.datetime.strptime(d_str, "%Y-%m-%d")
        if dt.weekday() < 5:  # Escludi weekend
            # Trova se il giorno era una chiusura aziendale
            day_data = next(day for day in gantt_grid if day['date'] == d_str)
            is_closed = any(c.get('type') == 'companyClose' for c in day_data.get('cells', []))
            if not is_closed:
                workable_dates_sorted.append(d_str)

    workable_idx_map = {date: idx for idx, date in enumerate(workable_dates_sorted)}

    for tid, dates_set in task_dates_gantt.items():
        indices = sorted([workable_idx_map[d] for d in dates_set if d in workable_idx_map])
        blocks = 0
        if indices:
            blocks = 1
            for idx in range(1, len(indices)):
                if indices[idx] - indices[idx-1] > 1:
                    blocks += 1

        days_present = len(dates_set)
        if blocks > days_present:
            raise BackendConsistencyError(
                f"Inconsistenza blocchi per task '{tid}': Numero di blocchi ({blocks}) "
                f"superiore ai giorni pianificati ({days_present})."
            )