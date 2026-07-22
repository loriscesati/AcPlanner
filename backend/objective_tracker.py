# DISATTIVARE PER PRODUZIONE
# objective_tracker.py

import logging
from ortools.sat.python import cp_model

logger = logging.getLogger("OBJECTIVE_TRACKER")

# Flag di attivazione del log dettagliato delle componenti dell'obiettivo
LOG_OBJECTIVE_COMPONENTS = True

def log_objective_values(solver: cp_model.CpSolver, ctx) -> None:
    """
    Valuta e stampa a console il contributo specifico di ciascuna componente
    della funzione obiettivo alla fine della risoluzione del solver.
    """
    if not LOG_OBJECTIVE_COMPONENTS:
        return

    # Recuperiamo il dizionario dei termini registrati
    objective_terms = getattr(ctx, "objective_terms", None)
    if not objective_terms:
        logger.warning("[OBJECTIVE_TRACKER] Nessuna componente registrata nel contesto SolverContext.")
        return

    print("\n" + "═"*70)
    print(" 📊 DETTAGLIO VALORI COMPONENTI FUNZIONE OBIETTIVO")
    print("═"*70)
    
    total_calculated_obj = 0

    for name, terms in objective_terms.items():
        sum_val = 0
        for term in terms:
            if isinstance(term, (int, float)):
                sum_val += term
            else:
                try:
                    # Interroga il solver per valutare il valore dell'espressione lineare
                    sum_val += solver.Value(term)
                except Exception:
                    pass
        
        # Le componenti sono scalate di 1000.0 (SCALE_FACTOR) per l'ottimizzatore a coefficienti interi.
        # Ripristiniamo il valore reale (Raw) moltiplicando per 1000 per la comprensione immediata.
        raw_val = sum_val * 1000.0
        
        # Formattazione allineata
        print(f"  - {name:<25} Scaled: {sum_val:12d} | Raw (Est.): {raw_val:15.0f}")
        total_calculated_obj += sum_val

    print("─"*70)
    # Stampa di verifica con il valore totale fornito direttamente dall'ottimizzatore
    try:
        solver_objective = int(solver.ObjectiveValue())
        print(f"  * Obiettivo Totale Solver:  Scaled: {solver_objective:12d} | Raw: {solver_objective * 1000.0:15.0f}")
        print(f"  * Obiettivo Calcolato Tracker: Scaled: {total_calculated_obj:12d}")
    except Exception:
        pass
    print("═"*70 + "\n", flush=True)
