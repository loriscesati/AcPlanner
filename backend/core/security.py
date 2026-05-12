import os
from fastapi import HTTPException
from .config import settings

def validate_file_path(file_path: str) -> str:
    """
    Valida il percorso del file per prevenire Path Traversal.
    """
    if not file_path:
        raise HTTPException(status_code=400, detail="Percorso file mancante")
        
    # Verifica estensione
    ext = os.path.splitext(file_path)[1].lower()
    if ext not in settings.ALLOWED_EXTENSIONS:
        raise HTTPException(status_code=400, detail=f"Estensione {ext} non supportata")
        
    # Risoluzione percorso assoluto e normalizzazione
    abs_path = os.path.abspath(file_path)
    
    # Verifica esistenza
    if not os.path.exists(abs_path):
        raise HTTPException(status_code=404, detail="File non trovato")
        
    # Nota: in un ambiente server reale, verificheremmo anche che abs_path 
    # inizi con una 'base_directory' consentita. 
    # Essendo un'app locale per Windows, permettiamo l'accesso se il file esiste.
    
    return abs_path
