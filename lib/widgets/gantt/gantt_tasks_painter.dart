// ignore_for_file: deprecated_member_use

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'gantt_layout_engine.dart';
import '../../models/planner_models.dart';
import '../../core/date_utils.dart';
import '../../state/drafting_state.dart';
import 'dart:ui' as ui;
import 'dart:math' as math;

class GanttTasksPainter extends CustomPainter {
  final GanttLayoutResult layout;
  final double colWidth;
  final double rowHeight;
  final String? selectedTaskId;
  final Set<GanttCellSelected> selectedCells;
  final ColorScheme colorScheme;

  // Pre-allocated reusable Paint objects
  final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;
  final Paint _borderPaint = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  final Paint _pendingWashPaint = Paint()
    ..color = const Color(0xFFF59E0B).withValues(alpha: 0.18)
    ..style = PaintingStyle.fill;
  final Paint _pendingHatchPaint = Paint()
    ..color = const Color(0xFFD97706).withValues(alpha: 0.35)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5;
  final Paint _pendingBorderPaint = Paint()
    ..color = const Color(0xFFF59E0B)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0;

  // Point-and-Click Transaction Feedback Paints (Fase 3)
  final Paint _sourceBasePaint = Paint()
    ..color = const Color(0xFF1E88E5)
    ..style = PaintingStyle.fill;
  final Paint _sourceStripePaint = Paint()
    ..color = Colors.white.withOpacity(0.3)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0;
  final Paint _targetBasePaint = Paint()
    ..color = const Color(0xFFF57C00)
    ..style = PaintingStyle.fill;
  final Paint _sourceBorderPaint = Paint()
    ..color = const Color(0xFF0D47A1)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5;
  final Paint _targetBorderPaint = Paint()
    ..color = const Color(0xFFE65100)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5;
  final Paint _fadePaint = Paint()..style = PaintingStyle.fill;

  final Paint _badgeBgPaint = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.fill;
  final Paint _badgeBorderPaint = Paint()
    ..color = Colors.black.withValues(alpha: 0.15)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.0;
  final TextPainter _badgeTextPainter = TextPainter(
    textDirection: TextDirection.ltr,
    maxLines: 1,
  );

  // TextPainter
  final TextPainter _textPainter = TextPainter(
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '...',
  );

  GanttTasksPainter({
    required this.layout,
    required this.colWidth,
    required this.rowHeight,
    required this.selectedTaskId,
    required this.selectedCells,
    required this.colorScheme,
    this.lockedTaskIds = const {},
    this.sourceSelection,
    this.targetSelections = const [],
    this.pendingOverrides = const [],
  });

  /// Lista di override pendenti in attesa di commit.
  final List<DraftOverride> pendingOverrides;

  /// Selezione sorgente in modalità draft per effetto 'Ghost' / Punto 1.
  final DraftSelection? sourceSelection;

  /// Selezioni di destinazione in modalità draft per effetto transazione (N-a-M Swap) / Punto 2.
  final List<DraftSelection> targetSelections;

  /// Set di task ID con data fissa o bloccati.
  final Set<String> lockedTaskIds;

  @override
  void paint(Canvas canvas, Size size) {
    final bool isAnyTaskSelected = selectedTaskId != null;
    final Set<String> pendingTaskIds = pendingOverrides.isEmpty
        ? const {}
        : pendingOverrides.map((o) => o.taskId).toSet();

    for (int r = 0; r < layout.days.length; r++) {
      final day = layout.days[r];
      for (final cell in day.cells) {
        if (cell.taskId == null || cell.type != GanttCellType.task) continue;
        final String tid = cell.taskId!;

        final bool isThisTaskSelected =
            isAnyTaskSelected && tid == selectedTaskId;
        final bool isCellSelected = selectedCells.any(
          (s) =>
              s.taskId == tid &&
              s.date == day.date &&
              s.colIndex == cell.colIndex,
        );

        final bool isSource = sourceSelection != null &&
            tid == sourceSelection!.taskId &&
            (sourceSelection!.selectedDays.contains(day.date) ||
                sourceSelection!.selectedDays.any(
                  (d) =>
                      d.year == day.date.year &&
                      d.month == day.date.month &&
                      d.day == day.date.day,
                ));

        final bool isTarget = targetSelections.any(
          (sel) =>
              sel.taskId == tid &&
              (sel.selectedDays.contains(day.date) ||
                  sel.selectedDays.any(
                    (d) =>
                        d.year == day.date.year &&
                        d.month == day.date.month &&
                        d.day == day.date.day,
                  )),
        );

        final bool hasPendingOverride = pendingTaskIds.contains(tid);

        final Color taskColor = taskColorFromId(tid, colorScheme);

        // --- 1. LOGICA COLORE BASE ---
        final Color drawColor = (!isAnyTaskSelected || isThisTaskSelected)
            ? taskColor
            : taskColor.withValues(alpha: 0.2);

        // Geometria
        final double leftX = cell.colIndex * colWidth;
        final double topY = r * rowHeight;
        final Rect baseRect = Rect.fromLTWH(leftX, topY, colWidth, rowHeight);

        final double leftGap = cell.hasLeft ? 0.0 : 2.0;
        final double rightGap = cell.hasRight ? 0.0 : 2.0;
        final double topGap = cell.hasTop ? 0.0 : 2.0;
        final double bottomGap = cell.hasBottom ? 0.0 : 2.0;

        final Rect rect = Rect.fromLTRB(
          baseRect.left + leftGap,
          baseRect.top + topGap,
          baseRect.right - rightGap,
          baseRect.bottom - bottomGap,
        );

        final double tl = (!cell.hasTop && !cell.hasLeft) ? 8.0 : 0.0;
        final double tr = (!cell.hasTop && !cell.hasRight) ? 8.0 : 0.0;
        final double bl = (!cell.hasBottom && !cell.hasLeft) ? 8.0 : 0.0;
        final double br = (!cell.hasBottom && !cell.hasRight) ? 8.0 : 0.0;

        final RRect rrect = RRect.fromRectAndCorners(
          rect,
          topLeft: Radius.circular(tl),
          topRight: Radius.circular(tr),
          bottomLeft: Radius.circular(bl),
          bottomRight: Radius.circular(br),
        );

        // --- 2. DISEGNO CORPO ---
        if (isSource) {
          canvas.drawRRect(rrect, _sourceBasePaint);

          // Hatching diagonale (strisce bianche semitrasparenti)
          canvas.save();
          canvas.clipRRect(rrect);
          const double stripeGap = 12.0;
          final double w = rect.width;
          final double h = rect.height;
          for (double x = -h; x < w; x += stripeGap) {
            canvas.drawLine(
              Offset(rect.left + x, rect.bottom),
              Offset(rect.left + x + h, rect.top),
              _sourceStripePaint,
            );
          }
          canvas.restore();
        } else if (isTarget) {
          canvas.drawRRect(rrect, _targetBasePaint);
        } else {
          _fillPaint.shader = null;
          _fillPaint.color = drawColor;
          canvas.drawRRect(rrect, _fillPaint);
        }

        // --- 3. DISEGNO FADING OVERLAY ---
        // Applicato come un velo bianco trasparente sopra il colore base per celle normali
        if (!isSource && !isTarget && (cell.resumeBefore || cell.pauseAfter)) {
          final double fadeHeight = 6.0;

          if (cell.resumeBefore) {
            _fadePaint.shader = ui.Gradient.linear(
              Offset(rect.left, rect.top),
              Offset(rect.left, rect.top + fadeHeight),
              [
                Colors.white.withValues(alpha: 0.0),
                Colors.white.withValues(alpha: 0.3),
              ],
              [0.0, 1.0],
            );
            canvas.drawRect(
              Rect.fromLTWH(rect.left, rect.top, rect.width, fadeHeight),
              _fadePaint,
            );
          }

          if (cell.pauseAfter) {
            _fadePaint.shader = ui.Gradient.linear(
              Offset(rect.left, rect.bottom - fadeHeight),
              Offset(rect.left, rect.bottom),
              [
                Colors.white.withValues(alpha: 0.3),
                Colors.white.withValues(alpha: 0.0),
              ],
              [0.0, 1.0],
            );
            canvas.drawRect(
              Rect.fromLTWH(
                rect.left,
                rect.bottom - fadeHeight,
                rect.width,
                fadeHeight,
              ),
              _fadePaint,
            );
          }
        }

        // --- 4. DISEGNO BORDI ---
        if (isSource) {
          canvas.drawRRect(rrect, _sourceBorderPaint);
        } else if (isTarget) {
          canvas.drawRRect(rrect, _targetBorderPaint);
        } else if (isThisTaskSelected) {
          final Path borderPath = Path();
          bool isPathEmpty = true;
          if (!cell.hasTop) {
            borderPath.moveTo(rect.left + tl, rect.top);
            borderPath.lineTo(rect.right - tr, rect.top);
            isPathEmpty = false;
          }
          if (!cell.hasRight) {
            if (isPathEmpty || cell.hasTop) {
              borderPath.moveTo(rect.right, rect.top + tr);
              isPathEmpty = false;
            } else {
              borderPath.arcToPoint(
                Offset(rect.right, rect.top + tr),
                radius: Radius.circular(tr),
              );
            }
            borderPath.lineTo(rect.right, rect.bottom - br);
          }
          if (!cell.hasBottom) {
            if (isPathEmpty || cell.hasRight) {
              borderPath.moveTo(rect.right - br, rect.bottom);
              isPathEmpty = false;
            } else {
              borderPath.arcToPoint(
                Offset(rect.right - br, rect.bottom),
                radius: Radius.circular(br),
              );
            }
            borderPath.lineTo(rect.left + bl, rect.bottom);
          }
          if (!cell.hasLeft) {
            if (isPathEmpty || cell.hasBottom) {
              borderPath.moveTo(rect.left, rect.bottom - bl);
              isPathEmpty = false;
            } else {
              borderPath.arcToPoint(
                Offset(rect.left, rect.bottom - bl),
                radius: Radius.circular(bl),
              );
            }
            borderPath.lineTo(rect.left, rect.top + tl);
            if (!cell.hasTop) {
              borderPath.arcToPoint(
                Offset(rect.left + tl, rect.top),
                radius: Radius.circular(tl),
              );
            }
          }
          canvas.drawPath(borderPath, _borderPaint);
        } else if (isCellSelected) {
          _strokePaint.color = Colors.white;
          _strokePaint.strokeWidth = 2.0;
          canvas.drawRRect(rrect, _strokePaint);
        } else {
          final double opacity = isAnyTaskSelected ? 0.05 : 0.3;
          _strokePaint.color = taskColor.withValues(alpha: opacity);
          _strokePaint.strokeWidth = 1.0;
          canvas.drawRRect(rrect, _strokePaint);
        }

        // --- 4.5 INDICATORE PENDING OVERRIDE (60fps Hatching + Bordo Warning) ---
        if (hasPendingOverride) {
          canvas.drawRRect(rrect, _pendingWashPaint);

          canvas.save();
          canvas.clipRRect(rrect);
          const double stripeGap = 12.0;
          final double w = rect.width;
          final double h = rect.height;
          for (double x = -h; x < w; x += stripeGap) {
            canvas.drawLine(
              Offset(rect.left + x, rect.bottom),
              Offset(rect.left + x + h, rect.top),
              _pendingHatchPaint,
            );
          }
          canvas.restore();

          canvas.drawRRect(rrect, _pendingBorderPaint);
        }

        final bool isLocked = lockedTaskIds.contains(tid) ||
            lockedTaskIds.contains(tid.normalizedTaskId);

        // --- 5. DISEGNO TESTO ---
        if (!cell.hasTop && !cell.hasLeft) {
          final double textAlpha;
          if (isSource || isTarget || hasPendingOverride) {
            textAlpha = 1.0;
          } else {
            textAlpha = (!isAnyTaskSelected || isThisTaskSelected) ? 1.0 : 0.25;
          }
          final textStyle = TextStyle(
            color: Colors.white.withValues(alpha: textAlpha),
            fontSize: 13,
            fontWeight: FontWeight.w700,
          );
          _textPainter.text = TextSpan(
            text: tid.formattedTaskId,
            style: textStyle,
          );
          final double rightPadding =
              (isLocked || isSource || isTarget) ? 36.0 : 12.0;
          _textPainter.layout(
            maxWidth: math.max(10.0, rect.width - rightPadding),
          );
          final double textTop =
              rect.top + (rect.height - _textPainter.height) / 2;
          _textPainter.paint(canvas, Offset(rect.left + 8, textTop));
        }

        // --- 5.5 BADGE TRANSAZIONE POINT-AND-CLICK ([1] / [2]) ---
        if (isSource || isTarget) {
          const double badgeRadius = 9.0;
          final double centerX = rect.right - 14.0;
          final double centerY = rect.top + rect.height / 2;

          canvas.drawCircle(Offset(centerX, centerY), badgeRadius, _badgeBgPaint);
          canvas.drawCircle(Offset(centerX, centerY), badgeRadius, _badgeBorderPaint);

          _badgeTextPainter.text = TextSpan(
            text: isSource ? '1' : '2',
            style: TextStyle(
              color: isSource ? const Color(0xFF1E88E5) : const Color(0xFFF57C00),
              fontSize: 11,
              fontWeight: FontWeight.w900,
            ),
          );
          _badgeTextPainter.layout();
          _badgeTextPainter.paint(
            canvas,
            Offset(
              centerX - _badgeTextPainter.width / 2,
              centerY - _badgeTextPainter.height / 2,
            ),
          );
        }

        // --- 6. DISEGNO BADGE (Isolato e sempre vivido) ---
        final endCoord = layout.taskEndCoordinates[cell.taskId];
        final isAbsoluteEnd =
            endCoord != null &&
            endCoord.$1 == r &&
            endCoord.$2 == cell.colIndex;
        final bool hasCompletionBadge = isAbsoluteEnd &&
            (cell.isCompletedReal == true || cell.progress >= 0.99);

        if (hasCompletionBadge) {
          final double badgeSize = 20.0;
          final double centerX = (isSource || isTarget)
              ? rect.right - 36.0
              : rect.right - 14.0;
          final double centerY = rect.top + rect.height / 2;

          // Paint isolati per non ereditare nulla
          final Paint bCircle = Paint()
            ..color = const Color(0xFF2E7D32)
            ..style = PaintingStyle.fill;
          final Paint bBorder = Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5;
          final Paint bCheck = Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round;

          canvas.drawCircle(Offset(centerX, centerY), badgeSize / 2, bCircle);
          canvas.drawCircle(Offset(centerX, centerY), badgeSize / 2, bBorder);

          final checkPath = Path()
            ..moveTo(centerX - 4.5, centerY)
            ..lineTo(centerX - 1.5, centerY + 3.0)
            ..lineTo(centerX + 4.5, centerY - 2.5);
          canvas.drawPath(checkPath, bCheck);
        }

        // --- 7. DISEGNO LUCCHETTO (In alto a destra per cantieri a data fissa o bloccati) ---
        if (isLocked && !cell.hasTop && !cell.hasRight) {
          final double lockCenterX;
          final double lockCenterY;
          if (hasCompletionBadge) {
            // Se c'è già il badge verde sulla stessa cella, affianchiamo il lucchetto a sinistra
            lockCenterX = rect.right - 34.0;
            lockCenterY = rect.top + rect.height / 2;
          } else {
            // Posizionato in alto a destra del cantiere
            lockCenterX = rect.right - 12.0;
            lockCenterY = rect.top + 12.0;
          }

          final double lockAlpha =
              (!isAnyTaskSelected || isThisTaskSelected) ? 1.0 : 0.4;

          // Sfondo circolare scuro semitrasparente per massimo contrasto
          final Paint lockBg = Paint()
            ..color = const Color(0xFF0F172A).withValues(alpha: 0.65 * lockAlpha)
            ..style = PaintingStyle.fill;
          final Paint lockBorder = Paint()
            ..color = Colors.white.withValues(alpha: 0.7 * lockAlpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0;

          canvas.drawCircle(Offset(lockCenterX, lockCenterY), 8.0, lockBg);
          canvas.drawCircle(Offset(lockCenterX, lockCenterY), 8.0, lockBorder);

          // Arco del lucchetto (shackle)
          final Paint shacklePaint = Paint()
            ..color = Colors.white.withValues(alpha: lockAlpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..strokeCap = StrokeCap.round;

          final Path shacklePath = Path()
            ..moveTo(lockCenterX - 2.2, lockCenterY - 0.5)
            ..lineTo(lockCenterX - 2.2, lockCenterY - 2.8)
            ..arcToPoint(
              Offset(lockCenterX + 2.2, lockCenterY - 2.8),
              radius: const Radius.circular(2.2),
            )
            ..lineTo(lockCenterX + 2.2, lockCenterY - 0.5);
          canvas.drawPath(shacklePath, shacklePaint);

          // Corpo del lucchetto (body)
          final Paint bodyPaint = Paint()
            ..color = Colors.white.withValues(alpha: lockAlpha)
            ..style = PaintingStyle.fill;

          final RRect bodyRRect = RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(lockCenterX, lockCenterY + 2.2),
              width: 7.5,
              height: 5.5,
            ),
            const Radius.circular(1.2),
          );
          canvas.drawRRect(bodyRRect, bodyPaint);

          // Foro toppa (keyhole)
          final Paint keyholePaint = Paint()
            ..color = const Color(0xFF0F172A).withValues(alpha: lockAlpha)
            ..style = PaintingStyle.fill;
          canvas.drawCircle(Offset(lockCenterX, lockCenterY + 2.2), 0.8, keyholePaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant GanttTasksPainter oldDelegate) {
    return oldDelegate.layout != layout ||
        oldDelegate.selectedTaskId != selectedTaskId ||
        oldDelegate.selectedCells != selectedCells ||
        oldDelegate.sourceSelection != sourceSelection ||
        !listEquals(oldDelegate.targetSelections, targetSelections) ||
        !listEquals(oldDelegate.pendingOverrides, pendingOverrides) ||
        !setEquals(oldDelegate.lockedTaskIds, lockedTaskIds);
  }
}
