import logging
import sys
import threading
from typing import Any

_replaced_count = 0
_lock = threading.Lock()

def get_replaced_count():
    global _replaced_count
    with _lock:
        return _replaced_count

def increment_replaced_count(n):
    global _replaced_count
    with _lock:
        _replaced_count += n

class AsciiSafeFormatter(logging.Formatter):
    def format(self, record):
        formatted = super().format(record)
        non_ascii = sum(1 for c in formatted if ord(c) > 127)
        if non_ascii > 0:
            increment_replaced_count(non_ascii)
        return formatted.encode('ascii', errors='replace').decode('ascii')

def get_logger(module: str) -> Any:
    """
    Restituisce un logger configurato per il modulo specificato.
    Formato: [LEVEL][MODULE] messaggio
    """
    base_logger = logging.getLogger(f'acplanner.{module.lower()}')
    
    if not base_logger.handlers:
        handler = logging.StreamHandler(sys.stdout)
        formatter = AsciiSafeFormatter(
            fmt='[%(levelname)s][%(module_tag)s] %(message)s',
            datefmt='%H:%M:%S'
        )
        handler.setFormatter(formatter)
        base_logger.addHandler(handler)
        base_logger.propagate = False
    
    return logging.LoggerAdapter(
        base_logger,
        {'module_tag': module.upper()}
    )

def configure_root_logger(level: int = logging.INFO) -> None:
    """
    Configura il logger root dell'applicazione.
    Chiamare una volta sola in main.py all'avvio.
    """
    root = logging.getLogger()
    root.setLevel(level)
    root.handlers = []
    
    handler = logging.StreamHandler(sys.stdout)
    formatter = AsciiSafeFormatter(
        fmt='[%(levelname)s][%(name)s] %(message)s',
        datefmt='%H:%M:%S'
    )
    handler.setFormatter(formatter)
    root.addHandler(handler)

    logging.getLogger('uvicorn.access').setLevel(logging.WARNING)
    logging.getLogger('uvicorn.error').setLevel(logging.WARNING)
    logging.getLogger('fastapi').setLevel(logging.WARNING)
