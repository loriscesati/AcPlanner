import datetime
from dataclasses import dataclass, field
from typing import Dict, List, Any, Tuple, Optional, Union
from ortools.sat.python import cp_model
from models import OptimizationRequest, CapacityModifier, TaskInput

@dataclass
class ProcessedTask:
    """
    Struttura typed per memorizzare gli attributi derivati dal preprocessing
    senza mutare il DTO TaskInput Pydantic.
    """
    task: TaskInput
    preferred_cal_idx: Optional[int] = None
    fixed_cal_idx: Optional[int] = None
    fixed_work_idx: Optional[int] = None
    due_cal_idx: Optional[int] = None
    workable_days_in_window: int = 0
    size_weight_j: float = 0.0
    second_month_mean_size: float = 0.0
    required_consecutive_workable_days: Optional[int] = None
    allowed_away_start_days: Optional[List[int]] = None
    allowed_away_windows: Optional[List[str]] = None
    away_blocking_days_summary: Optional[List[str]] = None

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
        
        # Struttura typed per i task processati (evita mutazione di TaskInput)
        self.processed_tasks: Dict[str, ProcessedTask] = {}
        self.task_profiles_v2 = {}

        # Variabili del Modello (Mappature)
        self.assigned_techs: Dict[Tuple[int, int], cp_model.IntVar] = {}
        self.assigned_vans: Dict[Tuple[int, int], Union[int, cp_model.IntVar]] = {}
        self.task_working_on_day: Dict[Tuple[int, int], Union[int, cp_model.BoolVar]] = {}
        self.task_daily_bools: Dict[int, List[Union[int, cp_model.BoolVar]]] = {}
        self.task_daily_hours: Dict[Tuple[int, int], Union[float, cp_model.LinearExpr]] = {}
        
        self.task_demands: Dict[int, Dict[str, int]] = {}
        self.task_vectors: Dict[int, List[int]] = {}
        
        self.is_completed: Dict[int, cp_model.BoolVar] = {}
        self.block_penalty_vars: Dict[int, cp_model.IntVar] = {}
        self.cross_month_split_vars: Dict[int, cp_model.BoolVar] = {}
        self.gap_duration_vars: Dict[int, cp_model.IntVar] = {}
        self.quad_gap_vars: Dict[int, cp_model.IntVar] = {}
        self.total_frag_tasks_var: Optional[cp_model.IntVar] = None
        self.global_exp_mult_var: Optional[cp_model.IntVar] = None
        self.num_blocks: Dict[int, cp_model.IntVar] = {}
        self.split_gaps: Dict[str, cp_model.IntVar] = {}
        self.start_A_vars: Dict[int, cp_model.IntVar] = {}
        self.start_A2_vars: Dict[int, cp_model.IntVar] = {}
        self.start_A3_vars: Dict[int, cp_model.IntVar] = {}
        self.end_A_vars: Dict[int, cp_model.IntVar] = {}
        self.end_A2_vars: Dict[int, cp_model.IntVar] = {}
        self.end_A3_vars: Dict[int, cp_model.IntVar] = {}
        self.active_A2_vars: Dict[int, cp_model.BoolVar] = {}
        self.active_A3_vars: Dict[int, cp_model.BoolVar] = {}
        self.interval_A_vars: Dict[int, cp_model.IntervalVar] = {}
        self.interval_A2_vars: Dict[int, cp_model.IntervalVar] = {}
        self.interval_A3_vars: Dict[int, cp_model.IntervalVar] = {}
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
        self.second_month_mean_size = 0.0

        # Diagnostica ed Infeasibilità
        self.input_task_count: int = 0
        self.excluded_tasks: List[Tuple[str, str]] = []  # (task_id, reason)
        self.assumption_map: Dict[int, Dict[str, Any]] = {}  # lit_index -> {group, task_id, message}
        
        # Capacità e limiti
        self.capacity_modifiers = {m.date: m for m in request.capacity_modifiers}

    def get_processed_task(self, task_or_id: Any) -> ProcessedTask:
        tid = task_or_id.ID_Task if hasattr(task_or_id, 'ID_Task') else str(task_or_id)
        if tid not in self.processed_tasks:
            # Fallback se non ancora inserito
            t_obj = next((t for t in self.request.tasks if t.ID_Task == tid), task_or_id if isinstance(task_or_id, TaskInput) else None)
            self.processed_tasks[tid] = ProcessedTask(task=t_obj)
        return self.processed_tasks[tid]

    def get_daily_limits(self, date: datetime.datetime, h_max_scaled: int, n_max: int) -> Tuple[int, int]:
        """Spostato qui per coerenza, gestisce i limiti di capacità giornalieri."""
        date_str = date.strftime("%Y-%m-%d")
        mod = self.capacity_modifiers.get(date_str)
        
        # 1. Chiusura Aziendale
        if mod and mod.chiusura_aziendale:
            if mod.straordinario:
                day_n_max = mod.straordinario.num_tecnici
                day_h_max_scaled = h_max_scaled
                if mod.straordinario.mezza_giornata:
                    day_h_max_scaled //= 2
                half_day_str = "true" if mod.straordinario.mezza_giornata else "false"
                print(f"[DAILY_LIMITS] mode=closed_overtime techs={day_n_max} half_day={half_day_str}")
                return day_n_max, day_h_max_scaled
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
