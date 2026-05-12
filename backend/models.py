from pydantic import BaseModel, Field, validator
from typing import List, Optional
from datetime import date, datetime

class GlobalSettings(BaseModel):
    settings_version: int = Field(default=1, description="Versione dello schema dei settings")
    H_max: float = Field(default=6.0, ge=1.0, le=12.0, description="Ore lavorative per turno per ogni tecnico")
    N_max: int = Field(default=10, ge=1, le=20, description="Numero massimo di tecnici allocabili in parallelo")
    N_vans: int = Field(default=10, ge=1, le=20, description="Numero di furgoni disponibili per il trasporto")
    Buffer_Time: float = Field(default=1.0, ge=1.0, le=1.5, description="Moltiplicatore di margine di sicurezza")
    allow_multiple_tasks_per_day: bool = Field(default=True, description="Consenti a un tecnico di lavorare su più cantieri al giorno")
    Time_Fence: Optional[str] = Field(default=None, description="Orizzonte di congelamento (YYYY-MM-DD)")

    Travel_Between_Tasks: float = Field(default=0.5, ge=0.0, le=6.0, description="Tempo di spostamento tra due cantieri diversi")
    relative_gap_limit: float = Field(default=0.05, ge=0.001, le=0.5, description="Gap relativo di arresto (0.05 = 5%)")
    max_time_in_seconds: int = Field(default=30, ge=1, le=600, description="Tempo massimo di calcolo in secondi")
    
    # Pesi Funzione Obiettivo (Range di sicurezza)
    weight_completion_bonus: int = Field(default=2000000, ge=0, le=10000000)
    weight_stuck_penalty: int = Field(default=-3000000, ge=-10000000, le=0)
    weight_span_penalty: int = Field(default=-2000, ge=-50000, le=0)
    weight_tech_stability_bonus: int = Field(default=800, ge=0, le=100000)
    weight_continuity_bonus: int = Field(default=700, ge=0, le=100000)
    weight_fragmentation_penalty: int = Field(default=-1500, ge=-100000, le=0)
    weight_underfill_penalty: int = Field(default=-100, ge=-10000, le=0)
    weight_concentration_penalty: int = Field(default=-3000, ge=-50000, le=0)
    weight_hourly_base: int = Field(default=10, ge=0, le=1000)
    weight_early_finish_factor: int = Field(default=80, ge=0, le=100)
    weight_priority_boost_factor: int = Field(default=50, ge=0, le=1000)
    weight_delay_penalty: int = Field(default=2000, ge=0, le=50000)
    weight_parallelism_bonus: int = Field(default=150, ge=0, le=5000)
    weight_travel_malus: int = Field(default=-20, ge=-10000, le=0)

    # Soglie Operative
    threshold_small_task_limit: float = Field(default=48.0, ge=0.0, le=500.0, description="Limite ore per task piccoli")
    threshold_medium_task_limit: float = Field(default=60.0, ge=0.0, le=500.0, description="Limite ore per task medi")
    threshold_completion_threshold: float = Field(default=0.7, ge=0.0, le=1.0, description="Soglia percentuale stuck")
    split_threshold: float = Field(default=120.0, ge=40.0, le=500.0, description="Soglia oltre la quale i task vengono divisi")

class TaskInput(BaseModel):
    ID_Task: str
    W_j: float
    Due_Date: Optional[str] = None
    
    # Variabili Locali (Override)
    Local_Priority_Boost: Optional[float] = None
    IsFixed: bool = False
    Preemption_Lock: bool = False
    N_max_local_j: Optional[int] = None
    StartDate_User_j: Optional[str] = Field(default=None, alias="StartDateUserj")
    preferredStartDate: Optional[date] = Field(default=None, alias="preferredStartDate")
    Max_Deviation_j: Optional[int] = None
    Travel_Time: float = Field(default=0.5, description="Tempo di viaggio per raggiungere il cantiere (ora)")

    @validator('preferredStartDate', pre=True)
    def parse_preferred_date(cls, v):
        if isinstance(v, str) and v:
            return date.fromisoformat(v)
        return v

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
    start_date: str  # Format: YYMM (e.g., "2606" for June 2026)
    repair_after_drop: bool = Field(default=False, alias="repairAfterDrop")

    @validator('tasks')
    def validate_tasks_horizon(cls, v, values):
        if 'start_date' not in values:
            return v
        
        try:
            # YYMM -> Month start
            yy = 2000 + int(values['start_date'][:2])
            mm = int(values['start_date'][2:])
            
            for task in v:
                if task.preferredStartDate:
                    # Assert: deve essere dentro l'orizzonte del mese corrente
                    if task.preferredStartDate.year != yy or task.preferredStartDate.month != mm:
                        raise ValueError(
                            f"Task {task.ID_Task}: preferredStartDate {task.preferredStartDate} "
                            f"fuori orizzonte {values['start_date']}"
                        )
        except (ValueError, IndexError):
            pass
            
        return v
