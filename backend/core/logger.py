import logging
import sys
from typing import Any

def get_logger(module: str) -> Any:
    """
    Restituisce un logger configurato per il modulo specificato.
    Formato: [LEVEL][MODULE] messaggio
    
    Uso:
        from core.logger import get_logger
        logger = get_logger('SOLVER')
        logger.info('Job avviato')   → [INFO][SOLVER] Job avviato
    """
    # Ottieni il logger base
    base_logger = logging.getLogger(f'acplanner.{module.lower()}')
    
    if not base_logger.handlers:
        handler = logging.StreamHandler(sys.stdout)
        # Il formatter userà 'module_tag' che iniettiamo tramite LoggerAdapter
        formatter = logging.Formatter(
            fmt='[%(levelname)s][%(module_tag)s] %(message)s',
            datefmt='%H:%M:%S'
        )
        handler.setFormatter(formatter)
        base_logger.addHandler(handler)
        # Evita che il log venga propagato al root logger se ha già un handler
        # così non duplichiamo i log se il root è configurato
        base_logger.propagate = False
    
    # Aggiungi il tag del modulo come extra di default tramite LoggerAdapter
    return logging.LoggerAdapter(
        base_logger,
        {'module_tag': module.upper()}
    )

def configure_root_logger(level: int = logging.INFO) -> None:
    """
    Configura il logger root dell'applicazione.
    Chiamare una volta sola in main.py all'avvio.
    """
    logging.basicConfig(
        level=level,
        format='[%(levelname)s][%(name)s] %(message)s',
        stream=sys.stdout,
        force=True
    )
    # Silenzia librerie rumorose
    logging.getLogger('uvicorn.access').setLevel(logging.WARNING)
    logging.getLogger('uvicorn.error').setLevel(logging.WARNING)
    logging.getLogger('fastapi').setLevel(logging.WARNING)
