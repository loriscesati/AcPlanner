import logging
from typing import Dict, Any

logger = logging.getLogger(__name__)

# Flag globale per abilitare/disabilitare il debug verboso
VERBOSE = True

def report_inizio_ottimizzazione(start_date_str: str, num_tasks: int, num_workable_days: int, num_capacity_modifiers: int):
    """Stampa il banner di inizio ottimizzazione in modo pulito ed elegante."""
    print("\n" + "="*60)
    print(" INIZIO OTTIMIZZAZIONE PIANIFICAZIONE (CP-SAT)")
    print("="*60)
    print(f"  - Data Inizio Scenario:    {start_date_str}")
    print(f"  - Cantieri in Input:       {num_tasks}")
    print(f"  - Giorni Workable Mese:    {num_workable_days}")
    print(f"  - Modificatori Capacità:   {num_capacity_modifiers}")
    print("="*60, flush=True)

def report_preprocess_autosplit(total_tasks_in: int, total_tasks_out: int):
    """Log diagnostico per l'autosplit disabilitato."""
    print(f"[PREPROCESS] PREPROCESSOR_AUTOSPLIT_DISABLED total_tasks_in={total_tasks_in} total_tasks_out={total_tasks_out}", flush=True)

def report_second_month_mean(num_residual: int, mean_size: float, task_ids_str: str):
    """Log per la dimensione media dei task residui del secondo mese."""
    print(f"[PREPROCESS] [SECOND-MONTH-MEAN] residualTasks={num_residual} meanSize={mean_size:.2f} taskIds=[{task_ids_str}]", flush=True)

def report_week_mean(w_idx: int, iso_year: int, iso_week: int, active_tasks_count: int, week_mean_size: float):
    """Log per il valore medio dei task attivi nella settimana."""
    print(f"[MODEL] [WEEK-MEAN] week={w_idx} isoWeek={iso_year}-W{iso_week} activeTasks={active_tasks_count} meanSize={week_mean_size:.2f}", flush=True)

def report_intermediate_solution(solutions_found: int, wall_time: float, obj_val: int, curr_comp_values: dict, kpi_parts: list, delta_parts: list):
    """Stampa i dettagli di una soluzione intermedia trovata dal solver."""
    print(f"  [Soluzione #{solutions_found:2d}] Tempo: {wall_time:5.1f}s | Score Reale: {obj_val*1000:10d} (Scaled: {obj_val:6d})")
    print(f"    - Dettagli Score: {', '.join(f'{k}: {v*1000}' for k, v in curr_comp_values.items())}")
    print(f"    - Dettagli KPIs:  {', '.join(kpi_parts)}")
    if delta_parts:
        print(f"    - Deltas (Scaled): {', '.join(delta_parts)}")
    print(flush=True)

def report_solver_summary(metrics: Dict[str, Any], obj_real_str: str, bound_real_str: str, wall_time: float, timeout: float, branches: int, conflicts: int, det_time: float):
    """Scrive le metriche finali di sintesi del solver."""
    try:
        raw_gap_limit = metrics.get('gap_limit')
        gap_limit_val = float(raw_gap_limit) if raw_gap_limit is not None else 0.005
        quality_str = metrics.get('quality', metrics.get('status', 'N/A'))
        completed_cnt = metrics.get('tasks_completed', 0)
        total_cnt = metrics.get('tasks_total', 0)
        solutions_cnt = metrics.get('solutions_found', 0)
        perfect_fit_cnt = metrics.get('perfect_fit_count', 0)
        
        print("\n" + "="*76)
        print("=== OTTIMIZZAZIONE COMPLETATA ===")
        print(f"  Qualita:           {quality_str}")
        print(f"  Cantieri:          {completed_cnt}/{total_cnt}")
        print(f"  Obiettivo Reale:   {obj_real_str}  (Scaled: {metrics.get('objective_value')})")
        print(f"  Bound Reale:       {bound_real_str}  (Scaled: {metrics.get('best_bound')})")
        print(f"  Gap:               {metrics.get('relative_gap_pct', 0.0):.4f}%  (Soglia: {gap_limit_val * 100.0:.2f}%)")
        print(f"  Tempo:             {wall_time:.2f}s / {timeout:.0f}s")
        print(f"  Soluzioni trovate: {solutions_cnt}")
        print(f"  Branching:         {branches}")
        print(f"  Conflitti:         {conflicts}")
        print(f"  Det. Time:         {det_time:.4f} t-s")
        print(f"  Giornate idle:     {metrics.get('idle_tech_days', 0)}")
        print(f"  Task frammentati:  {metrics.get('tasks_with_multi_block', 0)}")
        print(f"  Cantieri Perfect Fit: {perfect_fit_cnt}/{total_cnt}")
        print("="*76 + "\n", flush=True)
    except Exception as e:
        print(f"\n[WARN][debug_reporter] Errore in report_solver_summary: {e}\n", flush=True)

def report_deep_solver_analysis(solver, status, ctx):
    """Genera un report di debug profondo e raffinato per l'analisi post-ottimizzazione."""
    try:
        proto = solver.ResponseProto()
        total_days = ctx.horizon_days

        # solver.Value() accetta solo variabili CP-SAT, non costanti intere.
        def safe_value(v):
            try:
                return solver.Value(v) if not isinstance(v, int) else v
            except Exception:
                return 0

        completed_tasks = sum(1 for i in range(len(ctx.request.tasks)) if safe_value(ctx.is_completed[i]))
        total_fragments = sum(safe_value(ctx.num_blocks[i]) for i in range(len(ctx.request.tasks)))

        # Calcolo dei giorni vuoti lavorabili (escludendo weekend e giorni senza capacità)
        mods_map = {m.date: m for m in getattr(ctx.request, 'capacity_modifiers', [])}
        n_max_s = getattr(ctx.request.settings, 'N_max', 10)
        
        # Troviamo l'ultimo giorno lavorativo con almeno un cantiere attivo
        last_active_day = 0
        for d in range(total_days):
            if any(safe_value(ctx.task_working_on_day.get((i, d), 0)) for i in range(len(ctx.request.tasks))):
                last_active_day = d

        workable_empty_days = 0
        workable_total_days = 0
        start_dt = ctx.start_date
        import datetime
        for d in range(last_active_day + 1):
            cur_dt = start_dt + datetime.timedelta(days=d)
            cur_dt_str = cur_dt.strftime("%Y-%m-%d")
            mod = mods_map.get(cur_dt_str)
            is_weekend = cur_dt.weekday() >= 5
            is_closed = mod.chiusura_aziendale if mod else False
            if is_closed:
                continue
            if is_weekend and not (mod and mod.straordinario):
                continue
            
            assenti = (mod.tecnico_indisponibile if mod else 0)
            in_demo = (mod.demo if mod else 0)
            day_available = max(0, n_max_s - assenti - in_demo)
            if day_available == 0:
                continue

            workable_total_days += 1
            if not any(safe_value(ctx.task_working_on_day.get((i, d), 0)) for i in range(len(ctx.request.tasks))):
                workable_empty_days += 1

        empty_days_str = f"{workable_empty_days}/{workable_total_days}"

        # Conteggio dei cantieri che hanno ricevuto il Perfect Fit Bonus (1 solo blocco senza spezzate)
        perfect_fit_vars = getattr(ctx, 'perfect_fit_vars', {})
        perfect_fit_count = sum(1 for t_idx, var in perfect_fit_vars.items() if safe_value(var) == 1)

        obj_v = proto.objective_value
        bound_v = proto.best_objective_bound
        if obj_v != 0:
            relative_gap = abs(bound_v - obj_v) / max(1, abs(obj_v))
        else:
            relative_gap = 0.0

        print("\n" + "="*50, flush=True)
        print("--- DEEP SOLVER ANALYSIS REPORT ---", flush=True)
        print(f"STATUS          : {solver.StatusName(status)}", flush=True)
        print(f"GAP_RELATIVE    : {relative_gap:.4f}", flush=True)
        print(f"OBJECTIVE_VALUE : {obj_v}", flush=True)
        print(f"WALL_TIME       : {proto.wall_time:.2f}s", flush=True)
        print(f"BRANCHES        : {proto.num_branches}", flush=True)
        print(f"CONFLICTS       : {proto.num_conflicts}", flush=True)
        print("-" * 50, flush=True)
        print(f"METRIC_COMPLETED_TASKS : {completed_tasks}/{len(ctx.request.tasks)}", flush=True)
        print(f"METRIC_TOTAL_FRAGMENTS : {total_fragments}", flush=True)
        print(f"METRIC_EMPTY_DAYS      : {empty_days_str}", flush=True)
        print(f"METRIC_PERFECT_FIT_BONUS: {perfect_fit_count}/{len(ctx.request.tasks)}", flush=True)
        print("="*50 + "\n", flush=True)
    except Exception as e:
        print(f"\n[WARN][debug_reporter] Errore non critico nel calcolo del report di analisi: {e}\n", flush=True)
        print("="*50 + "\n", flush=True)
