import ast
import os
import re

def get_node_source(node):
    if isinstance(node, ast.Name):
        return node.id
    elif isinstance(node, ast.Attribute):
        return f"{get_node_source(node.value)}.{node.attr}"
    elif isinstance(node, ast.Subscript):
        return f"{get_node_source(node.value)}[...]"
    elif isinstance(node, ast.Constant):
        return str(node.value)
    return ""

def audit_builders():
    # STEP 0: Find files
    files = {
        "ModelBuilder": "backend/core/solver/model_builder.py",
        "ObjectiveBuilder": "backend/core/solver/objective_builder.py",
        "SolverContext": "backend/core/solver/context.py"
    }
    
    for cls_name, filepath in files.items():
        if os.path.exists(filepath):
            print(f"[FOUND] {cls_name} -> {filepath}")
        else:
            # Tenta di cercarli ricorsivamente
            found = False
            for root, dirs, filenames in os.walk("backend"):
                for f in filenames:
                    if f.endswith(".py"):
                        p = os.path.join(root, f)
                        with open(p, "r", encoding="utf-8") as file:
                            content = file.read()
                            if f"class {cls_name}" in content:
                                files[cls_name] = p
                                print(f"[FOUND] {cls_name} -> {p}")
                                found = True
                                break
                if found:
                    break

    # STEP 1: Find model alias in SolverContext
    ctx_path = files["SolverContext"]
    model_alias = "self.model"
    with open(ctx_path, "r", encoding="utf-8") as f:
        ctx_code = f.read()
    ctx_tree = ast.parse(ctx_code)
    for node in ast.walk(ctx_tree):
        if isinstance(node, ast.Assign):
            for target in node.targets:
                src = get_node_source(target)
                if "model" in src and isinstance(node.value, ast.Name) and node.value.id == "model":
                    model_alias = src
                    break
    print(f"[CTX] model alias: {model_alias}")

    # STEP 2: Audit ModelBuilder
    mb_path = files["ModelBuilder"]
    with open(mb_path, "r", encoding="utf-8") as f:
        mb_code = f.read()
    mb_tree = ast.parse(mb_code)
    
    # Rilevamento dichiarazioni in ModelBuilder
    declared_vars = {} # var_name -> type
    class DeclaredFinder(ast.NodeVisitor):
        def visit_Assign(self, node):
            if isinstance(node.value, ast.Call):
                func = node.value.func
                if isinstance(func, ast.Attribute) and func.attr in ["NewBoolVar", "NewIntVar", "NewOptionalIntervalVar", "NewIntervalVar"]:
                    for target in node.targets:
                        name = get_node_source(target)
                        if name:
                            declared_vars[name] = func.attr
            self.generic_visit(node)
            
    DeclaredFinder().visit(mb_tree)
    
    # Rilevamento usi in ModelBuilder e ObjectiveBuilder
    used_vars = set()
    
    class UsageFinder(ast.NodeVisitor):
        def __init__(self):
            self.in_use_ctx = False
            
        def visit_Call(self, node):
            func = node.func
            func_name = ""
            if isinstance(func, ast.Attribute):
                func_name = func.attr
            elif isinstance(func, ast.Name):
                func_name = func.id
                
            is_use_context = func_name in [
                "Add", "AddCumulative", "AddElement", "AddNoOverlap", "Minimize", "Maximize"
            ]
            
            old = self.in_use_ctx
            if is_use_context:
                self.in_use_ctx = True
                for arg in node.args:
                    self.extract_vars(arg)
                for kw in node.keywords:
                    self.extract_vars(kw.value)
                    
            self.generic_visit(node)
            self.in_use_ctx = old
            
        def extract_vars(self, node):
            if isinstance(node, ast.Name):
                used_vars.add(node.id)
            elif isinstance(node, ast.Attribute):
                src = get_node_source(node)
                if src:
                    used_vars.add(src)
                    # Aggiunge anche l'ultimo frammento per i riferimenti a self.ctx.xxx
                    parts = src.split(".")
                    used_vars.add(parts[-1])
            elif isinstance(node, ast.BinOp):
                self.extract_vars(node.left)
                self.extract_vars(node.right)
            elif isinstance(node, ast.UnaryOp):
                self.extract_vars(node.operand)
            elif isinstance(node, ast.Compare):
                self.extract_vars(node.left)
                for comp in node.comparators:
                    self.extract_vars(comp)
            elif isinstance(node, ast.Call):
                for arg in node.args:
                    self.extract_vars(arg)
                for kw in node.keywords:
                    self.extract_vars(kw.value)

    UsageFinder().visit(mb_tree)
    
    # Carica ed analizza usi anche in ObjectiveBuilder
    ob_path = files["ObjectiveBuilder"]
    with open(ob_path, "r", encoding="utf-8") as f:
        ob_code = f.read()
    ob_tree = ast.parse(ob_code)
    UsageFinder().visit(ob_tree)
    
    # Stampa dichiarate
    for var, vtype in sorted(declared_vars.items()):
        # Vediamo se la variabile o parte di essa è usata
        # Esempio: self.ctx.start_A_vars viene popolata e poi usata in ObjectiveBuilder o Add()
        # Per un check accurato, puliamo i prefissi (self. o self.ctx. o self.ctx.model.)
        clean_name = var.split(".")[-1]
        is_used = clean_name in used_vars or var in used_vars or any(clean_name in u for u in used_vars)
        status = "usata" if is_used else "NON USATA"
        print(f"[DECLARED] {var} ({vtype}) -> usata in: {status}")

    # STEP 3: Audit ObjectiveBuilder
    # Troviamo i termini aggiunti a Maximize/Minimize o memorizzati in obj_components
    obj_terms = []
    
    class ObjTermFinder(ast.NodeVisitor):
        def visit_Call(self, node):
            func = node.func
            func_name = ""
            if isinstance(func, ast.Attribute):
                func_name = func.attr
            elif isinstance(func, ast.Name):
                func_name = func.id
                
            if func_name in ["Minimize", "Maximize"]:
                # Esaminiamo gli argomenti passati
                for arg in node.args:
                    self.extract_term(arg)
            self.generic_visit(node)
            
        def extract_term(self, node):
            src = get_node_source(node)
            if src:
                # Cerca se corrisponde a una variabile del modello o è hardcoded
                obj_terms.append(src)
            elif isinstance(node, ast.BinOp):
                self.extract_term(node.left)
                self.extract_term(node.right)
            elif isinstance(node, ast.Call):
                for arg in node.args:
                    self.extract_term(arg)

    ObjTermFinder().visit(ob_tree)
    
    # Elenchiamo i coefficienti/pesi ricavati da self.weights o hardcoded
    # Per semplicità, scansioniamo le moltiplicazioni in objective_builder.py
    class WeightFinder(ast.NodeVisitor):
        def visit_BinOp(self, node):
            if isinstance(node.op, ast.Mult):
                left_src = get_node_source(node.left)
                right_src = get_node_source(node.right)
                if left_src or right_src:
                    desc = f"{left_src} * {right_src}"
                    var_name = "sconosciuto"
                    val = "hardcoded/dinamico"
                    if "weight" in left_src or "self.weights" in left_src:
                        val = left_src
                        var_name = right_src
                    elif "weight" in right_src or "self.weights" in right_src:
                        val = right_src
                        var_name = left_src
                    print(f"[OBJ_TERM] {desc} -> variabile: {var_name} | peso: {val}")
            self.generic_visit(node)
            
    WeightFinder().visit(ob_tree)

    # STEP 4: Cross-check (Orphans & Ghosts)
    orphans = []
    for var in declared_vars:
        clean_name = var.split(".")[-1]
        is_used = clean_name in used_vars or var in used_vars or any(clean_name in u for u in used_vars)
        if not is_used:
            orphans.append(var)
            print(f"[ORPHAN_VAR] {var}")
            
    ghosts = []
    # Riferimenti usati ma non dichiarati
    # (Un ghost è un riferimento a una variabile del modello che non è stata dichiarata in ModelBuilder)
    # Rileviamo riferimenti a self.ctx.xxx in ObjectiveBuilder
    class ObCtxRefFinder(ast.NodeVisitor):
        def visit_Attribute(self, node):
            src = get_node_source(node)
            if src.startswith("self.ctx.") and not src.startswith("self.ctx.model"):
                # Controlla se la variabile è tra quelle dichiarate in ModelBuilder
                clean_ref = src.split(".")[-1]
                declared_clean = [d.split(".")[-1] for d in declared_vars]
                if clean_ref not in declared_clean and clean_ref not in ["request", "start_date", "horizon_days", "workable_days", "scale", "fence_day_index", "pre_fence_schedule"]:
                    ghosts.append(src)
                    print(f"[GHOST_REF] {src}")
            self.generic_visit(node)
            
    ObCtxRefFinder().visit(ob_tree)

    print(f"[AUDIT] Total declared: {len(declared_vars)} | Total used: {len(used_vars)} | Orphans: {len(orphans)} | Ghosts: {len(set(ghosts))}")

if __name__ == "__main__":
    audit_builders()
