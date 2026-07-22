import ast
import re

def get_node_source(node):
    """Restituisce una rappresentazione testuale del nodo AST per scopi di logging/display."""
    if isinstance(node, ast.Name):
        return node.id
    elif isinstance(node, ast.Attribute):
        return f"{get_node_source(node.value)}.{node.attr}"
    elif isinstance(node, ast.Subscript):
        return f"{get_node_source(node.value)}[...]"
    return ""

def audit_solver():
    filepath = "backend/solver.py"
    print("[AUDIT] Parsing solver.py...")
    
    with open(filepath, "r", encoding="utf-8") as f:
        code = f.read()
    
    tree = ast.parse(code)
    
    # 1. Rilevamento dinamico dell'alias di CpModel
    detected_aliases = set()
    
    class ModelAliasDetector(ast.NodeVisitor):
        def visit_Assign(self, node):
            # Cerca X = CpModel() o X = cp_model.CpModel()
            is_cp_model_init = False
            if isinstance(node.value, ast.Call):
                func = node.value.func
                if isinstance(func, ast.Name) and func.id == "CpModel":
                    is_cp_model_init = True
                elif isinstance(func, ast.Attribute) and isinstance(func.value, ast.Name) and func.value.id == "cp_model" and func.attr == "CpModel":
                    is_cp_model_init = True
            
            if is_cp_model_init:
                for target in node.targets:
                    src = get_node_source(target)
                    if src:
                        detected_aliases.add(src)
            self.generic_visit(node)
            
        def visit_Call(self, node):
            # Se CpModel() è passato a SolverContext(..., CpModel(), ...), cerchiamo l'oggetto di destinazione (es. self.ctx)
            if isinstance(node.func, ast.Name) and node.func.id == "SolverContext":
                # Troviamo se fa parte di un'assegnazione
                parent = getattr(node, "parent_assign", None)
                # Troviamo gli argomenti che contengono CpModel()
                for arg in node.args:
                    if isinstance(arg, ast.Call):
                        arg_func = arg.func
                        if (isinstance(arg_func, ast.Name) and arg_func.id == "CpModel") or \
                           (isinstance(arg_func, ast.Attribute) and isinstance(arg_func.value, ast.Name) and arg_func.value.id == "cp_model" and arg_func.attr == "CpModel"):
                            # Allora la classe SolverContext riceve il modello. 
                            # Se l'assegnazione è self.ctx = SolverContext(...), allora self.ctx.model è l'alias del modello
                            pass
            self.generic_visit(node)

    # Dobbiamo associare a ogni nodo il suo parent per poter tracciare l'assegnazione del SolverContext
    for parent in ast.walk(tree):
        for child in ast.iter_child_nodes(parent):
            if isinstance(parent, ast.Assign):
                child.parent_assign = parent
                
    detector = ModelAliasDetector()
    detector.visit(tree)
    
    # Se non viene trovato un alias tramite assegnazione diretta, cerchiamo riferimenti come self.ctx.model o simili nel file
    if not detected_aliases:
        # Scansioniamo il codice per usi comuni di model, self.model, self.ctx.model
        class FallbackDetector(ast.NodeVisitor):
            def visit_Attribute(self, node):
                src = get_node_source(node)
                if src.endswith(".model") or src.endswith(".model_var"):
                    detected_aliases.add(src)
                self.generic_visit(node)
            def visit_Name(self, node):
                if node.id == "model":
                    detected_aliases.add("model")
                self.generic_visit(node)
                
        FallbackDetector().visit(tree)

    # Alias finale
    model_alias = sorted(list(detected_aliases))[0] if detected_aliases else "self.ctx.model"
    print(f"[AUDIT] CpModel alias detected: {model_alias}")
    
    # 2 & 3. Cerca dichiarazioni ed usi usando l'alias rilevato
    class CPSatVisitor(ast.NodeVisitor):
        def __init__(self, alias):
            self.alias = alias
            self.declared = {}  # var_name -> func_name
            self.used = set()
            self.all_refs = set()
            self.in_add_or_obj = False
            self.payload_keys_read = set()
            
        def visit_Assign(self, node):
            # Cerca dichiarazioni: var = alias.New*
            if isinstance(node.value, ast.Call):
                func = node.value.func
                if isinstance(func, ast.Attribute):
                    obj_src = get_node_source(func.value)
                    if obj_src == self.alias or obj_src.endswith(".model") or obj_src == "model":
                        if func.attr in ["NewBoolVar", "NewIntVar", "NewOptionalIntervalVar", "NewIntervalVar"]:
                            for target in node.targets:
                                name = get_node_source(target)
                                if name:
                                    self.declared[name] = func.attr
            self.generic_visit(node)
            
        def visit_Call(self, node):
            func = node.func
            if isinstance(func, ast.Attribute):
                obj_src = get_node_source(func.value)
                if obj_src == self.alias or obj_src.endswith(".model") or obj_src == "model":
                    if func.attr in ["Add", "AddCumulative", "AddElement", "AddNoOverlap", "Minimize", "Maximize"]:
                        self.in_add_or_obj = True
                        for arg in node.args:
                            self.extract_vars(arg)
                        for kw in node.keywords:
                            self.extract_vars(kw.value)
                        self.in_add_or_obj = False
                        
            # Cerca anche accessi a payload keys (es. task.Qualcosa o settings.Qualcosa)
            if isinstance(func, ast.Attribute) and func.attr == "get" and len(node.args) > 0:
                if isinstance(node.args[0], ast.Constant) and isinstance(node.args[0].value, str):
                    self.payload_keys_read.add(node.args[0].value)
                    
            self.generic_visit(node)
            
        def extract_vars(self, node):
            if isinstance(node, ast.Name):
                self.used.add(node.id)
            elif isinstance(node, ast.Attribute):
                src = get_node_source(node)
                if src:
                    self.used.add(src)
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
            # Altri nodi possono essere scansionati ricorsivamente se necessario
            
        def visit_Attribute(self, node):
            src = get_node_source(node)
            if "task." in src or "settings." in src or "request." in src:
                parts = src.split(".")
                for i, p in enumerate(parts):
                    if p in ["task", "settings", "request"] and i + 1 < len(parts):
                        self.payload_keys_read.add(parts[i+1])
            self.generic_visit(node)

    visitor = CPSatVisitor(model_alias)
    visitor.visit(tree)
    
    # 3. Analisi dei commenti
    deprecated_comments = []
    lines = code.splitlines()
    patterns = [r"#\s*OLD", r"#\s*DEPRECATED", r"#\s*TODO\s+remove", r"#\s*legacy", r"#\s*unused"]
    regex = re.compile("|".join(patterns), re.IGNORECASE)
    
    for idx, line in enumerate(lines):
        if regex.search(line):
            deprecated_comments.append(f"Linea {idx+1}: {line.strip()}")
            
    in_block = False
    block_start = 0
    for idx, line in enumerate(lines):
        is_comment = line.strip().startswith("#")
        if is_comment:
            if not in_block:
                in_block = True
                block_start = idx
        else:
            if in_block:
                in_block = False
                block_len = idx - block_start
                if block_len > 5:
                    deprecated_comments.append(f"Blocco commenti linee {block_start+1}-{idx} ({block_len} righe)")
    if in_block:
        block_len = len(lines) - block_start
        if block_len > 5:
            deprecated_comments.append(f"Blocco commenti linee {block_start+1}-{len(lines)} ({block_len} righe)")

    # 4. Payload keys read but not linked
    unused_payload_keys = []
    for key in sorted(visitor.payload_keys_read):
        if key not in visitor.used and key not in ["tasks", "settings", "start_date"]:
            unused_payload_keys.append(key)

    # Output del Report
    print(f"[AUDIT] Declared vars: {len(visitor.declared)}")
    print(f"[AUDIT] Used vars: {len(visitor.used)}")
    
    print("\n[UNUSED_VARS]")
    unused_vars = [var for var in visitor.declared if var not in visitor.used]
    if unused_vars:
        for var in sorted(unused_vars):
            print(f"- {var} ({visitor.declared[var]})")
    else:
        print("Nessuna variabile dichiarata inutilizzata.")
        
    print("\n[UNDECLARED_REFS]")
    candidate_refs = [ref for ref in visitor.used if ref not in visitor.declared and not ref.startswith("_") and ref[0].islower()]
    ignored_refs = ["append", "sort", "Value", "ObjectiveValue", "WallTime", "Solve", "parameters", "update_job", "get", "get_daily_limits", "get_work_profile", "get_cap_tecnici", "split"]
    undeclared = [ref for ref in candidate_refs if ref not in ignored_refs]
    if undeclared:
        for ref in sorted(set(undeclared)):
            print(f"- {ref}")
    else:
        print("Nessun riferimento a variabili CP-SAT non dichiarate rilevato localmente.")
        
    print("\n[DEPRECATED_COMMENTS]")
    if deprecated_comments:
        for comm in deprecated_comments:
            print(f"- {comm}")
    else:
        print("Nessun commento legacy o blocco commentato lungo trovato.")
        
    print("\n[UNUSED_PAYLOAD_KEYS]")
    if unused_payload_keys:
        for key in sorted(set(unused_payload_keys)):
            print(f"- {key}")
    else:
        print("Nessuna chiave di payload inutilizzata.")
        
    print("\n[AUDIT] Done.")

if __name__ == "__main__":
    audit_solver()
