import os

class Settings:
    PROJECT_NAME: str = "AcPlanner Backend"
    VERSION: str = "1.0.0"
    API_HOST: str = "127.0.0.1"
    DEBUG_MODE: bool = False
    QUALITY_WARN_IF_SUBOPTIMAL: bool = True
    
    # Solver settings
    SOLVER_SCALE: int = 100

settings = Settings()

