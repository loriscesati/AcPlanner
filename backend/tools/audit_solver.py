import re
import sys
import os

# Aggiungiamo la cartella corrente al path per importare i modelli
sys.path.append(os.path.dirname(os.path.abspath(__file__)))

try:
    from models import GlobalSettings
except ImportError:
    print("Errore: Impossibile importare GlobalSettings da models.py")
    sys.exit(1)

def audit_solver():
    solver_dir = os.path.join(os.path.dirname(__file__), 'core', 'solver')
    files_to_read = [os.path.join(os.path.dirname(__file__), 'solver.py')]
    if os.path.exists(solver_dir):
        for f_name in os.listdir(solver_dir):
            if f_name.endswith('.py'):
                files_to_read.append(os.path.join(solver_dir, f_name))
    
    content = ""
    for f_path in files_to_read:
        with open(f_path, 'r', encoding='utf-8') as f:
            content += f.read() + "\n"

    # 1. Trova tutti i riferimenti a request.settings.XXXX
    # Escludiamo i metodi e le classi, cerchiamo solo i campi
    params_in_code = set(re.findall(r'request\.settings\.([a-zA-Z0-9_]+)', content))
    
    # 2. Ottieni i campi definiti nel modello Pydantic
    params_in_model = set(GlobalSettings.model_fields.keys())

    # 3. Parametri tecnici noti che sono in Settings (core/config.py) ma non nel payload
    # Questi non sono "mismatch" se usati correttamente tramite 'settings.XXXX'
    params_in_core_config = set(re.findall(r'settings\.([A-Z0-9_]+)', content))

    print("=== SOLVER PARAMETERS AUDIT REPORT ===")
    
    # Parametri usati nel codice ma mancanti nel modello API
    missing_in_model = params_in_code - params_in_model
    if missing_in_model:
        print("\n[ERR] Parametri usati in solver.py ma MANCANTI in models.py (API):")
        for p in sorted(missing_in_model):
            print(f"  - {p}")
    else:
        print("\n[OK] Tutti i parametri 'request.settings' usati nel codice sono definiti nel modello.")

    # Parametri definiti nel modello ma mai usati nel codice del solver
    unused_in_solver = params_in_model - params_in_code
    # Ignoriamo settings_version e campi di configurazione calendario/giorni
    ignored = {'settings_version', 'Enable_Saturday', 'Saturday_Is_Half_Day', 'Saturday_Tech_Count', 'Time_Fence'}
    unused_in_solver -= ignored
    
    if unused_in_solver:
        print("\n[WARN] Parametri definiti in models.py ma NON usati in solver.py:")
        for p in sorted(unused_in_solver):
            print(f"  - {p}")
    else:
        print("\n[OK] Tutti i parametri del modello (eccetto config calendario) sono usati dal solver.")

    # Costanti Hard-coded sospette
    # Cerchiamo numeri "magici" in objective_terms.append o model.Add
    magic_numbers = re.findall(r'objective_terms\.append\(.*\* (?!self\.weights|early_w|delay_w|prio_w|travel_h_scaled)([0-9\.]+)\)', content)
    if magic_numbers:
        print("\n[WARN] Possibili numeri magici (hard-coded) trovati nella funzione obiettivo:")
        for n in set(magic_numbers):
            if n not in ('0', '1'):
                print(f"  - Coefficiente: {n}")

    # Costanti tecniche in core/config.py
    if params_in_core_config:
        print("\n[INFO] Parametri tecnici (hard-coded in core/config.py):")
        for p in sorted(params_in_core_config):
            print(f"  - {p}")

    print("\n=== FINE REPORT ===")
    
    if missing_in_model:
        sys.exit(1)
    sys.exit(0)

if __name__ == "__main__":
    audit_solver()
