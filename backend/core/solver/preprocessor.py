import datetime
import logging
from typing import List, Optional
from core.logger import get_logger
from core.solver.context import SolverContext
from models import TaskInput

logger = get_logger('PREPROCESS')

class Preprocessor:
    """
    Gestisce la preparazione dei dati, lo splitting dei task e il pruning dell'orizzonte (Time Fence).
    """
    def __init__(self, ctx: SolverContext):
        self.ctx = ctx

    def process(self):
        """Esegue tutti i passaggi di pre-processing in ordine."""
        self._calculate_horizon()
        self._calculate_day_indices()
        self._preprocess_split_tasks()
        self._apply_time_fence_and_pruning()

    def _calculate_horizon(self):
        # YYMM -> Month start
        yy = int(self.ctx.request.start_date[:2])
        mm = int(self.ctx.request.start_date[2:])
        self.ctx.start_date = datetime.datetime(2000 + yy, mm, 1)
        
        if self.ctx.start_date.month == 12:
            next_month = datetime.datetime(self.ctx.start_date.year + 1, 1, 1)
        else:
            next_month = datetime.datetime(self.ctx.start_date.year, self.ctx.start_date.month + 1, 1)
        self.ctx.horizon_days = (next_month - self.ctx.start_date).days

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
            if mod and mod.straordinario:
                bdays.append(d)
                continue
            if curr_date.weekday() < 5 and not (mod and mod.chiusura_aziendale):
                bdays.append(d)
                
        self.ctx.workable_days = workable
        self.ctx.business_days = bdays

    def _preprocess_split_tasks(self):
        threshold = self.ctx.request.settings.split_threshold
        if not threshold:
            self.ctx.split_count = 0
            return

        new_tasks = []
        split_count = 0
        for task in self.ctx.request.tasks:
            if task.W_j > threshold:
                split_count += 1
                half_threshold = round((threshold / 2.0) * 2) / 2.0
                
                task_a = task.model_copy(update={
                    "ID_Task": f"{task.ID_Task}_A",
                    "W_j": half_threshold
                })
                task_b = task.model_copy(update={
                    "ID_Task": f"{task.ID_Task}_B",
                    "W_j": round((task.W_j - half_threshold) * 2) / 2.0,
                    "IsFixed": False,
                    "StartDate_User_j": None
                })
                if task_b.Due_Date:
                    task_b.Due_Date = self._increment_month_iso(task_b.Due_Date)
                new_tasks.extend([task_a, task_b])
            else:
                new_tasks.append(task)
        
        self.ctx.request.tasks = new_tasks
        self.ctx.split_count = split_count
        if split_count > 0:
            logger.info(f"[PREPROCESS] {split_count} task splittati (soglia {threshold}h)")

    def _increment_month_iso(self, iso_date: str) -> str:
        import calendar
        try:
            dt = datetime.datetime.fromisoformat(iso_date.split('T')[0])
            m = dt.month % 12 + 1
            y = dt.year + (dt.month // 12)
            last_day = calendar.monthrange(y, m)[1]
            d = min(dt.day, last_day)
            return datetime.datetime(y, m, d).strftime("%Y-%m-%d")
        except:
            return iso_date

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
        buffer = self.ctx.request.settings.Buffer_Time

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
                remaining_w_scaled = int(task.W_j * buffer * self.ctx.scale)
                n_local = task.N_max_local_j if task.N_max_local_j is not None else n_max
                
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
                task.W_j = max(0, remaining_w_scaled / self.ctx.scale / buffer)

    def _get_fixed_day_offset(self, task: TaskInput) -> Optional[int]:
        if task.IsFixed and task.StartDate_User_j:
            try:
                fixed_dt = datetime.datetime.fromisoformat(task.StartDate_User_j.split('T')[0])
                return (fixed_dt - self.ctx.start_date).days
            except: pass
        return None
