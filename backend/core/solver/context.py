import datetime
from typing import Dict, List, Any, Tuple, Optional
from ortools.sat.python import cp_model
from models import OptimizationRequest, TaskInput, CapacityModifier

class SolverContext:
    """
    Contenitore centralizzato per lo stato del modello CP-SAT.
    Evita il passaggio di numerosi argomenti tra i componenti del solver.
    """
    def __init__(self, request: OptimizationRequest, model: cp_model.CpModel, scale: int):
        self.request = request
        self.model = model
        self.scale = scale
        
        # Orizzonte temporale
        self.start_date: Optional[datetime.datetime] = None
        self.horizon_days: int = 0
        self.workable_days: List[int] = []
        self.business_days: List[int] = []
        
        # Variabili del Modello (Mappature)
        self.tech_task_assigned: Dict[Tuple[int, int, int], cp_model.BoolVar] = {} 
        self.tech_task_hours: Dict[Tuple[int, int, int], cp_model.IntVar] = {}    
        self.is_completed: Dict[int, cp_model.BoolVar] = {}
        self.task_working_on_day: Dict[Tuple[int, int], cp_model.BoolVar] = {}
        self.task_daily_bools: Dict[int, List[cp_model.BoolVar]] = {}
        self.task_is_started: Dict[int, cp_model.BoolVar] = {}
        self.stuck_penalties: Dict[Any, cp_model.BoolVar] = {}
        
        # Variabili Underfill
        self.underfill_vars: Dict[Tuple[int, int], cp_model.IntVar] = {}
        self.has_terminal_task_vars: Dict[Tuple[int, int], cp_model.BoolVar] = {}
        self.terminal_underfill_vars: Dict[Tuple[int, int], cp_model.IntVar] = {}
        self.nonterminal_underfill_vars: Dict[Tuple[int, int], cp_model.IntVar] = {}
        self.is_terminal_day: Dict[Tuple[int, int], cp_model.BoolVar] = {}
        
        # Altri componenti e KPI
        self.obj_components: Dict[str, List[Tuple[Any, int]]] = {
            "comp": [], "stuck": [], "snf": [], "early": [], 
            "delay": [], "cont": [], "stab": [], "span": [], 
            "conc": [], "travel": [], "parallel": [], "base": [],
            "frag": [], "under": [], "pin": [], "under_term": [], "under_nonterm": []
        }
        self.business_kpis: Dict[str, List[Any]] = {
            "n_comp": [], "n_stuck": [], "n_snf": [], "h_delay": [],
            "n_frag": [], "n_under": []
        }
        
        # Time Fence e Pre-processing
        self.fence_day_index = 0
        self.pre_fence_schedule = []
        self.split_count = 0
        
        # Capacità e limiti
        self.capacity_modifiers = {m.date: m for m in request.capacity_modifiers}

    def get_daily_limits(self, date: datetime.datetime, h_max_scaled: int, n_max: int) -> Tuple[int, int]:
        """Spostato qui per coerenza, gestisce i limiti di capacità giornalieri."""
        date_str = date.strftime("%Y-%m-%d")
        mod = self.capacity_modifiers.get(date_str)
        
        # 1. Straordinario (Override totale)
        if mod and mod.straordinario:
            day_n_max = mod.straordinario.num_tecnici
            day_h_max_scaled = h_max_scaled
            if mod.straordinario.mezza_giornata:
                day_h_max_scaled //= 2
            return day_n_max, day_h_max_scaled

        # 2. Weekend (Chiuso di base)
        if date.weekday() >= 5: # Sabato o Domenica
            return 0, 0
            
        # 3. Chiusura Aziendale
        if mod and mod.chiusura_aziendale:
            return 0, 0
            
        # 4. Giorno standard
        techs_unavailable = (mod.tecnico_indisponibile if mod else 0) + (mod.demo if mod else 0)
        return max(0, n_max - techs_unavailable), h_max_scaled

    def get_modifier(self, date_obj: datetime.datetime) -> Optional[CapacityModifier]:
        date_str = date_obj.strftime("%Y-%m-%d")
        return self.capacity_modifiers.get(date_str)
