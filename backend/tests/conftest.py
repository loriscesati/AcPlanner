"""
Pytest configuration per backend/tests/.
Aggiunge backend/ al sys.path in modo che gli import come
`from main import app` e `import job_manager` funzionino
senza modifiche ai file di test.
"""
import sys
import os

# Aggiungi la directory backend/ (genitore di questa cartella)
# all'inizio di sys.path.
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..'))

