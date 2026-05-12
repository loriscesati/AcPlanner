import datetime
import logging
from collections import defaultdict
from typing import List, Dict, Any

from core.logger import get_logger

logger = get_logger('UTILS')

def _compute_overlap_score(candidate: List[int], anchor_cols: List[int], n_max: int) -> float:
    """Calcola lo score di posizionamento basato su overlap e distanza dal centro/anchor."""
    width = len(candidate)
    overlap = len(set(candidate).intersection(set(anchor_cols)))
    centroid = candidate[0] + (width - 1) / 2.0
    if not anchor_cols:
        distance = abs(centroid - n_max / 2.0)
    else:
        anchor_centroid = sum(anchor_cols) / len(anchor_cols)
        distance = abs(centroid - anchor_centroid)
    return overlap * 1000 - distance * 10

def _assign_column_positions(blocks, anchors_overlap, n_max, limit, curr_date_str):
    """Fase 2 e 3: Assegna i blocchi di task alle colonne libere del giorno."""
    free_slots = list(range(limit))
    current_day_layout = {i: None for i in range(n_max)}
    assignment = {}
    overlaps_debug = {}
    frags_debug = 0
    
    for tid, entries in blocks:
        width = len(entries)
        anchor_cols = anchors_overlap[tid]
        
        best_interval = None
        best_score = float('-inf')
        best_dist_to_center = float('inf')
        
        for i in range(len(free_slots) - width + 1):
            candidate = free_slots[i : i + width]
            if candidate[-1] - candidate[0] + 1 == width:
                score = _compute_overlap_score(candidate, anchor_cols, n_max)
                centroid = candidate[0] + (width - 1) / 2.0
                dist_to_center = abs(centroid - n_max / 2.0)
                
                if score > best_score:
                    best_score = score
                    best_dist_to_center = dist_to_center
                    best_interval = candidate
                elif score == best_score:
                    if dist_to_center < best_dist_to_center:
                        best_score = score
                        best_dist_to_center = dist_to_center
                        best_interval = candidate
                            
        if best_interval:
            cols_to_use = best_interval
            overlaps_debug[tid] = best_score
        else:
            # Fallback
            free_set = set(free_slots)
            fallback_interval = None
            for start_col in range(limit - width + 1):
                candidate = list(range(start_col, start_col + width))
                if all(c in free_set for c in candidate):
                    fallback_interval = candidate
                    break
            
            if fallback_interval:
                cols_to_use = fallback_interval
                overlaps_debug[tid] = "FALLBACK_CONTIG"
            else:
                logger.warning(f"FORCED FRAGMENTATION day={curr_date_str} task={tid} width={width}")
                cols_to_use = free_slots[:width]
                overlaps_debug[tid] = "FRAG"
                frags_debug += 1
            
        for i, col in enumerate(cols_to_use):
            assignment[col] = entries[i]
            current_day_layout[col] = tid
            if col in free_slots:
                free_slots.remove(col)
                
    return assignment, current_day_layout, overlaps_debug, frags_debug

def align_schedule_to_matrix(schedule: List[Dict[str, Any]], completed_task_ids: List[str], start_date_str: str, horizon_days: int, tasks: List[Any] = None, buffer_time: float = 1.0, n_max: int = 10, techs_available: List[int] = None) -> List[Dict[str, Any]]:
    """
    Trasforma le assegnazioni del solver in una matrice a colonne FISSE (Nmax).
    Algoritmo 'Anchor + Compaction' per massimizzare la coesione visiva e la stabilità verticale.
    """
    # STEP 0 — Preparazione
    if completed_task_ids is None: completed_task_ids = []
    if techs_available is None: techs_available = [n_max] * horizon_days
    
    yy, mm = int(start_date_str[:2]), int(start_date_str[2:])
    base_date = datetime.datetime(2000 + yy, mm, 1)
    task_targets = {t.ID_Task: t.W_j * buffer_time for t in tasks} if tasks else {}
    
    day_entries = defaultdict(list)
    ore_fatte_per_task_tot = defaultdict(float)
    for e in schedule:
        day_entries[e['date']].append(e)
        ore_fatte_per_task_tot[e['task_id']] += e['hours']
        
    prev_layout = {i: None for i in range(n_max)}
    formatted_results = []
    task_history = defaultdict(int)
    
    for d in range(horizon_days):
        curr_date_str = (base_date + datetime.timedelta(days=d)).strftime("%Y-%m-%d")
        day_data = day_entries[curr_date_str]
        limit = techs_available[d]
        
        # STEP 1 — Raggruppa per taskid e ordina
        groups = defaultdict(list)
        for e in day_data:
            groups[e['task_id']].append(e)
            
        def sort_key(item):
            tid, entries = item
            history = task_history[tid]
            width = len(entries)
            return (-history, -width, str(tid))
            
        blocks = sorted(groups.items(), key=sort_key)
        
        # NUOVA FASE 2: ANCHOR BASATO SU OVERLAP
        anchors_overlap = {}
        for tid, _ in blocks:
            prev_cols = [col for col, v in prev_layout.items() if v == tid]
            anchors_overlap[tid] = sorted(prev_cols) if prev_cols else []
                
        # NUOVA FASE 3: POSIZIONAMENTO
        assignment, current_day_layout, overlaps_debug, frags_debug = _assign_column_positions(
            blocks, anchors_overlap, n_max, limit, curr_date_str
        )
            
        # STEP 4 — Costruisci slots
        slots = [None] * n_max
        for i in range(n_max):
            if i in assignment:
                entry = assignment[i]
                tid = entry['task_id']
                target = task_targets.get(tid, 0)
                prog = ore_fatte_per_task_tot[tid] / target if target > 0 else 0.0
                
                is_comp_solver = tid in completed_task_ids
                is_comp_real = prog >= 0.99
                
                slots[i] = [{
                    "task_id": tid,
                    "hours": round(entry['hours'], 2),
                    "tech": str(i + 1),
                    "is_completed_solver": is_comp_solver,
                    "is_completed_real": is_comp_real,
                    "progress_real": round(prog, 4)
                }]
                
                if is_comp_solver != is_comp_real:
                    logger.debug(f"[KPI_EOM_CHECK] taskId={tid} isCompletedSolver={is_comp_solver} isCompletedReal={is_comp_real} progress={round(prog, 4)} target={round(target, 2)}")
            
        formatted_results.append({"date": curr_date_str, "slots": slots})
        before_str = "[" + "|".join((str(prev_layout.get(i))[:4] if prev_layout.get(i) else ".") for i in range(n_max)) + "]"
        after_str = "[" + "|".join((str(current_day_layout.get(i))[:4] if current_day_layout.get(i) else ".") for i in range(n_max)) + "]"
        
        prev_layout = {col: tid for col, tid in current_day_layout.items() if tid is not None}
        
        for tid in groups:
            task_history[tid] += 1
        for tid in list(task_history.keys()):
            if tid not in groups:
                task_history[tid] = 0
                
        blocks_str = ", ".join(f"{tid}x{len(entries)}" for tid, entries in blocks)
        overlaps_str = ", ".join(f"{tid}:{score}" for tid, score in overlaps_debug.items())
        
        logger.debug(f"BEFORE:   {before_str}")
        logger.debug(f"AFTER:    {after_str}")
        logger.debug(f"BLOCKS:   {blocks_str}")
        logger.debug(f"OVERLAPS: {overlaps_str}")
        logger.debug(f"FRAGS:    {frags_debug}")
        logger.debug(f"HISTORY:  { {tid: days for tid, days in task_history.items() if days > 0} }")
        
    # STEP 6 — Validazione
    if not validate_post_processing(schedule, formatted_results, n_max, techs_available):
        logger.critical("Sanity Check FAILED. Emergency fallback to raw mapping.")
        return fallback_raw_mapping(schedule, n_max, horizon_days, base_date, completed_task_ids, task_targets, techs_available)
        
    return formatted_results

def validate_post_processing(raw_schedule: List[Dict[str, Any]], formatted_results: List[Dict[str, Any]], n_max: int, techs_available: List[int]) -> bool:
    """Verifica l'integrità assoluta dei dati."""
    try:
        raw_hours_per_day_task = defaultdict(lambda: defaultdict(float))
        for e in raw_schedule: raw_hours_per_day_task[e['date']][e['task_id']] += e['hours']
        
        for day in formatted_results:
            d_str = day['date']
            if len(day['slots']) != n_max: return False
            
            # Controllo ore per task nel giorno specifico (Invariante: no day change)
            fmt_hours_task = defaultdict(float)
            for slot in day['slots']:
                if slot:
                    for t in slot: fmt_hours_task[t['task_id']] += t['hours']
            
            raw_tasks = raw_hours_per_day_task[d_str]
            if set(raw_tasks.keys()) != set(fmt_hours_task.keys()):
                logger.error(f"Validation Error: Task set mismatch on {d_str}")
                return False
                
            for tid in raw_tasks:
                if abs(raw_tasks[tid] - fmt_hours_task[tid]) > 1e-4:
                    logger.error(f"Validation Error: Hours mismatch on {d_str} for task {tid}")
                    return False

            # Rispetto delle colonne non lavorabili
            limit = techs_available[formatted_results.index(day)]
            for i in range(limit, n_max):
                if day['slots'][i] is not None:
                    logger.error(f"Validation Error: Non-workable column {i} occupied on {d_str}")
                    return False
        return True
    except Exception as e:
        logger.error(f"Validation Exception: {e}")
        return False

def fallback_raw_mapping(schedule, n_max, horizon_days, base_date, completed_ids, task_targets, techs_available):
    """Mappatura di emergenza 1:1, garantendo sicurezza strutturale."""
    day_map = defaultdict(list)
    for e in schedule: day_map[e['date']].append(e)
    ore_fatte_per_task_tot = defaultdict(float)
    for e in schedule: ore_fatte_per_task_tot[e['task_id']] += e['hours']

    results = []
    for d in range(horizon_days):
        d_str = (base_date + datetime.timedelta(days=d)).strftime("%Y-%m-%d")
        slots = [None] * n_max
        for e in day_map[d_str]:
            try:
                t_idx = int(str(e['technician_id']).replace("T", "")) - 1
                if t_idx < 0 or t_idx >= n_max: t_idx = 0
            except: t_idx = 0
            if slots[t_idx] is None: slots[t_idx] = []
            tid = e['task_id']
            target = task_targets.get(tid, 0)
            prog = ore_fatte_per_task_tot[tid] / target if target > 0 else 0.0
            slots[t_idx].append({
                "task_id": tid, "hours": round(e['hours'], 2), "tech": str(t_idx + 1),
                "is_completed_solver": tid in completed_ids,
                "is_completed_real": prog >= 0.99, "progress_real": round(prog, 4)
            })
        results.append({"date": d_str, "slots": slots})
    return results
