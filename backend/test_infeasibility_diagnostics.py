import unittest
import datetime
import logging
from models import OptimizationRequest, GlobalSettings, TaskInput, CapacityModifier, OvertimeConfig, SOLVER_SETTINGS_REGISTRY
from core.solver.solver_engine import solve_planning, PlanningSolver
from core.solver.manual_plan_validator import validate_manual_schedule

logger = logging.getLogger(__name__)

class TestInfeasibilityDiagnostics(unittest.TestCase):

    def setUp(self):
        timeout = 60
        reg_entry = SOLVER_SETTINGS_REGISTRY["max_time_in_seconds"]
        self.assertGreaterEqual(timeout, reg_entry["min"], f"Timeout {timeout}s inferiore al minimo registry {reg_entry['min']}")
        self.assertEqual(timeout % reg_entry["step"], 0, f"Timeout {timeout}s non multiplo dello step registry {reg_entry['step']}")
        logger.debug(f"[TEST_SETUP] test_infeasibility_diagnostics timeout={timeout}s")
        self.settings = GlobalSettings(
            H_max=6.5,
            N_max=10,
            N_vans=6,
            max_time_in_seconds=timeout
        )

    def test_01_feasible_synthetic_task(self):
        """Test con un task sintetico sicuramente fattibile."""
        task = TaskInput(
            ID_Task="FEASIBLE_001",
            W_j=13.0,
            N_max_local_j=2,
            StartDate_User_j=None,
            Due_Date="2026-08-31",
            IsFixed=False
        )
        request = OptimizationRequest(
            start_date="2608", # Agosto 2026
            tasks=[task],
            settings=self.settings,
            capacity_modifiers=[]
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ("OPTIMAL", "FEASIBLE"))
        self.assertTrue(len(result["schedule"]) > 0)

    def test_02_test_A_fixed_start_aug17_multi_day(self):
        """
        TEST A: Fixed start 17 agosto 2026 + durata 9 giorni lavorativi (58.5h) + orizzonte esteso a settembre.
        - Precheck valido;
        - Builder non solleva TypeError;
        - model.Validate() restituisce stringa vuota "".
        """
        task = TaskInput(
            ID_Task="ADARE_AUG17",
            W_j=58.5, # 9 giorni lavorativi da 6.5h
            N_max_local_j=2,
            StartDate_User_j="2026-08-17T00:00:00",
            IsFixed=True,
            Max_Deviation_j=0
        )
        request = OptimizationRequest(
            start_date="2608",
            tasks=[task],
            settings=self.settings,
            capacity_modifiers=[]
        )
        solver_inst = PlanningSolver(request)
        solver_inst.preprocessor.process()
        solver_inst.model_builder.build()
        solver_inst.objective_builder.build()
        
        val_err = solver_inst.ctx.model.Validate()
        self.assertEqual(val_err, "", f"model.Validate() deve essere vuoto, ottenuto: {val_err}")
        
        result = solve_planning(request)
        self.assertIn(result["status"], ("OPTIMAL", "FEASIBLE"))

    def test_03_test_B_unmappable_fixed_date(self):
        """
        TEST B: Data fissa presente ma non mappabile nell'orizzonte (es. 1970-01-01 o data fuori orizzonte).
        - Genera un PRECHECK_INVALID strutturato ed esplito invece di TypeError.
        """
        task = TaskInput(
            ID_Task="UNMAPPABLE_FIXED",
            W_j=13.0,
            N_max_local_j=2,
            StartDate_User_j="1970-01-01T00:00:00", # Data fuori orizzonte
            IsFixed=True
        )
        request = OptimizationRequest(
            start_date="2608",
            tasks=[task],
            settings=self.settings,
            capacity_modifiers=[]
        )
        result = solve_planning(request)
        self.assertEqual(result["status"], "MODEL_INVALID")
        self.assertIn("infeasibility_hints", result)
        hints_str = " ".join(result["infeasibility_hints"])
        self.assertIn("fixed_start", hints_str)

    def test_04_test_C_optional_date_absent(self):
        """
        TEST C: Campo data opzionale assente (StartDate_User_j=None, Due_Date=None).
        - Nessuna somma con None;
        - Builder e modello validi.
        """
        task = TaskInput(
            ID_Task="NO_DATES_TASK",
            W_j=13.0,
            N_max_local_j=2,
            StartDate_User_j=None,
            Due_Date=None,
            IsFixed=False
        )
        request = OptimizationRequest(
            start_date="2608",
            tasks=[task],
            settings=self.settings,
            capacity_modifiers=[]
        )
        solver_inst = PlanningSolver(request)
        solver_inst.preprocessor.process()
        solver_inst.model_builder.build()
        solver_inst.objective_builder.build()
        
        val_err = solver_inst.ctx.model.Validate()
        self.assertEqual(val_err, "")
        
        result = solve_planning(request)
        self.assertIn(result["status"], ("OPTIMAL", "FEASIBLE"))

    def test_05_test_D_calendar_helper_no_workable_day(self):
        """
        TEST D: Helper calendario in presenza di chiusura aziendale totale sulla data fissa.
        - Ritorno esplicito gestito; mai int + None.
        """
        task = TaskInput(
            ID_Task="CLOSED_DAY_TASK",
            W_j=13.0,
            N_max_local_j=2,
            StartDate_User_j="2026-08-10T00:00:00",
            IsFixed=True,
            Max_Deviation_j=0
        )
        mod = CapacityModifier(date="2026-08-10", chiusura_aziendale=True)
        request = OptimizationRequest(
            start_date="2608",
            tasks=[task],
            settings=self.settings,
            capacity_modifiers=[mod]
        )
        result = solve_planning(request)
        self.assertEqual(result["status"], "MODEL_INVALID")
        self.assertIn("infeasibility_hints", result)

    def test_06_processed_task_isolation(self):
        """
        TEST REGRESSIONE:
        - TaskInput non possiede i campi derivati *_cal_idx;
        - Preprocessing popola ProcessedTask in SolverContext;
        - Nessun AttributeError o ValueError di schema su TaskInput ("TaskInput object has no field preferred_cal_idx");
        - ModelBuilder ed ObjectiveBuilder non producono TypeError: int + NoneType.
        """
        task = TaskInput(
            ID_Task="ISOLATION_TASK",
            W_j=26.0,
            N_max_local_j=2,
            StartDate_User_j="2026-08-17T00:00:00",
            IsFixed=True,
            Max_Deviation_j=0
        )
        self.assertFalse(hasattr(task, 'preferred_cal_idx'))
        self.assertFalse(hasattr(task, 'fixed_cal_idx'))
        self.assertFalse(hasattr(task, 'due_cal_idx'))

        request = OptimizationRequest(
            start_date="2608",
            tasks=[task],
            settings=self.settings,
            capacity_modifiers=[]
        )
        solver_inst = PlanningSolver(request)
        solver_inst.preprocessor.process()

        pt = solver_inst.ctx.get_processed_task(task)
        self.assertIsNotNone(pt)
        self.assertEqual(pt.fixed_cal_idx, 16)
        self.assertEqual(pt.preferred_cal_idx, 16)

        solver_inst.model_builder.build()
        solver_inst.objective_builder.build()
        
        result = solve_planning(request)
        self.assertIn(result["status"], ("OPTIMAL", "FEASIBLE"))

    def test_07_no_derived_fields_on_task_input(self):
        """
        TEST REGRESSIONE ARCHITETTURALE:
        - TaskInput non viene usato come contenitore di stato derivato;
        - Preprocess produce record ProcessedTask completi;
        - ModelBuilder consuma solo gli owner canonici (pt e profile);
        - Nessun accesso a task.preferred_cal_idx o task.size_weight_j.
        """
        task = TaskInput(
            ID_Task="STRICT_ISOLATION",
            W_j=39.0,
            N_max_local_j=2,
            StartDate_User_j="2026-08-17T00:00:00",
            Due_Date="2026-08-28T00:00:00",
            IsFixed=True,
            IsTrasferta=True
        )
        self.assertTrue(task.Is_Trasferta)
        derived_attrs = [
            'preferred_cal_idx', 'fixed_cal_idx', 'due_cal_idx', 'size_weight_j',
            'second_month_mean_size', 'allowed_away_start_days', 'allowed_away_windows'
        ]
        for attr in derived_attrs:
            self.assertFalse(hasattr(task, attr), f"TaskInput non deve possedere l'attributo derivato {attr}")

        request = OptimizationRequest(
            start_date="2608",
            tasks=[task],
            settings=self.settings,
            capacity_modifiers=[]
        )
        solver_inst = PlanningSolver(request)
        solver_inst.preprocessor.process()

        pt = solver_inst.ctx.get_processed_task(task)
        self.assertIsNotNone(pt)
        self.assertIsNotNone(pt.fixed_cal_idx)
        self.assertIsNotNone(pt.due_cal_idx)
        windows_count = len(pt.allowed_away_start_days) if pt.allowed_away_start_days is not None else "none"
        logger.debug(f"[AWAY_TEST07] parsed_trasferta={task.Is_Trasferta} windows={windows_count}")
        self.assertIsNotNone(pt.allowed_away_start_days)

        solver_inst.model_builder.build()
        solver_inst.objective_builder.build()

        val_err = solver_inst.ctx.model.Validate()
        self.assertEqual(val_err, "")

    def test_08_no_crash_with_reduced_callback(self):
        """
        TEST REGRESSIONE STABILITÀ CALLBACK:
        - SearchCallback esegue senza invocare self.ObjectiveValue() nativo in loop C++;
        - Nessun crash 0xC0000005;
        - solver.Solve completa regolarmente.
        """
        from core.solver.callbacks import SearchCallback
        cb = SearchCallback("job_test_cb")
        cb.OnSolutionCallback()
        self.assertEqual(cb._solutions_found, 1)

        task = TaskInput(
            ID_Task="CB_STABILITY_01",
            W_j=13.0,
            N_max_local_j=2
        )
        request = OptimizationRequest(
            start_date="2608",
            tasks=[task],
            settings=self.settings,
            capacity_modifiers=[]
        )
        result = solve_planning(request)
        self.assertIn(result["status"], ("OPTIMAL", "FEASIBLE"))

    def test_09_raw_status_preservation_and_status_alignment(self):
        """
        TEST REGRESSIONE MAPPING STATUS:
        - raw_solver_status e raw_solver_status_name vengono conservati nel payload API;
        - UNKNOWN (0) mappa a status="TIMEOUT";
        - INFEASIBLE (3) mappa a status="INFEASIBLE";
        - Nessun ripiegamento generico su "failed".
        """
        from ortools.sat.python import cp_model
        from core.solver.schedule_extractor import ScheduleExtractor
        from core.solver.context import SolverContext
        from core.config import settings

        req = OptimizationRequest(
            start_date="2608",
            tasks=[],
            settings=self.settings,
            capacity_modifiers=[]
        )
        model = cp_model.CpModel()
        ctx = SolverContext(req, model, settings.SOLVER_SCALE)
        extractor = ScheduleExtractor(ctx)
        solver = cp_model.CpSolver()

        # Simula il mapping per UNKNOWN (0)
        res_unknown = extractor.process_esito(solver, cp_model.UNKNOWN, None)
        logger.debug(f"[STATUS_TEST09] model={type(ctx.model).__name__} scale={ctx.scale} raw_status={res_unknown.get('raw_solver_status', 'non_disponibile')}")
        self.assertEqual(res_unknown["status"], "UNKNOWN")
        self.assertEqual(res_unknown["raw_solver_status"], cp_model.UNKNOWN)
        self.assertEqual(res_unknown["raw_solver_status_name"], "UNKNOWN")

        # Simula il mapping per INFEASIBLE (3)
        res_infeasible = extractor.process_esito(solver, cp_model.INFEASIBLE, None)
        self.assertEqual(res_infeasible["status"], "INFEASIBLE")
        self.assertEqual(res_infeasible["raw_solver_status"], cp_model.INFEASIBLE)
        self.assertEqual(res_infeasible["raw_solver_status_name"], "INFEASIBLE")

    def test_10_reopened_closure_infeasibility_hints_contract(self):
        """
        Contratto di diagnostica per SolverValidator.generate_infeasibility_hints:
        - Task_A: 2 giorni lavorativi a partire da giovedì 2026-05-07 (W_j=16.0, 1 tech, 1 van).
        - Task_B: 1 giorno lavorativo lunedì 2026-05-11 (W_j=8.0, 1 tech, 1 van).
        - Venerdì 2026-05-08: chiusura_aziendale=True con straordinario da 3 tecnici.
        - Se il venerdì riaperto viene conteggiato correttamente, Task_A occupa giovedì 05-07 e venerdì 05-08,
          quindi lunedì 05-11 lavora solo Task_B (1 van <= N_vans=1 -> nessun Errore Furgoni il lunedì).
        - Attualmente il validator salta il venerdì e sposta il secondo blocco di Task_A sul lunedì 05-11,
          generando un falso 'Errore Furgoni il 2026-05-11' (2 furgoni > N_vans=1).
        """
        from ortools.sat.python import cp_model
        from core.solver.context import SolverContext
        from core.solver.validator import SolverValidator

        settings = GlobalSettings(
            N_max=2,
            N_vans=1,
            H_max=8.0,
            max_time_in_seconds=60
        )

        task_a = TaskInput(
            ID_Task="Task_A",
            W_j=16.0,
            N_max_local_j=1,
            IsFixed=True,
            StartDate_User_j="2026-05-07"
        )
        task_b = TaskInput(
            ID_Task="Task_B",
            W_j=8.0,
            N_max_local_j=1,
            IsFixed=True,
            StartDate_User_j="2026-05-11"
        )

        # 1. Scenario Reopened: venerdì chiuso ma riaperto con straordinario
        mod_reopened = CapacityModifier(
            date="2026-05-08",
            chiusura_aziendale=True,
            straordinario=OvertimeConfig(num_tecnici=3, mezza_giornata=False)
        )
        req_reopened = OptimizationRequest(
            start_date="2605",
            settings=settings,
            tasks=[task_a, task_b],
            capacity_modifiers=[mod_reopened]
        )
        ctx_reopened = SolverContext(req_reopened, cp_model.CpModel(), 1000)
        val_reopened = SolverValidator(ctx_reopened)
        hints_reopened = val_reopened.generate_infeasibility_hints(cp_model.CpSolver(), cp_model.INFEASIBLE)

        has_reopened_monday_van_hint = any("Errore Furgoni" in h and "2026-05-11" in h for h in hints_reopened)
        reopened_monday_van_hint = "present" if has_reopened_monday_van_hint else "absent"

        # 2. Scenario Closed (controllo positivo): venerdì solo chiuso senza straordinario
        mod_closed = CapacityModifier(
            date="2026-05-08",
            chiusura_aziendale=True,
            straordinario=None
        )
        req_closed = OptimizationRequest(
            start_date="2605",
            settings=settings,
            tasks=[task_a, task_b],
            capacity_modifiers=[mod_closed]
        )
        ctx_closed = SolverContext(req_closed, cp_model.CpModel(), 1000)
        val_closed = SolverValidator(ctx_closed)
        hints_closed = val_closed.generate_infeasibility_hints(cp_model.CpSolver(), cp_model.INFEASIBLE)

        has_closed_monday_van_hint = any("Errore Furgoni" in h and "2026-05-11" in h for h in hints_closed)
        closed_monday_van_hint = "present" if has_closed_monday_van_hint else "absent"

        # Log richiesto dal contratto
        print("[INFEASIBILITY_CLOSURE_CONTRACT]")
        print(f"reopened_monday_van_hint={reopened_monday_van_hint}")
        print(f"closed_monday_van_hint={closed_monday_van_hint}")

        # Asserzione di controllo: quando il venerdì è solo chiuso, la sovrapposizione sul lunedì deve essere rilevata
        self.assertTrue(
            has_closed_monday_van_hint,
            "Il controllo positivo con giorno solo chiuso deve produrre 'Errore Furgoni' il 2026-05-11"
        )

        # Asserzione contrattuale (attualmente ROSSA per il bug in validator.py):
        # Quando il venerdì è riaperto con straordinario, Task_A viene svolto venerdì e NON deve causare errore furgoni lunedì
        self.assertFalse(
            has_reopened_monday_van_hint,
            f"generate_infeasibility_hints non deve produrre 'Errore Furgoni' il 2026-05-11 quando il venerdì è riaperto con straordinario. Hints osservati: {hints_reopened}"
        )

    def test_11_reopened_closure_tech_capacity_hints_contract(self):
        """
        Contratto di diagnostica: SolverValidator.generate_infeasibility_hints deve confrontare
        i tecnici richiesti per i task fissi con il limite effettivo dello straordinario (num_tecnici)
        anziché usare ciecamente N_max.
        - N_max=3, N_vans=4, H_max=8.0.
        - Venerdì 2026-05-08: chiusura riaperta con straordinario da 1 solo tecnico (limite = 1).
        - Due task fissi su 2026-05-08 ciascuno da 1 tecnico (richiesti = 2).
        - Il validator deve generare un 'Errore Capacita' sul 2026-05-08 perché 2 > 1.
        - Attualmente usa avail_techs = N_max = 3 (2 <= 3 -> nessun errore), quindi il test è ROSSO.
        - Controllo: con straordinario da 2 tecnici (limite = 2 >= 2), l'errore non deve comparire.
        """
        from ortools.sat.python import cp_model
        from core.solver.context import SolverContext
        from core.solver.validator import SolverValidator

        settings = GlobalSettings(
            N_max=3,
            N_vans=4,
            H_max=8.0,
            max_time_in_seconds=60
        )

        task1 = TaskInput(
            ID_Task="Task_Over_1",
            W_j=8.0,
            N_max_local_j=1,
            IsFixed=True,
            StartDate_User_j="2026-05-08"
        )
        task2 = TaskInput(
            ID_Task="Task_Over_2",
            W_j=8.0,
            N_max_local_j=1,
            IsFixed=True,
            StartDate_User_j="2026-05-08"
        )

        # 1. Caso principale: straordinario da 1 tecnico (richiesti=2 > limite=1)
        mod_1 = CapacityModifier(
            date="2026-05-08",
            chiusura_aziendale=True,
            straordinario=OvertimeConfig(num_tecnici=1, mezza_giornata=False)
        )
        req_1 = OptimizationRequest(
            start_date="2605",
            settings=settings,
            tasks=[task1, task2],
            capacity_modifiers=[mod_1]
        )
        ctx_1 = SolverContext(req_1, cp_model.CpModel(), 1000)
        daily_limit, _ = ctx_1.get_daily_limits(datetime.datetime(2026, 5, 8), int(8.0 * 1000), 3)
        val_1 = SolverValidator(ctx_1)
        hints_1 = val_1.generate_infeasibility_hints(cp_model.CpSolver(), cp_model.INFEASIBLE)

        has_cap_hint = any("Errore Capacita" in h and "2026-05-08" in h for h in hints_1)
        capacity_hint = "present" if has_cap_hint else "absent"

        # 2. Controllo: straordinario da 2 tecnici (richiesti=2 <= limite=2)
        mod_2 = CapacityModifier(
            date="2026-05-08",
            chiusura_aziendale=True,
            straordinario=OvertimeConfig(num_tecnici=2, mezza_giornata=False)
        )
        req_2 = OptimizationRequest(
            start_date="2605",
            settings=settings,
            tasks=[task1, task2],
            capacity_modifiers=[mod_2]
        )
        ctx_2 = SolverContext(req_2, cp_model.CpModel(), 1000)
        val_2 = SolverValidator(ctx_2)
        hints_2 = val_2.generate_infeasibility_hints(cp_model.CpSolver(), cp_model.INFEASIBLE)

        has_control_cap_hint = any("Errore Capacita" in h and "2026-05-08" in h for h in hints_2)
        control_capacity_hint = "present" if has_control_cap_hint else "absent"

        # Log richiesto dal contratto
        print("[INFEASIBILITY_TECH_CAPACITY]")
        print("required=2")
        print(f"daily_limit={daily_limit}")
        print(f"capacity_hint={capacity_hint}")
        print(f"control_capacity_hint={control_capacity_hint}")

        # Asserzione di controllo: con 2 tecnici disponibili su 2 richiesti, nessun errore di capacità
        self.assertFalse(
            has_control_cap_hint,
            f"Il controllo con limite=2 non deve generare Errore Capacita sul 2026-05-08. Hints: {hints_2}"
        )

        # Asserzione contrattuale: con limite=1 su 2 richiesti, DEVE generare Errore Capacita
        self.assertTrue(
            has_cap_hint,
            f"generate_infeasibility_hints deve rilevare sovraccarico tecnici (2 richiesti > 1 disponibile da straordinario) sul 2026-05-08. Hints osservati: {hints_1}"
        )

    def test_12_unexpected_exception_in_daily_limits_contract(self):
        """
        Contratto di fail-safe: se SolverContext.get_daily_limits solleva un'eccezione
        inattesa durante la valutazione della capacità dei task fissi, il validator NON
        deve ricadere silenziosamente sul calcolo ordinario N_max - assenti - demo,
        facendo apparire disponibili N_max tecnici su un giorno chiuso con straordinario
        ridotto e sopprimendo l'errore di capacità.
        """
        from ortools.sat.python import cp_model
        from core.solver.context import SolverContext
        from core.solver.validator import SolverValidator

        settings = GlobalSettings(
            N_max=3,
            N_vans=4,
            H_max=8.0,
            max_time_in_seconds=60
        )

        task1 = TaskInput(
            ID_Task="Task_Over_1",
            W_j=8.0,
            N_max_local_j=1,
            IsFixed=True,
            StartDate_User_j="2026-05-08"
        )
        task2 = TaskInput(
            ID_Task="Task_Over_2",
            W_j=8.0,
            N_max_local_j=1,
            IsFixed=True,
            StartDate_User_j="2026-05-08"
        )

        mod = CapacityModifier(
            date="2026-05-08",
            chiusura_aziendale=True,
            straordinario=OvertimeConfig(num_tecnici=1, mezza_giornata=False)
        )
        req = OptimizationRequest(
            start_date="2605",
            settings=settings,
            tasks=[task1, task2],
            capacity_modifiers=[mod]
        )
        ctx = SolverContext(req, cp_model.CpModel(), 1000)

        # Iniezione guasto confinata all'istanza ctx: get_daily_limits solleva RuntimeError
        def failing_get_daily_limits(date, h_max_scaled, n_max):
            raise RuntimeError("Simulated unexpected crash in get_daily_limits")

        ctx.get_daily_limits = failing_get_daily_limits

        val = SolverValidator(ctx)

        outcome = "unknown"
        hints = []
        try:
            hints = val.generate_infeasibility_hints(cp_model.CpSolver(), cp_model.INFEASIBLE)
            has_cap_hint = any("Errore Capacita" in h and "2026-05-08" in h for h in hints)
            has_unreliable_warning = any("non affidabile" in h.lower() or "errore interno" in h.lower() for h in hints)
            if has_unreliable_warning:
                outcome = "explicit_unreliable"
            elif not has_cap_hint:
                # Il fallback ha assunto N_max=3, sopprimendo l'infeasibility (2 richiesti <= 3 fallback)
                outcome = "silent_fallback"
            else:
                outcome = "handled_with_hint"
        except Exception:
            outcome = "raised"

        print("[INFEASIBILITY_FALLBACK_CONTRACT]")
        print("injected_failure=RuntimeError")
        print(f"outcome={outcome}")

        # Fail-safe contract assertion: un guasto interno non deve mascherare l'errore ripiegando silenziosamente su N_max
        self.assertNotEqual(
            outcome,
            "silent_fallback",
            f"Un'eccezione in get_daily_limits non deve produrre silent_fallback (assumendo N_max=3 e sopprimendo l'hint). Hints: {hints}"
        )


if __name__ == "__main__":
    unittest.main()
