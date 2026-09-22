/// Costanti grafiche e metriche per il rendering Canvas del Gantt.
///
/// Convenzione del layout:
/// - righe = giorni
/// - colonne = slot/tecnici
abstract final class GanttCanvasConstants {
  GanttCanvasConstants._();

  static const double dayRowHeight = 48.0;
  static const double technicianColumnWidth = 40.0;
  static const double headerHeight = 40.0;
  static const double dateSidebarWidth = 100.0;
  static const double gridLineWidth = 1.0;
  static const double monthSeparatorWidth = 2.0;

  static const int cullingOverscanDays = 1;
  static const int cullingOverscanColumns = 1;

  /// Verifica in debug che tutte le metriche dimensionali siano strettamente positive.
  static void debugAssertValid() {
    assert(dayRowHeight > 0, 'dayRowHeight deve essere > 0');
    assert(technicianColumnWidth > 0, 'technicianColumnWidth deve essere > 0');
    assert(headerHeight > 0, 'headerHeight deve essere > 0');
    assert(dateSidebarWidth > 0, 'dateSidebarWidth deve essere > 0');
    assert(gridLineWidth > 0, 'gridLineWidth deve essere > 0');
    assert(monthSeparatorWidth > 0, 'monthSeparatorWidth deve essere > 0');
    assert(cullingOverscanDays >= 0, 'cullingOverscanDays deve essere >= 0');
    assert(
      cullingOverscanColumns >= 0,
      'cullingOverscanColumns deve essere >= 0',
    );
  }
}
