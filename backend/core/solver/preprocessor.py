import datetime
import math
from typing import Optional, NamedTuple
from core.logger import get_logger
from core.solver.context import SolverContext
from models import TaskInput

class TaskWorkProfileV2(NamedTuple):
    days_pieni: int
    has_residuo: bool
    tecnici_residuo: int
    days_residuo: int = 1

logger = get_logger('PREPROCESS')

def extract_split_info(task_id: str):
    suffixes_a = ['_A', ' _A', ' [1/2]', '[1/2]']
    suffixes_b = ['_B', ' _B', ' [2/2]', '[2/2]']
    for s in suffixes_a:
        if task_id.endswith(s):
            return task_id[:-len(s)].strip(), 'A'
    for s in suffixes_b:
        if task_id.endswith(s):
            return task_id[:-len(s)].strip(), 'B'
    return None

class Preprocessor:
    """
    Gestisce la preparazione dei dati, il pruning dell'orizzonte (Time Fence)
    e il calcolo deterministico dei blocchi compatti per il modello V2.
    """
    def __init__(self, ctx: SolverContext):
        self.ctx = ctx

    def process(self):
        """Esegue tutti i passaggi di pre-processing in ordine."""
        total_raw_tasks = len(self.ctx.request.tasks)
        
        # Filtraggio cantieri in Stand-by (Pausa ⏸️ - Opzione A)
        standby_count = sum(1 for t in self.ctx.request.tasks if getattr(t, 'Is_Standby', False))
        if standby_count > 0:
            logger.info(f"[PREPROCESS] Esclusi {standby_count} cantieri in Stand-by (Pausa) dal calcolo del solutore.")
            self.ctx.request.tasks = [t for t in self.ctx.request.tasks if not getattr(t, 'Is_Standby', False)]
        
        total_tasks_in = len(self.ctx.request.tasks)
        
        # Rilevamento degli split manuali
        for task in self.ctx.request.tasks:
            info = extract_split_info(task.ID_Task)
            if info:
                logger.debug(f"[PREPROCESS] PREPROCESSOR_MANUAL_SPLIT_DETECTED task_id={task.ID_Task}")
                
        self._calculate_horizon()
        self._calculate_day_indices()
        self._normalize_fixed_starts()
        self._apply_time_fence_and_pruning()
        
        # Calcolo deterministico dei blocchi compatti per la V2 (senza turni orari frazionati)
        h_max = self.ctx.request.settings.H_max
        profiles = {}
        
        for i, task in enumerate(self.ctx.request.tasks):
            # Se è necessario modificare attributi derivati dal custom_vector, effettuiamo un deepcopy per non mutare il task originale (SSOT)
            if task.custom_vector is not None:
                valid_vector = [x for x in task.custom_vector if x > 0]
                if valid_vector:
                    import copy
                    task = copy.deepcopy(task)
                    task.N_max_local_j = max(valid_vector)
                    task.W_j = sum(valid_vector) * h_max
                    self.ctx.request.tasks[i] = task
            
            n_max_local_j = task.get_cap_tecnici(h_max)
            if n_max_local_j <= 0:
                n_max_local_j = 2

            days_pieni = int(task.W_j // (n_max_local_j * h_max))
            ore_residue = task.W_j % (n_max_local_j * h_max)
            
            if ore_residue > 1e-5:
                has_residuo = True
                calculated_tecnici = int(math.ceil(ore_residue / h_max))
                if n_max_local_j >= 4:
                    tecnici_residuo = max(3, calculated_tecnici)
                else:
                    tecnici_residuo = n_max_local_j
                days_residuo = 1
            else:
                has_residuo = False
                tecnici_residuo = 0
                days_residuo = 0
                
            profiles[task.ID_Task] = TaskWorkProfileV2(
                days_pieni=days_pieni,
                has_residuo=has_residuo,
                tecnici_residuo=tecnici_residuo,
                days_residuo=days_residuo
            )
            
            # Calcolo taglia (crew size sum / man-days)
            if task.custom_vector is not None:
                valid_vector = [x for x in task.custom_vector if x > 0]
                vector = valid_vector if valid_vector else [1]
            else:
                vector = [n_max_local_j] * days_pieni
                if has_residuo:
                    vector.append(tecnici_residuo)
                if not vector:
                    vector = [n_max_local_j]
            task.size_weight_j = float(sum(vector))
            
        self.ctx.task_profiles_v2 = profiles

        for task in self.ctx.request.tasks:
            profile = profiles[task.ID_Task]
            if profile.days_pieni == 0:
                assert profile.has_residuo == True, (
                    f"Task {task.ID_Task} ha days_pieni=0 "
                    f"ma has_residuo=False: impossibile pianificare"
                )
                cap_tecnici = task.get_cap_tecnici(h_max)
                logger.debug(f"[PREPROCESS] RESIDUO_ONLY task={task.ID_Task} "
                       f"hours={task.W_j} cap={cap_tecnici}")

        for task in self.ctx.request.tasks:
            due_day = self._get_due_day_offset(task)
            if due_day is not None:
                if due_day < 0:
                    task.due_cal_idx = 0
                    task.Local_Priority_Boost = 10.0
                    logger.debug(
                        f"[DUE-DATE-CLAMP] task={task.ID_Task} originalDueDate={task.Due_Date} "
                        f"clampedDueDay=0 boostedPriority=10.0"
                    )
                else:
                    task.due_cal_idx = due_day
            else:
                task.due_cal_idx = None
            
            fixed_day = self._get_fixed_day_offset(task)
            if fixed_day is not None and fixed_day == 0 and task.Local_Priority_Boost == 10.0:
                logger.debug(f"[PREPROCESS] Task {task.ID_Task} ha data fissa nel passato ({task.StartDate_User_j}). Priorità impostata al massimo (10.0).")
        from core.solver.debug_reporter import report_preprocess_autosplit, report_second_month_mean

        total_tasks_out = len(self.ctx.request.tasks)
        
        # Log diagnostico via debug_reporter
        report_preprocess_autosplit(total_tasks_in, total_tasks_out)
        
        # Sanity check obbligatorio
        assert total_tasks_out == total_tasks_in, f"Il numero di task in uscita ({total_tasks_out}) deve coincidere esattamente con quello in ingresso ({total_tasks_in}) poiche l'autosplit è disabilitato."

        # Calcolo valore medio mensile del secondo mese (per task residui)
        import calendar
        first_month_days = calendar.monthrange(self.ctx.start_date.year, self.ctx.start_date.month)[1]
        
        residual_tasks = []
        for task in self.ctx.request.tasks:
            is_second_month = False
            if task.ID_Task.endswith('_B'):
                is_second_month = True
            elif task.fixed_cal_idx is not None and task.fixed_cal_idx >= first_month_days:
                is_second_month = True
            elif task.due_cal_idx is not None and task.due_cal_idx >= first_month_days:
                is_second_month = True
                
            if is_second_month:
                residual_tasks.append(task)
                
        if residual_tasks:
            mean_size = sum(t.size_weight_j for t in residual_tasks) / len(residual_tasks)
        else:
            mean_size = 0.0
            
        self.ctx.second_month_mean_size = mean_size
        for task in self.ctx.request.tasks:
            task.second_month_mean_size = mean_size
        task_ids_str = ",".join(t.ID_Task for t in residual_tasks)
        report_second_month_mean(len(residual_tasks), mean_size, task_ids_str)

        # Gestione cantieri in trasferta (warning + straordinario automatico)
        self._process_trasferta_tasks()

    def _process_trasferta_tasks(self):
        """
        Gestisce i cantieri con flag Is_Trasferta=True:
        1. Calcola la durata in giorni lavorativi del cantiere.
        2. Avvisa se > 5 giorni.
        3. Se esattamente 6 giorni, tenta di inserire uno straordinario automatico
           (mezza giornata se possibile) per il sesto giorno nel caso cada su un
           sabato/domenica non ancora coperto da straordinario.
        4. Ricalcola workable_days dopo eventuali straordinari inseriti.
        """
        h_max = self.ctx.request.settings.H_max
        profiles = self.ctx.task_profiles_v2

        straordinario_inserted = False

        for task in self.ctx.request.tasks:
            if not task.Is_Trasferta:
                continue

            profile = profiles.get(task.ID_Task)
            if profile is None:
                continue

            total_days = profile.days_pieni + (1 if profile.has_residuo else 0)

            if total_days > 5:
                logger.warning(
                    f"[PREPROCESS] TRASFERTA_DURATION_WARNING task={task.ID_Task} "
                    f"total_days={total_days} > 5. Verificare la fattibilità senza interruzioni."
                )
                print(
                    f"[PREPROCESS] TRASFERTA_DURATION_WARNING task={task.ID_Task} "
                    f"total_days={total_days} giorni lavorativi. Potrebbe essere difficile "
                    f"completarlo senza interruzioni in un unico blocco."
                )

            if total_days == 6:
                # Cerca il sesto giorno lavorativo disponibile a partire dall'inizio del mese
                # e controlla se cade su un sabato/domenica senza straordinario attivo.
                # Prendiamo i primi 6 workable days come contesto di riferimento.
                workable = self.ctx.workable_days
                if len(workable) >= 6:
                    # Il sesto giorno lavorativo (indice 5)
                    sixth_day_offset = workable[5]
                    sixth_date = self.ctx.start_date + datetime.timedelta(days=sixth_day_offset)
                    date_str = sixth_date.strftime("%Y-%m-%d")

                    existing_mod = self.ctx.capacity_modifiers.get(date_str)

                    # Controlla se non è già presente uno straordinario e non è chiusura aziendale
                    already_has_overtime = existing_mod is not None and existing_mod.straordinario is not None
                    is_closed = existing_mod is not None and existing_mod.chiusura_aziendale

                    # Inserisci straordinario solo su sabato/domenica naturali
                    is_weekend = sixth_date.weekday() >= 5

                    if is_weekend and not already_has_overtime and not is_closed:
                        from models import OvertimeConfig, CapacityModifier
                        # Prova mezza giornata prima
                        half_h = h_max / 2.0
                        cap_tecnici = task.get_cap_tecnici(h_max)
                        ore_residuo = task.W_j % (cap_tecnici * h_max) if cap_tecnici > 0 else 0
                        mezza_giornata = ore_residuo <= half_h * cap_tecnici

                        overtime_cfg = OvertimeConfig(
                            num_tecnici=cap_tecnici,
                            mezza_giornata=mezza_giornata
                        )
                        if existing_mod is not None:
                            # Aggiorna il modifier esistente aggiungendo straordinario
                            self.ctx.capacity_modifiers[date_str] = CapacityModifier(
                                date=date_str,
                                tecnico_indisponibile=existing_mod.tecnico_indisponibile,
                                chiusura_aziendale=existing_mod.chiusura_aziendale,
                                meccanico=existing_mod.meccanico,
                                demo=existing_mod.demo,
                                straordinario=overtime_cfg
                            )
                        else:
                            self.ctx.capacity_modifiers[date_str] = CapacityModifier(
                                date=date_str,
                                straordinario=overtime_cfg
                            )

                        tipo = "mezza giornata" if mezza_giornata else "giornata intera"
                        logger.info(
                            f"[PREPROCESS] TRASFERTA_OVERTIME_AUTO task={task.ID_Task} "
                            f"date={date_str} tipo={tipo} tecnici={cap_tecnici}"
                        )
                        print(
                            f"[PREPROCESS] TRASFERTA_OVERTIME_AUTO task={task.ID_Task}: "
                            f"straordinario automatico ({tipo}) inserito per {date_str}."
                        )
                        straordinario_inserted = True

        # Ricalcola workable_days se sono stati inseriti nuovi straordinari
        if straordinario_inserted:
            self._calculate_day_indices()
            logger.info("[PREPROCESS] Ricalcolo workable_days dopo straordinari trasferta.")

        self._compute_trasferta_windows()

    def _compute_trasferta_windows(self):
        """
        Precalcola le finestre temporali ammissibili di inizio/fine per ciascun task trasferta.
        """
        h_max = self.ctx.request.settings.H_max
        start_date = self.ctx.start_date
        horizon_days = self.ctx.horizon_days
        workable_set = self.ctx.workable_days_set

        for task in self.ctx.request.tasks:
            if not getattr(task, 'Is_Trasferta', False):
                continue
            
            profile = task.get_work_profile(h_max)
            req_days = profile.days_pieni + (1 if profile.has_residuo else 0)
            
            allowed_starts = []
            allowed_windows = []
            all_blocking = set()
            
            for s in range(horizon_days - req_days + 1):
                window_range = list(range(s, s + req_days))
                non_workable_in_window = [d for d in window_range if d not in workable_set]
                
                win_start_dt = start_date + datetime.timedelta(days=s)
                win_end_dt = start_date + datetime.timedelta(days=s + req_days - 1)
                candidate_str = f"{win_start_dt.strftime('%Y-%m-%d')}..{win_end_dt.strftime('%Y-%m-%d')}"
                
                is_valid = len(non_workable_in_window) == 0
                blocked_by_dates = []
                for d in non_workable_in_window:
                    blocked_date_str = (start_date + datetime.timedelta(days=d)).strftime('%Y-%m-%d')
                    blocked_by_dates.append(blocked_date_str)
                    all_blocking.add(blocked_date_str)
                
                print(f"[AWAY-WINDOWS] task={task.ID_Task} candidate={candidate_str} valid={str(is_valid).lower()} blocked_by={blocked_by_dates}", flush=True)
                
                if is_valid:
                    allowed_starts.append(s)
                    allowed_windows.append(candidate_str)
            
            print(f"[AWAY-WINDOWS] task={task.ID_Task} required_days={req_days} allowed_starts={allowed_starts}", flush=True)
            print(f"[AWAY-WINDOWS] task={task.ID_Task} final_windows={len(allowed_windows)}", flush=True)
            
            # Save to task attributes
            task.required_consecutive_workable_days = req_days
            task.allowed_away_start_days = allowed_starts
            task.allowed_away_windows = allowed_windows
            task.away_blocking_days_summary = sorted(list(all_blocking))


    def _calculate_horizon(self):
        # YYMM -> Month start
        yy = int(self.ctx.request.start_date[:2])
        mm = int(self.ctx.request.start_date[2:])
        self.ctx.start_date = datetime.datetime(2000 + yy, mm, 1)
        
        # Calcoliamo la fine del mese successivo (due mesi completi dall'inizio)
        year = self.ctx.start_date.year
        month = self.ctx.start_date.month
        
        end_month = month + 2
        end_year = year
        if end_month > 12:
            end_month -= 12
            end_year += 1
            
        end_date = datetime.datetime(end_year, end_month, 1)
        self.ctx.horizon_days = (end_date - self.ctx.start_date).days

    def _calculate_day_indices(self):
        h_max_scaled = int(self.ctx.request.settings.H_max * self.ctx.scale)
        n_max = self.ctx.request.settings.N_max
        
        workable = []
        bdays = []
        for d in range(self.ctx.horizon_days):
            curr_date = self.ctx.start_date + datetime.timedelta(days=d)
            date_str = curr_date.strftime("%Y-%m-%d")
            
            n_lim, _ = self.ctx.get_daily_limits(curr_date, h_max_scaled, n_max)
            if n_lim > 0:
                workable.append(d)
                
            mod = self.ctx.capacity_modifiers.get(date_str)
            if mod and mod.chiusura_aziendale:
                continue
            if mod and mod.straordinario:
                bdays.append(d)
                continue
            if curr_date.weekday() < 5:
                bdays.append(d)
                
        self.ctx.workable_days = workable
        self.ctx.workable_days_set = set(workable)
        self.ctx.business_days = bdays

    def _apply_time_fence_and_pruning(self):
        if not self.ctx.request.settings.Time_Fence:
            return

        try:
            tf_dt = datetime.datetime.fromisoformat(self.ctx.request.settings.Time_Fence.split('T')[0])
            self.ctx.fence_day_index = max(0, (tf_dt - self.ctx.start_date).days)
        except Exception as e:
            logger.warning(f"Errore parsing Time Fence: {e}")
            return

        if self.ctx.fence_day_index == 0:
            return

        logger.info(f"Pruning Orizzonte attivo: calcolo dal giorno {self.ctx.fence_day_index} ({self.ctx.request.settings.Time_Fence})")

        h_max_scaled = int(self.ctx.request.settings.H_max * self.ctx.scale)
        n_max = self.ctx.request.settings.N_max

        for task in self.ctx.request.tasks:
            if task.StartDate_User_j and not task.IsFixed:
                try:
                    start_dt = datetime.datetime.fromisoformat(task.StartDate_User_j.split('T')[0])
                    if start_dt < tf_dt:
                        task.IsFixed = True
                        logger.debug(f"Task {task.ID_Task} fissato automaticamente (pre-fence)")
                except: pass

            fixed_day = self._get_fixed_day_offset(task)
            if fixed_day is not None and fixed_day < self.ctx.fence_day_index:
                remaining_w_scaled = int(task.W_j * self.ctx.scale)
                n_local = task.get_cap_tecnici(self.ctx.request.settings.H_max)
                
                for d in range(fixed_day, self.ctx.fence_day_index):
                    if remaining_w_scaled <= 0: break
                    curr_date = self.ctx.start_date + datetime.timedelta(days=d)
                    day_n_lim, day_h_lim = self.ctx.get_daily_limits(curr_date, h_max_scaled, n_max)
                    
                    if day_n_lim > 0:
                        eff_n = min(n_local, day_n_lim)
                        day_production = min(remaining_w_scaled, eff_n * day_h_lim)
                        hours_per_tech = day_production / eff_n / self.ctx.scale
                        for i in range(eff_n):
                            self.ctx.pre_fence_schedule.append({
                                "task_id": task.ID_Task,
                                "technician_id": f"T{i+1}",
                                "date": curr_date.strftime("%Y-%m-%d"),
                                "hours": round(hours_per_tech, 2)
                            })
                        remaining_w_scaled -= int(day_production)
                task.W_j = max(0, remaining_w_scaled / self.ctx.scale)

    def _get_fixed_day_offset(self, task: TaskInput) -> Optional[int]:
        if task.IsFixed and task.StartDate_User_j:
            try:
                fixed_dt = datetime.datetime.fromisoformat(task.StartDate_User_j.split('T')[0])
                val = (fixed_dt - self.ctx.start_date).days
                if val < 0:
                    task.Local_Priority_Boost = 10.0
                    return 0
                return val
            except: pass
        return None

    def _get_due_day_offset(self, task: TaskInput) -> Optional[int]:
        if task.Due_Date:
            try:
                due_dt = datetime.datetime.fromisoformat(task.Due_Date.split('T')[0])
                return (due_dt - self.ctx.start_date).days
            except: pass
        return None

    def _normalize_fixed_starts(self):
        for task in self.ctx.request.tasks:
            if not task.StartDate_User_j:
                task.fixed_cal_idx = None
                task.fixed_work_idx = None
                continue
                

                
            try:
                requested_dt = datetime.datetime.fromisoformat(task.StartDate_User_j.split('T')[0])
                cal_idx = (requested_dt - self.ctx.start_date).days
                
                # 1. Caso fuori orizzonte
                if cal_idx < 0 or cal_idx >= self.ctx.horizon_days:
                    logger.error(f"[FIXED-START-VALIDATION] task={task.ID_Task} reason=OUT_OF_HORIZON status=ERROR")
                    task.StartDate_User_j = "1970-01-01"
                    continue
                
                # 2. Caso bloccato da time fence
                if cal_idx < self.ctx.fence_day_index:
                    logger.error(f"[FIXED-START-VALIDATION] task={task.ID_Task} reason=TIME_FENCE_BLOCKED status=ERROR")
                    task.StartDate_User_j = "1970-01-01"
                    continue

                # 3. Caso nessun giorno lavorabile nella finestra Max_Deviation_j
                max_dev = task.Max_Deviation_j or 0
                min_start = max(0, cal_idx - max_dev)
                max_start = min(self.ctx.horizon_days - 1, cal_idx + max_dev)
                workable_in_window = [d for d in self.ctx.workable_days if min_start <= d <= max_start]
                if not workable_in_window:
                    logger.error(f"[FIXED-START-VALIDATION] task={task.ID_Task} reason=NO_WORKABLE_DAY_IN_WINDOW status=ERROR")
                    task.StartDate_User_j = "1970-01-01"
                    continue
                
                aligned_cal_idx = cal_idx
                if cal_idx not in self.ctx.workable_days_set:
                    future_workables = [d for d in workable_in_window if d >= cal_idx]
                    if future_workables:
                        aligned_cal_idx = future_workables[0]
                    else:
                        aligned_cal_idx = workable_in_window[-1]
                
                work_idx = self.ctx.workable_days.index(aligned_cal_idx)
                
                task.fixed_cal_idx = aligned_cal_idx
                task.fixed_work_idx = work_idx
                
                aligned_date = (self.ctx.start_date + datetime.timedelta(days=aligned_cal_idx)).strftime("%Y-%m-%d")
                
                logger.info(
                    f"[FIXED-START-PREPROCESS] task={task.ID_Task} requested={task.StartDate_User_j.split('T')[0]} "
                    f"aligned={aligned_date} calIdx={aligned_cal_idx} workIdx={work_idx} isFixed={task.IsFixed}"
                )
                logger.info(f"[FIXED-START-VALIDATION] task={task.ID_Task} reason=NONE status=OK")
            except Exception as e:
                logger.error(f"Errore normalizzazione fixed start per task {task.ID_Task}: {e}")
                task.IsFixed = False
                task.fixed_cal_idx = None
                task.fixed_work_idx = None
