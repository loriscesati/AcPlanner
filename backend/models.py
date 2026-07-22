from pydantic import BaseModel, Field, validator, root_validator
from typing import List, Optional, NamedTuple, Any, Dict
import logging
import math

logger = logging.getLogger('CONFIG')


class SolverConstantsRegistry:
    """
    Registry singleton per le costanti numeriche e i parametri di calcolo del motore.
    Evita le 'magic numbers' hardcoded e consente l'override dinamico da configurazioni o contesto utente.
    """
    _instance = None

    CONST_FLEET_RATIO_DEFAULT: int = 3       # Tecnici per furgone: (tecnici + 2) // 3
    COMPLETION_BONUS_MULTIPLIER: float = 3.0 # Moltiplicatore di taratura per bonus completamento
    HOURLY_BASE_MULTIPLIER: float = 2.0      # Moltiplicatore di taratura per saturazione oraria
    DELAY_PENALTY_DIVISOR: float = 5.0       # Divisore di scala per penalità di ritardo
    COMPACTION_PENALTY_DIVISOR: float = 3.0  # Divisore di scala per penalità di compattamento
    SCALE_FACTOR: float = 1000.0             # Fattore di scala per coefficienti CP-SAT

    def __new__(cls):
        if cls._instance is None:
            cls._instance = super(SolverConstantsRegistry, cls).__new__(cls)
        return cls._instance


SOLVER_SETTINGS_REGISTRY = {
    "settings_version": {
        "key": "settings_version",
        "label": "Versione Schema",
        "description": "Versione dello schema dei settings",
        "group": "Motore",
        "default": 8,
        "min": 1,
        "max": 100,
        "step": 1,
        "editable": False,
        "deprecated": False,
        "visible_in_ui": False,
    },
    "H_max": {
        "key": "H_max",
        "label": "Ore Turno",
        "description": "Ore lavorative per turno per ogni tecnico",
        "group": "General",
        "default": 6.5,
        "min": 1.0,
        "max": 12.0,
        "step": 0.5,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": False,
    },
    "N_max": {
        "key": "N_max",
        "label": "Max Tecnici",
        "description": "Numero massimo di tecnici allocabili in parallelo",
        "group": "General",
        "default": 10,
        "min": 1,
        "max": 50,
        "step": 1,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": False,
    },
    "N_vans": {
        "key": "N_vans",
        "label": "Numero Furgoni",
        "description": "Numero di furgoni disponibili per il trasporto",
        "group": "General",
        "default": 6,
        "min": 1,
        "max": 20,
        "step": 1,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": False,
    },
    "Time_Fence": {
        "key": "Time_Fence",
        "label": "Congelamento Orizzonte",
        "description": "Orizzonte di congelamento (YYYY-MM-DD)",
        "group": "General",
        "default": None,
        "min": None,
        "max": None,
        "step": None,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": False,
    },
    "relative_gap_limit": {
        "key": "relative_gap_limit",
        "label": "Margine di Errore (Gap)",
        "description": "Gap relativo di arresto (0.005 = 0.5%)",
        "group": "Motore",
        "default": 0.005,
        "min": 0.0001,
        "max": 0.01,
        "step": 0.0005,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "max_time_in_seconds": {
        "key": "max_time_in_seconds",
        "label": "Timeout di Calcolo",
        "description": "Tempo massimo di calcolo in secondi",
        "group": "Motore",
        "default": 180,
        "min": 60,
        "max": 900,
        "step": 60,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "weight_multi_block_penalty": {
        "key": "weight_multi_block_penalty",
        "label": "Continuità Lavoro",
        "description": "Più alto è il valore, più il sistema eviterà di spezzare i cantieri in giorni diversi.",
        "group": "Logistica e Continuità",
        "default": -500_000,
        "min": -20_000_000,
        "max": -50_000,
        "step": 50_000,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "weight_week_homogeneity_penalty": {
        "key": "weight_week_homogeneity_penalty",
        "label": "Bilanciamento Settimanale",
        "description": "Evita sbalzi di carico: mantiene il lavoro costante tra una settimana e l'altra.",
        "group": "Logistica e Continuità",
        "default": -1_000, 
        "min": -10_000,
        "max": 0,
        "step": 500,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "weight_delay_penalty": {
        "key": "weight_delay_penalty",
        "label": "Priorità Scadenze",
        "description": "Quanto il sistema deve sforzarsi di rispettare la data di fine prevista.",
        "group": "Obiettivi e Scadenze",
        "default": -5_000, 
        "min": -20_000,
        "max": 0,
        "step": 500,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "weightperfectfitbonus": {
        "key": "weightperfectfitbonus",
        "label": "Evita Weekend",
        "description": "Premia i cantieri che iniziano e finiscono durante la settimana",
        "group": "Logistica e Continuità",
        "default": 5_000,
        "min": 0,
        "max": 15_000,
        "step": 500,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "completion_bonus": {
        "key": "completion_bonus",
        "label": "Completamento Cantiere",
        "description": "Importanza data al finire completamente un lavoro rispetto a lasciarlo parzialmente fatto",
        "group": "Obiettivi e Scadenze",
        "default": 10_000_000,
        "min": 5_000_000,
        "max": 12_000_000,
        "step": 500_000,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "hourly_base": {
        "key": "hourly_base",
        "label": "Saturazione Tecnici",
        "description": "Incoraggia il sistema a sfruttare al massimo tutte le ore disponibili dei tecnici.",
        "group": "Efficienza e Performance",
        "default": 46_000, 
        "min": 20_000,
        "max": 70_000,
        "step": 1_000,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "compaction_penalty": {
        "key": "compaction_penalty",
        "label": "Velocità Esecuzione",
        "description": "Spinge il sistema a chiudere i cantieri il prima possibile invece di diluirli nel mese.",
        "group": "Efficienza e Performance",
        "default": -10_000,
        "min": -15_000,
        "max": 0,
        "step": 500,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "time_penalty_weight": {
        "key": "time_penalty_weight",
        "label": "Peso Penalità Temporale",
        "description": "Peso della penalità applicata quando un cantiere non viene completato entro la sua data di fine prevista",
        "group": "Obiettivi e Scadenze",
        "default": 100,
        "min": 1,
        "max": 200,
        "step": 10,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
}

class SolverSettingsMetadata(BaseModel):
    key: str
    default_value: Any = None
    min: Optional[Any] = None
    max: Optional[Any] = None
    step: Optional[Any] = None
    label: str
    description: str
    group: Optional[str] = "General"
    editable: bool = True
    deprecated: bool = False
    visible_in_ui: bool = True

    class Config:
        allow_population_by_field_name = True


class GlobalSettings(BaseModel):
    settings_version: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["settings_version"]["default"],
        description=SOLVER_SETTINGS_REGISTRY["settings_version"]["description"]
    )
    H_max: float = Field(
        default=SOLVER_SETTINGS_REGISTRY["H_max"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["H_max"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["H_max"]["max"],
        description=SOLVER_SETTINGS_REGISTRY["H_max"]["description"]
    )
    N_max: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["N_max"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["N_max"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["N_max"]["max"],
        description=SOLVER_SETTINGS_REGISTRY["N_max"]["description"]
    )
    N_vans: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["N_vans"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["N_vans"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["N_vans"]["max"],
        description=SOLVER_SETTINGS_REGISTRY["N_vans"]["description"]
    )
    Time_Fence: Optional[str] = Field(
        default=SOLVER_SETTINGS_REGISTRY["Time_Fence"]["default"],
        description=SOLVER_SETTINGS_REGISTRY["Time_Fence"]["description"]
    )

    relative_gap_limit: float = Field(
        default=SOLVER_SETTINGS_REGISTRY["relative_gap_limit"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["relative_gap_limit"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["relative_gap_limit"]["max"],
        multiple_of=SOLVER_SETTINGS_REGISTRY["relative_gap_limit"]["step"],
        description=SOLVER_SETTINGS_REGISTRY["relative_gap_limit"]["description"]
    )
    max_time_in_seconds: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["max_time_in_seconds"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["max_time_in_seconds"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["max_time_in_seconds"]["max"],
        multiple_of=SOLVER_SETTINGS_REGISTRY["max_time_in_seconds"]["step"],
        description=SOLVER_SETTINGS_REGISTRY["max_time_in_seconds"]["description"]
    )
    
    # Pesi Funzione Obiettivo — soft constraints attivi
    weight_multi_block_penalty: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["weight_multi_block_penalty"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["weight_multi_block_penalty"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["weight_multi_block_penalty"]["max"],
        multiple_of=SOLVER_SETTINGS_REGISTRY["weight_multi_block_penalty"]["step"],
        description=SOLVER_SETTINGS_REGISTRY["weight_multi_block_penalty"]["description"]
    )
    weight_week_homogeneity_penalty: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["weight_week_homogeneity_penalty"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["weight_week_homogeneity_penalty"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["weight_week_homogeneity_penalty"]["max"],
        multiple_of=SOLVER_SETTINGS_REGISTRY["weight_week_homogeneity_penalty"]["step"],
        description=SOLVER_SETTINGS_REGISTRY["weight_week_homogeneity_penalty"]["description"]
    )
    weight_delay_penalty: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["weight_delay_penalty"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["weight_delay_penalty"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["weight_delay_penalty"]["max"],
        multiple_of=SOLVER_SETTINGS_REGISTRY["weight_delay_penalty"]["step"],
        description=SOLVER_SETTINGS_REGISTRY["weight_delay_penalty"]["description"]
    )
    weightperfectfitbonus: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["weightperfectfitbonus"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["weightperfectfitbonus"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["weightperfectfitbonus"]["max"],
        multiple_of=SOLVER_SETTINGS_REGISTRY["weightperfectfitbonus"]["step"],
        description=SOLVER_SETTINGS_REGISTRY["weightperfectfitbonus"]["description"]
    )

    # Pesi fissi dell'obiettivo (configurabili)
    completion_bonus: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["completion_bonus"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["completion_bonus"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["completion_bonus"]["max"],
        multiple_of=SOLVER_SETTINGS_REGISTRY["completion_bonus"]["step"],
        description=SOLVER_SETTINGS_REGISTRY["completion_bonus"]["description"]
    )
    hourly_base: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["hourly_base"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["hourly_base"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["hourly_base"]["max"],
        multiple_of=SOLVER_SETTINGS_REGISTRY["hourly_base"]["step"],
        description=SOLVER_SETTINGS_REGISTRY["hourly_base"]["description"]
    )
    compaction_penalty: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["compaction_penalty"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["compaction_penalty"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["compaction_penalty"]["max"],
        multiple_of=SOLVER_SETTINGS_REGISTRY["compaction_penalty"]["step"],
        description=SOLVER_SETTINGS_REGISTRY["compaction_penalty"]["description"]
    )

    front_loading_bias: float = Field(
        default=1.5,
        ge=1.0, le=2.0,
        description="Moltiplicatore bonus per task nel mese corrente"
    )
    time_penalty_weight: int = Field(
        default=SOLVER_SETTINGS_REGISTRY["time_penalty_weight"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["time_penalty_weight"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["time_penalty_weight"]["max"],
        multiple_of=SOLVER_SETTINGS_REGISTRY["time_penalty_weight"]["step"],
        description=SOLVER_SETTINGS_REGISTRY["time_penalty_weight"]["description"]
    )
    penalty_factors: Optional[Dict[str, float]] = Field(
        default_factory=lambda: {
            "base_penalty_factor": 1.0,
            "time_delay_multiplier": 5.0
        },
        description="Mappa opzionale dei fattori di moltiplicazione e scala delle penalità (base_penalty_factor, time_delay_multiplier)"
    )


class TaskWorkProfile(NamedTuple):
    days_pieni: int
    has_residuo: bool
    tecnici_residuo: int


def calculate_task_work_profile(w_j: float, h_max: float, n_max_local_j: Optional[int] = None) -> TaskWorkProfile:
    cap_tecnici = n_max_local_j if n_max_local_j is not None else (1 if w_j < h_max else 2)
    capacity_per_day = cap_tecnici * h_max
    if capacity_per_day <= 0:
        return TaskWorkProfile(days_pieni=0, has_residuo=False, tecnici_residuo=0)
    days_pieni = int(w_j // capacity_per_day)
    ore_residuo = w_j - (days_pieni * capacity_per_day)
    has_residuo = ore_residuo > 1e-5
    if has_residuo:
        tecnici_residuo = int(math.ceil(ore_residuo / h_max))
        if cap_tecnici >= 4:
            tecnici_residuo = max(3, tecnici_residuo)
        else:
            tecnici_residuo = cap_tecnici
    else:
        tecnici_residuo = 0
    return TaskWorkProfile(
        days_pieni=days_pieni,
        has_residuo=has_residuo,
        tecnici_residuo=tecnici_residuo
    )


class TaskInput(BaseModel):
    ID_Task: str
    W_j: float
    Due_Date: Optional[str] = None
    
    # Variabili Locali e Alias con compatibilità Frontend
    Local_Priority_Boost: Optional[float] = Field(default=None, alias="Priorita")
    IsFixed: bool = False
    N_max_local_j: Optional[int] = None
    StartDate_User_j: Optional[str] = Field(default=None, alias="StartDateUserj")
    Deadline_j: Optional[str] = None
    ID_Commessa: Optional[str] = None
    ID_Lavorazione: Optional[str] = None
    N_Tecnici: Optional[int] = 1
    Max_Deviation_j: Optional[int] = None
    Penalty_Delay: Optional[float] = None
    Penalty_Split: Optional[float] = None
    custom_vector: Optional[list[int]] = None
    Is_Trasferta: bool = Field(default=False, alias="IsTrasferta")
    Is_Standby: bool = Field(default=False, alias="IsStandby")
    venditore: Optional[str] = None
    fixed_cal_idx: Optional[int] = None
    fixed_work_idx: Optional[int] = None
    due_cal_idx: Optional[int] = None
    size_weight_j: Optional[float] = None
    second_month_mean_size: Optional[float] = None
    required_consecutive_workable_days: Optional[int] = None
    allowed_away_start_days: Optional[list[int]] = None
    allowed_away_windows: Optional[list[str]] = None
    away_blocking_days_summary: Optional[list[str]] = None

    class Config:
        allow_population_by_field_name = True

    @root_validator(pre=True)
    def handle_legacy_task_fields(cls, values):
        # Compatibilità per 'Priorita' sia se inviato come nome originale che come alias
        if 'Priorita' in values and 'Local_Priority_Boost' not in values:
            try:
                values['Local_Priority_Boost'] = float(values['Priorita'])
            except (ValueError, TypeError):
                pass
            
        # Gestione compatibilità 'Preemption_Lock' -> 'IsFixed' se IsFixed non è specificato
        legacy_keys = ['PreemptionLock', 'preemptionLock', 'preemption_lock', 'Preemption_Lock']
        for key in legacy_keys:
            if key in values:
                val = values.pop(key)
                if 'IsFixed' not in values and isinstance(val, bool):
                    values['IsFixed'] = val
        return values

    def get_cap_tecnici(self, h_max: float) -> int:
        return self.N_max_local_j if self.N_max_local_j is not None else (1 if self.W_j < h_max else 2)

    def get_work_profile(self, h_max: float) -> TaskWorkProfile:
        cap_tecnici = self.get_cap_tecnici(h_max)
        capacity_per_day = cap_tecnici * h_max
        if capacity_per_day <= 0:
            return TaskWorkProfile(days_pieni=0, has_residuo=False, tecnici_residuo=0)
        days_pieni = int(self.W_j // capacity_per_day)
        ore_residuo = self.W_j - (days_pieni * capacity_per_day)
        has_residuo = ore_residuo > 1e-5
        if has_residuo:
            tecnici_residuo = int(math.ceil(ore_residuo / h_max))
            if cap_tecnici >= 4:
                tecnici_residuo = max(3, tecnici_residuo)
            else:
                tecnici_residuo = cap_tecnici
        else:
            tecnici_residuo = 0
        return TaskWorkProfile(
            days_pieni=days_pieni,
            has_residuo=has_residuo,
            tecnici_residuo=tecnici_residuo
        )

    def clone_to_mutable(self, **overrides) -> 'TaskInput':
        """
        Crea una copia sicura dell'oggetto TaskInput (Deep Copy / Clone) consentendo
        l'override esplicito di attributi modificabili (es. W_j, N_max_local_j, Local_Priority_Boost,
        due_cal_idx, fixed_cal_idx, size_weight_j, ecc.) senza alterare la Single Source of Truth
        dell'oggetto originale di input.
        """
        data = self.model_dump(by_alias=False)
        data.update(overrides)
        return TaskInput(**data)


class OvertimeConfig(BaseModel):
    num_tecnici: int = Field(default=1, ge=1, le=20)
    mezza_giornata: bool = Field(default=False)


class CapacityModifier(BaseModel):
    date: str
    tecnico_indisponibile: int = 0
    chiusura_aziendale: bool = False
    meccanico: int = 0
    demo: int = 0
    straordinario: Optional[OvertimeConfig] = None


class OptimizationRequest(BaseModel):
    settings: GlobalSettings
    tasks: List[TaskInput]
    capacity_modifiers: List[CapacityModifier] = []
    start_date: str

    @validator('start_date')
    def validate_start_date_format(cls, v):
        import re
        if not re.match(r'^\d{4}$', v):
            raise ValueError("start_date deve essere nel formato YYMM (es. 2605)")
        try:
            mm = int(v[2:])
            if mm < 1 or mm > 12:
                raise ValueError("Mese non valido in start_date")
        except Exception:
            raise ValueError("start_date deve contenere cifre numeriche valide")
        return v


class RecomputeRequest(BaseModel):
    settings: GlobalSettings
    tasks: List[TaskInput]
    capacity_modifiers: List[CapacityModifier] = []
    start_date: str
    schedule: List[Dict[str, Any]]


class TaskResponseModel(TaskInput):
    """
    Modello di risposta per i task, arricchito con le metriche KPI di calcolo calcolate dal backend.
    Estende TaskInput garantendo che le proprietà aggiuntive siano documentate nello schema OpenAPI.
    """
    working_days_needed: Optional[int] = Field(default=0, description="Giorni lavorativi teorici necessari")
    working_days_planned: Optional[int] = Field(default=0, description="Giorni lavorativi effettivamente pianificati dal solver")
    is_completed_solver: Optional[bool] = Field(default=False, description="Indica se il task è completato secondo il solver")
    is_completed_real: Optional[bool] = Field(default=False, description="Indica se il task è stato completato al 100% in base alle ore")
    progress_real: Optional[float] = Field(default=0.0, description="Avanzamento percentuale reale (0.0 - 1.0)")


class JobStatusResponse(BaseModel):
    job_id: str
    status: str
    progress: int = 0
    result: Optional[Any] = None
    error: Optional[str] = None
    metrics: Optional[Dict[str, Any]] = None
    formatted_results: Optional[List[Dict[str, Any]]] = None
    infeasibility_hints: Optional[List[str]] = None
    tasks: Optional[List[TaskResponseModel]] = Field(default=None, description="Elenco dei task arricchiti con metriche KPI")
    schedule: Optional[List[Dict[str, Any]]] = None
    solverDiagnostics: Optional[Dict[str, Any]] = Field(default=None, description="Diagnostiche dettagliate del solver")
    kpis: Optional[Dict[str, Any]] = Field(default=None, description="Indicatori chiave di prestazione (KPI)")
    gantt_grid: Optional[List[Dict[str, Any]]] = None
    include_summary_only: Optional[bool] = Field(default=False, description="Indica se il payload restituisce solo un riepilogo a causa del numero elevato di task")
    pagination_summary: Optional[Dict[str, Any]] = Field(default=None, description="Riepilogo della paginazione (has_more, count, total)")


print("[CONFIG] CONFIG_CLEANUP_V2_OK")
logger.info("[CONFIG] CONFIG_CLEANUP_V2_OK")

for key, p in SOLVER_SETTINGS_REGISTRY.items():
    dep_str = str(p["deprecated"]).lower()
    vis_str = str(p["visible_in_ui"]).lower()
    print(f"[SOLVER-SCHEMA] key={key} default={p['default']} min={p['min']} max={p['max']} step={p['step']} visible={vis_str} deprecated={dep_str}", flush=True)

print("[SOLVER-SCHEMA] owner=models.py", flush=True)
print("[SOLVER-SCHEMA] endpoint_enabled=true", flush=True)
print("[SOLVER-SCHEMA] final_status=OK", flush=True)