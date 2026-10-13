"""
Modulo per calcoli temporali e manipolazioni del calendario del solver.
Fornisce funzioni pure per date, timeframe, raggruppamenti ISO e verifiche di lavorabilità.
"""
from typing import Optional, Iterable, Dict, List, Tuple, Any
import datetime
import calendar


def parse_yymm_start_date(start_date_str: str) -> datetime.datetime:
    """
    Converte una stringa data nel formato YYMM (es. '2605')
    in un oggetto datetime al 1° del mese alle 00:00:00.
    """
    yy = int(start_date_str[:2])
    mm = int(start_date_str[2:])
    return datetime.datetime(2000 + yy, mm, 1)


def get_first_month_days(start_date: datetime.datetime) -> int:
    """
    Calcola il numero esatto di giorni del primo mese a partire da start_date.
    """
    return calendar.monthrange(start_date.year, start_date.month)[1]


def calculate_date_offset(start_date: datetime.datetime, target: str | datetime.date | datetime.datetime) -> int:
    """
    Calcola l'offset intero in giorni tra la data target e start_date.
    Accetta stringhe ISO, oggetti datetime o date.
    """
    if isinstance(target, str):
        target_clean = target.split('T')[0]
        target_dt = datetime.datetime.fromisoformat(target_clean)
    elif isinstance(target, datetime.datetime):
        target_dt = target
    elif isinstance(target, datetime.date):
        target_dt = datetime.datetime(target.year, target.month, target.day)
    else:
        raise TypeError(f"Tipo di data non supportato: {type(target)}")
    return (target_dt - start_date).days


def group_workable_days_by_iso_week(
    start_date: datetime.datetime,
    workable_days: Iterable[int],
    fence_day_index: int = 0
) -> Dict[Tuple[int, int], List[int]]:
    """
    Raggruppa i giorni workable del primo mese per settimana ISO (iso_year, iso_week).
    Filtra i giorni antecedenti a fence_day_index.
    """
    first_month = start_date.month
    first_year = start_date.year
    weeks: Dict[Tuple[int, int], List[int]] = {}
    for d in sorted(workable_days):
        if d < fence_day_index:
            continue
        curr_date = start_date + datetime.timedelta(days=d)
        if curr_date.month != first_month or curr_date.year != first_year:
            continue
        iso_year, iso_week, _ = curr_date.isocalendar()
        weeks.setdefault((iso_year, iso_week), []).append(d)
    return weeks


def compute_daily_technician_capacity(
    curr_date: datetime.date | datetime.datetime,
    modifier: Optional[Any],
    n_max: int
) -> int:
    """
    Calcola in modo deterministico e puro il limite giornaliero di tecnici disponibili
    in base a calendario solare, chiusure aziendali, indisponibilità/demo e straordinari.
    """
    if modifier and getattr(modifier, 'chiusura_aziendale', False):
        straordinario = getattr(modifier, 'straordinario', None)
        if straordinario and getattr(straordinario, 'num_tecnici', 0) > 0:
            return int(straordinario.num_tecnici)
        return 0
    if modifier and getattr(modifier, 'straordinario', None):
        straordinario = getattr(modifier, 'straordinario')
        return int(getattr(straordinario, 'num_tecnici', 0))
    if curr_date.weekday() >= 5:
        return 0
    techs_unavailable = (getattr(modifier, 'tecnico_indisponibile', 0) or 0) + (getattr(modifier, 'demo', 0) or 0)
    return max(0, n_max - techs_unavailable)


def is_date_workable_pure(
    curr_date: datetime.date | datetime.datetime,
    modifier: Optional[Any],
    n_max: int
) -> bool:
    """
    Determina in modo puro se una data presenta almeno 1 tecnico disponibile (workable).
    """
    return compute_daily_technician_capacity(curr_date, modifier, n_max) > 0
