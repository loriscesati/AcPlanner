/// Costanti grafiche e metriche per il rendering Canvas del Gantt.
///
/// Convenzione del layout:
/// - righe = giorni
/// - colonne = slot/tecnici
abstract final class GanttCanvasConstants {
  GanttCanvasConstants._();

  /// Misure invariabili in feature parity con il Gantt legacy.
  static const double dayRowHeight = 48.0;
  static const double headerHeight = 40.0;
  static const double dateSidebarWidth = 100.0;

  /// technicianColumnWidth = 60.0 NON è una larghezza fissa di rendering:
  /// è esclusivamente il fallback/minimo compatibile con la policy legacy.
  /// La larghezza reale della colonna tecnico deve essere sempre passata
  /// runtime a GanttCanvasGeometry dal widget host, usando la stessa policy
  /// zoom legacy basata su _visibleColumns.
  static const double technicianColumnWidth = 60.0;

  /// verticalScrollbarGutter replica lo spazio legacy sottratto alla larghezza disponibile.
  static const double verticalScrollbarGutter = 16.0;

  static const double gridLineWidth = 1.0;

  /// monthSeparatorWidth = 2.5 deve preservare la parità visiva.
  static const double monthSeparatorWidth = 2.5;

  static const int cullingOverscanDays = 1;
  static const int cullingOverscanColumns = 1;

  /// Verifica in debug che tutte le metriche dimensionali rispettino il contratto spaziale.
  static void debugAssertValid() {
    assert(dayRowHeight == 48.0, 'dayRowHeight deve essere 48.0');
    assert(dateSidebarWidth == 100.0, 'dateSidebarWidth deve essere 100.0');
    assert(headerHeight == 40.0, 'headerHeight deve essere 40.0');
    assert(
      technicianColumnWidth >= 60.0,
      'technicianColumnWidth deve essere >= 60.0',
    );
    assert(
      verticalScrollbarGutter == 16.0,
      'verticalScrollbarGutter deve essere 16.0',
    );
    assert(monthSeparatorWidth == 2.5, 'monthSeparatorWidth deve essere 2.5');
    assert(gridLineWidth > 0, 'gridLineWidth deve essere > 0');
    assert(cullingOverscanDays >= 0, 'cullingOverscanDays deve essere >= 0');
    assert(
      cullingOverscanColumns >= 0,
      'cullingOverscanColumns deve essere >= 0',
    );
  }
}
