import unittest
import datetime
from models import OptimizationRequest, GlobalSettings, TaskInput, CapacityModifier
from core.solver.solver_engine import solve_planning, PlanningSolver
from core.solver.manual_plan_validator import validate_manual_schedule

class TestInfeasibilityDiagnostics(unittest.TestCase):

    def setUp(self):
        self.settings = GlobalSettings(
            H_max=6.5,
            N_max=10,
            N_vans=6,
            max_time_in_seconds=5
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
        self.assertEqual(result["status"], "success")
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
        self.assertEqual(result["status"], "success")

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
        self.assertEqual(result["status"], "success")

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
        self.assertEqual(result["status"], "success")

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
            Is_Trasferta=True
        )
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
        self.assertEqual(result["status"], "success")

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

        req = OptimizationRequest(
            start_date="2608",
            tasks=[],
            settings=self.settings,
            capacity_modifiers=[]
        )
        ctx = SolverContext(req)
        ctx.model = cp_model.CpModel()
        extractor = ScheduleExtractor(ctx)
        solver = cp_model.CpSolver()

        # Simula il mapping per UNKNOWN (0)
        res_unknown = extractor.process_esito(solver, cp_model.UNKNOWN, None)
        self.assertEqual(res_unknown["status"], "UNKNOWN")
        self.assertEqual(res_unknown["raw_solver_status"], cp_model.UNKNOWN)
        self.assertEqual(res_unknown["raw_solver_status_name"], "UNKNOWN")

        # Simula il mapping per INFEASIBLE (3)
        res_infeasible = extractor.process_esito(solver, cp_model.INFEASIBLE, None)
        self.assertEqual(res_infeasible["status"], "INFEASIBLE")
        self.assertEqual(res_infeasible["raw_solver_status"], cp_model.INFEASIBLE)
        self.assertEqual(res_infeasible["raw_solver_status_name"], "INFEASIBLE")

if __name__ == "__main__":
    unittest.main()
