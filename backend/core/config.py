import os

class Settings:
    PROJECT_NAME: str = "AcPlanner Backend"
    VERSION: str = "1.0.0"
    API_PORT: int = 8000
    API_HOST: str = "127.0.0.1"
    
    # Solver settings
    # Solver settings
    SOLVER_SCALE: int = 100
    
    # Advanced Logic Rules (from map.md)
    NUM_SEARCH_WORKERS: int = 8
    GLOBAL_SYMMETRY_BREAKING: bool = True
    MAX_SWITCHES_PER_DAY: int = 1

settings = Settings()
