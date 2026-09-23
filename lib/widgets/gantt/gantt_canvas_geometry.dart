import 'dart:ui';

import 'gantt_canvas_constants.dart';

/// Geometria di coordinate world Canvas per la griglia del Gantt.
///
/// Converte indici logico-semantici (giorno, slot/tecnico) in coordinate
/// dimensionali (x, y, larghezza, altezza) mantenendo la completa separazione
/// dal modello semantico dei task.
class GanttCanvasGeometry {
  final int dayCount;
  final int slotCount;
  final double dayRowHeight;

  /// - non è una costante di rendering;
  /// - deve essere il colWidth runtime calcolato dal widget host;
  /// - deve rispettare il minimo legacy di 60.0;
  /// - nel futuro Canvas verrà derivato dalla policy zoom esistente basata su _visibleColumns.
  final double technicianColumnWidth;

  const GanttCanvasGeometry({
    required this.dayCount,
    required this.slotCount,
    required this.technicianColumnWidth,
    this.dayRowHeight = GanttCanvasConstants.dayRowHeight,
  }) : assert(dayCount >= 0, 'dayCount deve essere >= 0'),
       assert(slotCount >= 0, 'slotCount deve essere >= 0'),
       assert(
         dayRowHeight == GanttCanvasConstants.dayRowHeight,
         'dayRowHeight deve essere == GanttCanvasConstants.dayRowHeight',
       ),
       assert(
         technicianColumnWidth >= GanttCanvasConstants.technicianColumnWidth,
         'technicianColumnWidth deve essere >= GanttCanvasConstants.technicianColumnWidth',
       );

  /// Dimensione complessiva della griglia nel piano world (pixel virtuali).
  Size get worldSize =>
      Size(slotCount * technicianColumnWidth, dayCount * dayRowHeight);

  /// Calcola il [Rect] del rettangolo corrispondente alla cella logica indicata.
  Rect cellRect({required int dayIndex, required int slotIndex}) {
    return Rect.fromLTWH(
      slotIndex * technicianColumnWidth,
      dayIndex * dayRowHeight,
      technicianColumnWidth,
      dayRowHeight,
    );
  }

  /// Verifica se la combinazione (dayIndex, slotIndex) rientra nei confini della griglia.
  bool containsCell({required int dayIndex, required int slotIndex}) {
    return dayIndex >= 0 &&
        dayIndex < dayCount &&
        slotIndex >= 0 &&
        slotIndex < slotCount;
  }

  /// Restituisce l'indice del giorno corrispondente alla coordinata Y world,
  /// oppure -1 se worldY è all'esterno della griglia.
  int dayIndexAtWorldY(double worldY) {
    if (dayCount == 0 || worldY < 0 || worldY >= worldSize.height) {
      return -1;
    }
    final index = (worldY / dayRowHeight).floor();
    if (index >= 0 && index < dayCount) {
      return index;
    }
    return -1;
  }

  /// Restituisce l'indice dello slot corrispondente alla coordinata X world,
  /// oppure -1 se worldX è all'esterno della griglia.
  int slotIndexAtWorldX(double worldX) {
    if (slotCount == 0 || worldX < 0 || worldX >= worldSize.width) {
      return -1;
    }
    final index = (worldX / technicianColumnWidth).floor();
    if (index >= 0 && index < slotCount) {
      return index;
    }
    return -1;
  }

  /// Restituisce un riassunto testuale delle metriche per debug e diagnostica.
  String debugSummary() {
    assert(_debugRunSanityCheck());
    return '[GANTT_GEOMETRY] days=$dayCount slots=$slotCount width=${worldSize.width} height=${worldSize.height} colWidth=$technicianColumnWidth';
  }

  /// Esegue la validazione e il sanity check delle invarianti geometriche.
  static bool debugAssertSanityCheck() => _debugRunSanityCheck();

  /// Funzione privata debug-only per verificare le invarianti geometriche.
  static bool _debugRunSanityCheck() {
    const testGeo = GanttCanvasGeometry(
      dayCount: 10,
      slotCount: 5,
      technicianColumnWidth: 60.0,
    );

    // 1. cellRect(0, 0) con 60.0 è Rect.fromLTWH(0, 0, 60.0, 48.0)
    final rect00 = testGeo.cellRect(dayIndex: 0, slotIndex: 0);
    assert(
      rect00 == const Rect.fromLTWH(0, 0, 60.0, 48.0),
      'cellRect(0, 0) deve essere Rect.fromLTWH(0, 0, 60.0, 48.0)',
    );

    // 2. Indice negativo restituisce containsCell false
    assert(
      !testGeo.containsCell(dayIndex: -1, slotIndex: 0),
      'dayIndex negativo deve dare false',
    );
    assert(
      !testGeo.containsCell(dayIndex: 0, slotIndex: -1),
      'slotIndex negativo deve dare false',
    );

    // 3. Coordinate fuori worldSize restituiscono -1
    assert(
      testGeo.dayIndexAtWorldY(-1.0) == -1,
      'worldY negativo deve restituire -1',
    );
    assert(
      testGeo.dayIndexAtWorldY(testGeo.worldSize.height + 10.0) == -1,
      'worldY oltre altezza deve restituire -1',
    );
    assert(
      testGeo.slotIndexAtWorldX(-1.0) == -1,
      'worldX negativo deve restituire -1',
    );
    assert(
      testGeo.slotIndexAtWorldX(testGeo.worldSize.width + 10.0) == -1,
      'worldX oltre larghezza deve restituire -1',
    );

    return true;
  }
}
