from pydantic import BaseModel, Field, field_validator, AliasChoices, model_validator, ConfigDict
from typing import List, Optional, NamedTuple, Any, Dict
import datetime
import logging
import math

logger = logging.getLogger('CONFIG')


class SolverConstantsRegistry:
    """
    Registry per le costanti numeriche e i parametri di calcolo del motore.
    Evita le 'magic numbers' hardcoded e consente l'override dinamico da configurazioni o contesto utente.
    Funziona come namespace statico.
    """
    CONST_FLEET_RATIO_DEFAULT: int = 3       # Tecnici per furgone: (tecnici + 2) // 3
    COMPLETION_BONUS_MULTIPLIER: float = 3.0 # Moltiplicatore di taratura per bonus completamento
    HOURLY_BASE_MULTIPLIER: float = 2.0      # Moltiplicatore di taratura per saturazione oraria
    DELAY_PENALTY_DIVISOR: float = 5.0       # Divisore di scala per penalità di ritardo
    COMPACTION_PENALTY_DIVISOR: float = 3.0  # Divisore di scala per penalità di compattamento
    CROSS_MONTH_SPLIT_PENALTY_MULTIPLIER: float = 1.5 # Moltiplicatore sul bonus completamento per penalità spezzamento cross-mese
    CROSS_MONTH_GAP_PENALTY_WEIGHT: int = 5_000_000 # Penalità al giorno di buco per spezzamento cross-mese
    QUADRATIC_GAP_PENALTY_WEIGHT: int = 1_500_000 # Peso base per penalità quadratica sui giorni lavorativi di buco (gap^2 * W)
    GLOBAL_EXPONENTIAL_SPLIT_CAP: int = 10000 # Cap massimo per il moltiplicatore esponenziale globale di frammentazione
    CONST_PENALTY_OVERBOOKING: int = -50_000_000 # Penalità immensa per scoraggiare l'overbooking di tecnici/furgoni, usata solo per evitare INFEASIBLE
    SCALE_FACTOR: float = 1000.0             # Fattore di scala per coefficienti CP-SAT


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
        "label": "Penalità Frammentazione",
        "description": "Malus applicato quando un cantiere viene spezzato in blocchi non adiacenti per vincoli di capacità.",
        "group": "Logistica e Continuità",
        "default": -250_000_000,
        "min": -500_000_000,
        "max": -50_000_000,
        "step": 10_000_000,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "weight_week_homogeneity_penalty": {
        "key": "weight_week_homogeneity_penalty",
        "label": "Bilanciamento Settimanale",
        "description": "Evita sbalzi di carico: mantiene il lavoro costante tra una settimana e l'altra.",
        "group": "Logistica e Continuità",
        "default": -50_000, 
        "min": -500_000,
        "max": 0,
        "step": 25_000,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "weight_delay_penalty": {
        "key": "weight_delay_penalty",
        "label": "Priorità Scadenze",
        "description": "Quanto il sistema deve sforzarsi di rispettare la data di fine prevista.",
        "group": "Obiettivi e Scadenze",
        "default": -10_000_000, 
        "min": -50_000_000,
        "max": -1_000_000,
        "step": 1_000_000,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "weightperfectfitbonus": {
        "key": "weightperfectfitbonus",
        "label": "Evita Weekend",
        "description": "Premia i cantieri che iniziano e finiscono durante la settimana",
        "group": "Logistica e Continuità",
        "default": 1_000_000,
        "min": 0,
        "max": 5_000_000,
        "step": 100_000,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "completion_bonus": {
        "key": "completion_bonus",
        "label": "Completamento Cantiere",
        "description": "Importanza data al finire completamente un lavoro rispetto a lasciarlo parzialmente fatto",
        "group": "Obiettivi e Scadenze",
        "default": 500_000_000,
        "min": 100_000_000,
        "max": 1_000_000_000,
        "step": 25_000_000,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "hourly_base": {
        "key": "hourly_base",
        "label": "Saturazione Tecnici",
        "description": "Incoraggia il sistema a sfruttare al massimo tutte le ore disponibili dei tecnici.",
        "group": "Efficienza e Performance",
        "default": 50_000, 
        "min": 10_000,
        "max": 200_000,
        "step": 5_000,
        "editable": True,
        "deprecated": False,
        "visible_in_ui": True,
    },
    "front_loading_bias": {
        "key": "front_loading_bias",
        "label": "Front Loading Bias",
        "description": "Moltiplicatore bonus per task nel mese corrente",
        "group": "Motore",
        "default": 1.5,
        "min": 1.0,
        "max": 2.0,
        "step": 0.1,
        "editable": False,
        "deprecated": False,
        "visible_in_ui": False,
    },
    "penalty_factors": {
        "key": "penalty_factors",
        "label": "Fattori Penalità",
        "description": "Mappa opzionale dei fattori di moltiplicazione e scala delle penalità (base_penalty_factor, time_delay_multiplier)",
        "group": "Motore",
        "default": {
            "base_penalty_factor": 1.0,
            "time_delay_multiplier": 5.0,
        },
        "min": None,
        "max": None,
        "step": None,
        "editable": False,
        "deprecated": False,
        "visible_in_ui": False,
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

    model_config = ConfigDict(populate_by_name=True)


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
        validation_alias=AliasChoices('weight_multi_block_penalty', 'weight_multi_block_separation'),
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


    front_loading_bias: float = Field(
        default=SOLVER_SETTINGS_REGISTRY["front_loading_bias"]["default"],
        ge=SOLVER_SETTINGS_REGISTRY["front_loading_bias"]["min"],
        le=SOLVER_SETTINGS_REGISTRY["front_loading_bias"]["max"],
        description=SOLVER_SETTINGS_REGISTRY["front_loading_bias"]["description"]
    )

    penalty_factors: Optional[Dict[str, float]] = Field(
        default_factory=lambda: dict(SOLVER_SETTINGS_REGISTRY["penalty_factors"]["default"]),
        description=SOLVER_SETTINGS_REGISTRY["penalty_factors"]["description"]
    )


class TaskWorkProfile(NamedTuple):
    days_pieni: int
    has_residuo: bool
    tecnici_residuo: int

class TaskInput(BaseModel):
    ID_Task: str
    W_j: float
    Due_Date: Optional[str] = None
    
    # Variabili Locali e Alias con compatibilità Frontend
    Local_Priority_Boost: Optional[float] = Field(default=None, validation_alias=AliasChoices('Local_Priority_Boost', 'Priorita'))
    IsFixed: bool = Field(default=False, validation_alias=AliasChoices('IsFixed', 'isFixed', 'is_fixed', 'PreemptionLock', 'preemptionLock', 'preemption_lock', 'Preemption_Lock'))
    isManualModification: bool = Field(default=False, validation_alias=AliasChoices('isManualModification', 'is_manual_modification', 'IsManualModification'))
    N_max_local_j: Optional[int] = None
    StartDate_User_j: Optional[str] = Field(default=None, validation_alias=AliasChoices('StartDate_User_j', 'StartDateUserj', 'startDateUserJ', 'startDate_user_j'))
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

    model_config = ConfigDict(populate_by_name=True, extra="ignore")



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

    @model_validator(mode='after')
    def validate_overtime_allowed(self) -> 'CapacityModifier':
        if self.straordinario is not None:
            is_weekend = False
            try:
                dt = datetime.datetime.strptime(self.date, "%Y-%m-%d")
                is_weekend = dt.weekday() >= 5
            except Exception:
                logger.debug("[OVERTIME_VALIDATION] rejected=invalid_date_format")
                raise ValueError(f"Formato data non valido per straordinario: {self.date}")

            if not is_weekend and not self.chiusura_aziendale:
                logger.debug("[OVERTIME_VALIDATION] rejected=weekday_open")
                raise ValueError(
                    f"Lo straordinario non è consentito su un feriale ordinario aperto ({self.date}). "
                    f"È consentito solo nei weekend o con chiusura aziendale attiva."
                )
        return self


class OptimizationRequest(BaseModel):
    settings: GlobalSettings
    tasks: List[TaskInput]
    capacity_modifiers: List[CapacityModifier] = []
    start_date: str

    @field_validator('start_date')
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
    gap: Optional[float] = None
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

    @model_validator(mode='before')
    @classmethod
    def sanitize_payload(cls, data: Any) -> Any:
        """
        Validazione strutturale e sanitizzazione automatica del payload prima della serializzazione:
        se len(tasks) > 5000, attiva include_summary_only e popola pagination_summary.
        """
        if isinstance(data, dict):
            task_list = data.get("tasks")
            max_limit = 5000
            if task_list and len(task_list) > max_limit:
                total_count = len(task_list)
                data = dict(data)
                data["tasks"] = task_list[:max_limit]
                data["include_summary_only"] = True
                data["pagination_summary"] = {
                    "has_more": True,
                    "count": max_limit,
                    "total": total_count
                }
        return data


print("[CONFIG] CONFIG_CLEANUP_V2_OK")
logger.info("[CONFIG] CONFIG_CLEANUP_V2_OK")

for key, p in SOLVER_SETTINGS_REGISTRY.items():
    dep_str = str(p["deprecated"]).lower()
    vis_str = str(p["visible_in_ui"]).lower()
    print(f"[SOLVER-SCHEMA] key={key} default={p['default']} min={p['min']} max={p['max']} step={p['step']} visible={vis_str} deprecated={dep_str}", flush=True)

print("[SOLVER-SCHEMA] owner=models.py", flush=True)
print("[SOLVER-SCHEMA] endpoint_enabled=true", flush=True)
print("[SOLVER-SCHEMA] final_status=OK", flush=True)