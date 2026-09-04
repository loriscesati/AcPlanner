from ortools.sat.python import cp_model
import time

class CB(cp_model.CpSolverSolutionCallback):
    def __init__(self):
        super().__init__()
        self.start = time.time()
        self.n = 0

    def OnSolutionCallback(self):
        self.n += 1
        print(f"solution={self.n} t={time.time()-self.start:.2f}s", flush=True)

model = cp_model.CpModel()
vars = [model.NewBoolVar(f"x{i}") for i in range(200)]
model.Add(sum(vars) >= 50)
model.Maximize(sum((i + 1) * v for i, v in enumerate(vars)))

solver = cp_model.CpSolver()
solver.parameters.max_time_in_seconds = 5.0
cb = CB()
status = solver.Solve(model, cb)

print("status_code =", status)
print("status_name =", solver.StatusName(status))
print("done")