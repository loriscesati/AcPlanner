# telemetry.py
import os
import time
import threading
import logging

logger = logging.getLogger("RESOURCE_MONITOR")

class ResourceMonitor(threading.Thread):
    """
    Servizio di telemetria locale che monitora in un thread in background
    l'uso di memoria RAM (RSS) e CPU del processo Python corrente.
    """
    def __init__(self, interval: int = 10):
        super().__init__()
        self.interval = interval
        self.daemon = True
        self._stop_event = threading.Event()
        try:
            import psutil
            self.process = psutil.Process(os.getpid())
        except ImportError:
            self.process = None
            logger.warning("[TELEMETRY] psutil non è installato. La telemetria non è disponibile. Installa 'psutil' con pip.")

    def run(self) -> None:
        if not self.process:
            return
        
        logger.info(f"[TELEMETRY] Avvio monitor delle risorse in background (intervallo: {self.interval}s)")
        
        # Primo campionamento CPU
        try:
            self.process.cpu_percent(interval=None)
        except Exception:
            pass

        while not self._stop_event.is_set():
            try:
                mem_info = self.process.memory_info()
                rss_mb = mem_info.rss / (1024.0 * 1024.0)
                cpu_percent = self.process.cpu_percent(interval=None)
                logger.info(f"[TELEMETRY] RAM (RSS): {rss_mb:.2f} MB | CPU: {cpu_percent:.1f}%")
            except Exception as err:
                logger.error(f"[TELEMETRY] Errore durante il calcolo delle risorse: {err}")
            
            # Attesa sicura interrotta dallo stop event
            self._stop_event.wait(self.interval)

    def stop(self) -> None:
        self._stop_event.set()
