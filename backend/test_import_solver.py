print("Avvio test importazione solver...")
try:
    import solver
    print("Solver importato correttamente!")
except Exception as e:
    print(f"Errore durante l'importazione del solver: {e}")
    import traceback
    traceback.print_exc()
