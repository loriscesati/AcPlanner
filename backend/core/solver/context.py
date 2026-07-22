import datetime
from typing import Dict, List, Any, Tuple, Optional
from ortools.sat.python import cp_model
from models import OptimizationRequest, CapacityModifier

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
        self.workable_days_set = set()
        self.business_days: List[int] = []
        
        # Variabili del Modello (Mappature)
        self.assigned_techs: Dict[Tuple[int, int], cp_model.IntVar] = {}
        self.assigned_vans: Dict[Tuple[int, int], cp_model.IntVar] = {}
        self.task_daily_hours: Dict[Tuple[int, int], cp_model.IntVar] = {}
        self.is_completed: Dict[int, cp_model.BoolVar] = {}
        self.task_working_on_day: Dict[Tuple[int, int], cp_model.BoolVar] = {}
        self.task_daily_bools: Dict[int, List[cp_model.BoolVar]] = {}
        self.block_penalty_vars: Dict[int, cp_model.IntVar] = {}
        self.num_blocks: Dict[int, cp_model.IntVar] = {}
        self.split_gaps: Dict[str, cp_model.IntVar] = {}
        self.start_A_vars: Dict[int, cp_model.IntVar] = {}
        self.start_B_vars: Dict[int, cp_model.IntVar] = {}
        self.interval_A_vars: Dict[int, cp_model.IntervalVar] = {}
        self.interval_B_vars: Dict[int, cp_model.IntervalVar] = {}
        self.perfect_fit_vars: Dict[int, cp_model.BoolVar] = {}
        self.task_durations: Dict[int, int] = {}
        # Categorie obj_components: una per ciascuno dei 3 soft constraints attivi
        self.obj_components: Dict[str, List[Tuple[Any, int]]] = {
            "comp": [],         # Premio completamento lavoro (completion)
            "frag": [],         # Penalità frammentazione (block_penalty_vars)
            "homogeneity": [],  # Penalità disomogeneità settimanale
        }
        self.business_kpis: Dict[str, List[Any]] = {
            "n_comp": [],       # Numero cantieri completati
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
        
        # 1. Chiusura Aziendale (Priorità assoluta)
        if mod and mod.chiusura_aziendale:
            return 0, 0
            
        # 2. Straordinario (Override totale)
        if mod and mod.straordinario:
            day_n_max = mod.straordinario.num_tecnici
            day_h_max_scaled = h_max_scaled
            if mod.straordinario.mezza_giornata:
                day_h_max_scaled //= 2
            return day_n_max, day_h_max_scaled

        # 3. Weekend (Chiuso di base)
        if date.weekday() >= 5: # Sabato o Domenica
            return 0, 0
            
        # 4. Giorno standard
        techs_unavailable = (mod.tecnico_indisponibile if mod else 0) + (mod.demo if mod else 0)
        return max(0, n_max - techs_unavailable), h_max_scaled

    def get_modifier(self, date_obj: datetime.datetime) -> Optional[CapacityModifier]:
        date_str = date_obj.strftime("%Y-%m-%d")
        return self.capacity_modifiers.get(date_str)
