"""Facade per compatibilità all'indietro. Tutti i moduli core sono in core.solver"""
from core.solver.solver_engine import PlanningSolver, solve_planning, SolverDebugConfig
import logging

logger = logging.getLogger(__name__)

# Alias pubblico top-level richiesto
Solver = PlanningSolver
logger.debug("SOLVER_PUBLIC_CLASS_OK name=Solver")

# Sanity assert non invasiva
assert Solver is not None and callable(Solver), "Sanity check fallito: Solver non è definito o callable"

__all__ = ['PlanningSolver', 'solve_planning', 'Solver', 'SolverDebugConfig']