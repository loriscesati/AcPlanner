import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:ac_planner/core/failure.dart';
import 'package:ac_planner/models/planner_models.dart';
import 'package:ac_planner/state/drafting_state.dart';
import 'package:ac_planner/state/data_state.dart';
import 'package:ac_planner/state/solver_state.dart';
import 'package:ac_planner/state/app_config_state.dart';
import 'package:ac_planner/state/layout_state.dart';
import 'package:ac_planner/widgets/gantt/gantt_chart.dart';
import 'package:ac_planner/widgets/gantt/gantt_canvas_chart.dart';
import 'package:ac_planner/widgets/gantt/gantt_layout_engine.dart';
import 'package:mockito/mockito.dart';
import 'solver_state_test.mocks.dart';

void main() {
  group('DraftSelection & DraftingState Data Model', () {
    test('DraftSelection stores taskId and selectedDays and supports value equality', () {
      final date1 = DateTime(2026, 10, 1);
      final date2 = DateTime(2026, 10, 2);

      final sel1 = DraftSelection(taskId: 'TASK-1', selectedDays: {date1, date2});
      final sel2 = DraftSelection(taskId: 'TASK-1', selectedDays: {date1, date2});
      final sel3 = DraftSelection(taskId: 'TASK-1', selectedDays: {date1});

      expect(sel1, equals(sel2));
      expect(sel1.hashCode, equals(sel2.hashCode));
      expect(sel1, isNot(equals(sel3)));
      expect(sel1.toString(), contains('TASK-1'));
    });

    test('initial state has isDraftMode == false, sourceSelection == null and targetSelections == empty', () {
      final state = DraftingState();
      expect(state.isDraftMode, isFalse);
      expect(state.sourceSelection, isNull);
      expect(state.targetSelections, isEmpty);
      expect(state.targetDaysCount, equals(0));
    });

    test('selectSource, toggleSourceDay, toggleTargetDay, setTarget and cancelSelection update values', () {
      final state = DraftingState();
      int notifyCount = 0;
      state.addListener(() => notifyCount++);

      final day1 = DateTime(2026, 10, 1);
      final day2 = DateTime(2026, 10, 2);
      final day3 = DateTime(2026, 10, 3);

      // toggleSourceDay per nuovo task
      state.toggleSourceDay('T1', day1);
      expect(state.sourceSelection, isNotNull);
      expect(state.sourceSelection!.taskId, equals('T1'));
      expect(state.sourceSelection!.selectedDays, equals({day1}));
      expect(state.targetSelections, isEmpty);

      // toggleSourceDay aggiunge secondo giorno
      state.toggleSourceDay('T1', day2);
      expect(state.sourceSelection!.selectedDays, equals({day1, day2}));

      // toggleTargetDay aggiunge giorni fino a maxAllowedDays (2)
      state.toggleTargetDay('T2', day1, 2);
      expect(state.targetSelections.length, equals(1));
      expect(state.targetDaysCount, equals(1));

      state.toggleTargetDay('T3', day2, 2);
      expect(state.targetSelections.length, equals(2));
      expect(state.targetDaysCount, equals(2));

      // Tentativo di superare maxAllowedDays (2) viene bloccato
      state.toggleTargetDay('T4', day3, 2);
      expect(state.targetDaysCount, equals(2));

      // toggleTargetDay rimuove un giorno
      state.toggleTargetDay('T2', day1, 2);
      expect(state.targetDaysCount, equals(1));
      expect(state.targetSelections.any((s) => s.taskId == 'T2'), isFalse);

      // setTarget imposta direttamente una selezione target
      state.setTarget(DraftSelection(taskId: 'T2', selectedDays: {day1}));
      expect(state.targetDaysCount, equals(2));

      // cancelSelection svuota tutto
      state.cancelSelection();
      expect(state.sourceSelection, isNull);
      expect(state.targetSelections, isEmpty);
      expect(state.targetDaysCount, equals(0));
    });

    test('setting isDraftMode to false calls cancelSelection and resets selections', () {
      final state = DraftingState();
      state.setDraftMode(true);
      state.selectSource(DraftSelection(taskId: 'T1', selectedDays: {DateTime(2026, 10, 1)}));
      state.toggleTargetDay('T2', DateTime(2026, 10, 2), 1);
      expect(state.sourceSelection, isNotNull);
      expect(state.targetSelections.isNotEmpty, isTrue);

      state.setDraftMode(false);
      expect(state.isDraftMode, isFalse);
      expect(state.sourceSelection, isNull);
      expect(state.targetSelections, isEmpty);
    });

    test('setDraftMode and toggleDraftMode work as expected', () {
      final state = DraftingState();
      int notifyCount = 0;
      state.addListener(() => notifyCount++);

      state.setDraftMode(true);
      expect(state.isDraftMode, isTrue);
      expect(notifyCount, equals(1));

      state.toggleDraftMode();
      expect(state.isDraftMode, isFalse);
      expect(notifyCount, equals(2));
    });

    test('removeOverride rimuove override per taskId e notifica i listeners', () {
      final state = DraftingState();
      int notifyCount = 0;
      state.addListener(() => notifyCount++);

      state.addOverride(
        DraftOverride(
          taskId: 'T-1',
          originalDays: {DateTime(2026, 10, 1)},
          deltaDays: 2,
          deltaLanes: 0,
        ),
      );
      state.addOverride(
        DraftOverride(
          taskId: 'T-2',
          originalDays: {DateTime(2026, 10, 2)},
          deltaDays: 3,
          deltaLanes: 0,
        ),
      );
      expect(state.pendingOverrides.length, equals(2));
      expect(notifyCount, equals(2));

      state.removeOverride('T-1');
      expect(state.pendingOverrides.length, equals(1));
      expect(state.pendingOverrides.first.taskId, equals('T-2'));
      expect(notifyCount, equals(3));

      // Rimozione di ID inesistente non notifica inutilmente
      state.removeOverride('NON-EXISTENT');
      expect(notifyCount, equals(3));
    });

    test('clearOverrides svuota tutti gli override e notifica i listeners', () {
      final state = DraftingState();
      int notifyCount = 0;
      state.addListener(() => notifyCount++);

      state.addOverride(
        DraftOverride(
          taskId: 'T-1',
          originalDays: {DateTime(2026, 10, 1)},
          deltaDays: 1,
          deltaLanes: 0,
        ),
      );
      expect(state.pendingOverrides.isNotEmpty, isTrue);
      expect(notifyCount, equals(1));

      state.clearOverrides();
      expect(state.pendingOverrides, isEmpty);
      expect(notifyCount, equals(2));

      // Invocazione successiva su lista vuota non notifica
      state.clearOverrides();
      expect(notifyCount, equals(2));
    });
  });

  group('GanttCanvasChart State Router & HardwareKeyboard Granularity', () {
    final day1 = DateTime(2026, 10, 1);
    final day2 = DateTime(2026, 10, 2);

    final mockLayout = GanttLayoutResult(
      days: [
        GanttDayLayout(
          date: day1,
          cells: [
            GanttCellLayout(
              colIndex: 0,
              type: GanttCellType.task,
              taskId: 'TASK-1',
            ),
            GanttCellLayout(
              colIndex: 1,
              type: GanttCellType.task,
              taskId: 'TASK-2',
            ),
          ],
        ),
        GanttDayLayout(
          date: day2,
          cells: [
            GanttCellLayout(
              colIndex: 0,
              type: GanttCellType.task,
              taskId: 'TASK-1',
            ),
            GanttCellLayout(
              colIndex: 1,
              type: GanttCellType.task,
              taskId: 'TASK-2',
            ),
          ],
        ),
      ],
      totalCols: 2,
    );

    Widget buildGanttHarness({
      required DraftingState draftingState,
      bool? explicitDraftMode,
      void Function(int, int, bool)? onCellTap,
      void Function(int, int)? onCellDoubleTap,
      GanttLayoutResult? layout,
    }) {
      return ChangeNotifierProvider<DraftingState>.value(
        value: draftingState,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: GanttCanvasChart(
                dayCount: layout?.days.length ?? 50,
                slotCount: layout?.totalCols ?? 50,
                technicianColumnWidth: 60.0,
                monthSeparatorRows: const {},
                colorScheme: const ColorScheme.light(),
                layout: layout,
                isDraftMode: explicitDraftMode,
                onCanvasCellTap: onCellTap,
                onCanvasCellDoubleTap: onCellDoubleTap,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('quando !isDraftMode, il panning nativo sposta la camera', (
      tester,
    ) async {
      final draftingState = DraftingState();
      expect(draftingState.isDraftMode, isFalse);

      await tester.pumpWidget(
        buildGanttHarness(draftingState: draftingState),
      );

      final state = tester.state<GanttCanvasChartState>(
        find.byType(GanttCanvasChart),
      );
      expect(state.worldOffsetX, equals(0.0));
      expect(state.worldOffsetY, equals(0.0));

      await tester.drag(find.byType(GanttCanvasChart), const Offset(-100, -100));
      await tester.pumpAndSettle();

      expect(state.worldOffsetX, greaterThan(0.0));
      expect(state.worldOffsetY, greaterThan(0.0));
    });

    testWidgets('tap in draft mode SENZA modificatori seleziona taskId e TUTTE le date del task', (
      tester,
    ) async {
      final draftingState = DraftingState();
      draftingState.setDraftMode(true);

      await tester.pumpWidget(
        buildGanttHarness(
          draftingState: draftingState,
          layout: mockLayout,
        ),
      );

      // Clicca sulla prima cella (Day 0, Slot 0 -> TASK-1)
      final chartOrigin = tester.getTopLeft(find.byType(GanttCanvasChart));
      await tester.tapAt(chartOrigin + const Offset(30, 20));
      await tester.pump(const Duration(milliseconds: 500));

      expect(draftingState.sourceSelection, isNotNull);
      expect(draftingState.sourceSelection!.taskId, equals('TASK-1'));
      expect(draftingState.sourceSelection!.selectedDays, equals({day1, day2}));
    });

    testWidgets('tap in draft mode con CTRL o META su task diverso accumula in targetSelections (N-a-M)', (
      tester,
    ) async {
      final draftingState = DraftingState();
      draftingState.setDraftMode(true);
      draftingState.selectSource(DraftSelection(taskId: 'TASK-1', selectedDays: {day1, day2}));

      await tester.pumpWidget(
        buildGanttHarness(
          draftingState: draftingState,
          layout: mockLayout,
        ),
      );

      // Simula pressione di CTRL
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);

      final chartOrigin = tester.getTopLeft(find.byType(GanttCanvasChart));
      // Clicca Day 0, Slot 1 -> TASK-2 on day1
      await tester.tapAt(chartOrigin + const Offset(100, 20));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

      expect(draftingState.targetSelections, isNotEmpty);
      expect(draftingState.targetSelections.first.taskId, equals('TASK-2'));
      expect(draftingState.targetSelections.first.selectedDays, equals({day1}));
    });

    testWidgets('tap in draft mode con CTRL o META seleziona taskId e SOLO la data della cella cliccata', (
      tester,
    ) async {
      final draftingState = DraftingState();
      draftingState.setDraftMode(true);

      await tester.pumpWidget(
        buildGanttHarness(
          draftingState: draftingState,
          layout: mockLayout,
        ),
      );

      // Simula pressione di CTRL
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);

      final chartOrigin = tester.getTopLeft(find.byType(GanttCanvasChart));
      // Clicca Day 1 (y: dayRowHeight * 1 + 20), Slot 0 (x: 30) -> TASK-1 on day2
      await tester.tapAt(chartOrigin + const Offset(30, 60));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

      expect(draftingState.sourceSelection, isNotNull);
      expect(draftingState.sourceSelection!.taskId, equals('TASK-1'));
      expect(draftingState.sourceSelection!.selectedDays, equals({day2}));
    });

    testWidgets('doppio click in draft mode non apre dialog e sopprime onCanvasCellDoubleTap', (
      tester,
    ) async {
      final draftingState = DraftingState();
      draftingState.setDraftMode(true);

      bool doubleTapCalled = false;

      await tester.pumpWidget(
        buildGanttHarness(
          draftingState: draftingState,
          layout: mockLayout,
          onCellDoubleTap: (day, slot) {
            doubleTapCalled = true;
          },
        ),
      );

      final chartOrigin = tester.getTopLeft(find.byType(GanttCanvasChart));
      // Doppio tap sulla cella
      await tester.tapAt(chartOrigin + const Offset(30, 20));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(chartOrigin + const Offset(30, 20));
      await tester.pumpAndSettle();

      expect(doubleTapCalled, isFalse);
    });

    testWidgets('doppio click quando !isDraftMode invoca normalmente onCanvasCellDoubleTap', (
      tester,
    ) async {
      final draftingState = DraftingState();
      expect(draftingState.isDraftMode, isFalse);

      bool doubleTapCalled = false;

      await tester.pumpWidget(
        buildGanttHarness(
          draftingState: draftingState,
          layout: mockLayout,
          onCellDoubleTap: (day, slot) {
            doubleTapCalled = true;
          },
        ),
      );

      final chartOrigin = tester.getTopLeft(find.byType(GanttCanvasChart));
      await tester.tapAt(chartOrigin + const Offset(30, 20));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(chartOrigin + const Offset(30, 20));
      await tester.pumpAndSettle();

      expect(doubleTapCalled, isTrue);
    });
  });

  group('GanttChart Controls Bar & Commit Button', () {
    testWidgets(
      'pulsante Applica Modifiche appare solo se pendingOverrides non e vuoto, e al click esegue pipeline completa',
      (tester) async {
        final mockApi = MockApiService();
        final mockSettings = MockSettingsService();
        when(mockSettings.getHMax()).thenReturn(6.0);
        when(mockSettings.getNMax()).thenReturn(4);
        when(mockSettings.getVansCount()).thenReturn(4);
        when(mockSettings.getWeightsConfig()).thenReturn(null);
        when(mockSettings.getOvertimeLimit()).thenReturn(null);
        when(mockApi.getSolverSettingsMetadata()).thenAnswer((_) async => Result.success([]));
        when(mockApi.getSolverSettingsRegistry()).thenAnswer((_) async => Result.success({}));

        final solverState = _MockSolverStateForCommit(apiService: mockApi);
        final configState = AppConfigState(settingsService: mockSettings, apiService: mockApi);
        final dataState = DataState();
        final layoutState = LayoutState();
        final draftingState = DraftingState();

        final task = TaskModel(
          id: 'TASK-1',
          wJ: 6.0,
          startDateUserJ: '2026-10-01',
          isFixed: false,
        );
        dataState.loadTasks(['ID_Task', 'W_j'], [task]);

        final mockLayout = GanttLayoutResult(
          days: [
            GanttDayLayout(
              date: DateTime(2026, 10, 1),
              cells: [
                GanttCellLayout(colIndex: 0, type: GanttCellType.task, taskId: 'TASK-1'),
              ],
            ),
          ],
          totalCols: 1,
        );

        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        Widget buildTestApp() {
          return MultiProvider(
            providers: [
              ChangeNotifierProvider<DraftingState>.value(value: draftingState),
              ChangeNotifierProvider<DataState>.value(value: dataState),
              ChangeNotifierProvider<SolverState>.value(value: solverState),
              ChangeNotifierProvider<AppConfigState>.value(value: configState),
              ChangeNotifierProvider<LayoutState>.value(value: layoutState),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 1200,
                  height: 600,
                  child: GanttChart(layout: mockLayout),
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // 1. Inizialmente pendingOverrides e vuoto: pulsante NON visibile
        expect(find.textContaining('Applica Modifiche'), findsNothing);

        // 2. Attiva draft mode e aggiunge un override
        draftingState.setDraftMode(true);
        draftingState.addOverride(
          DraftOverride(
            taskId: 'TASK-1',
            originalDays: {DateTime(2026, 10, 1)},
            deltaDays: 5,
            deltaLanes: 0,
          ),
        );
        await tester.pumpAndSettle();

        // Ora il pulsante è visibile e mostra il conteggio
        final applyButtonFinder = find.text('Applica Modifiche (1)');
        expect(applyButtonFinder, findsOneWidget);

        // 3. Tap sul pulsante 'Applica Modifiche (1)'
        await tester.tap(applyButtonFinder);
        await tester.pumpAndSettle();

        // Verifica: DataState aggiornato con nuova data, isFixed = true e isManualModification = true
        final updatedTask = dataState.tasks.firstWhere((t) => t.id == 'TASK-1');
        expect(updatedTask.startDateUserJ, equals('2026-10-08'));
        expect(updatedTask.isFixed, isTrue);
        expect(updatedTask.isManualModification, isTrue);

        // Verifica: Draft mode spenta e pendingOverrides svuotati
        expect(draftingState.isDraftMode, isFalse);
        expect(draftingState.pendingOverrides, isEmpty);

        // Verifica: pipeline di ottimizzazione innescata
        expect(solverState.optimizeCalled, isTrue);

        // Dopo il commit il pulsante non è più visibile
        expect(find.textContaining('Applica Modifiche'), findsNothing);
      },
    );

    testWidgets(
      'IconButton undo e visibile solo con pendingOverrides e al click invoca clearOverrides ripristinando la barra',
      (tester) async {
        final mockApi = MockApiService();
        final mockSettings = MockSettingsService();
        when(mockSettings.getHMax()).thenReturn(6.0);
        when(mockSettings.getNMax()).thenReturn(4);
        when(mockSettings.getVansCount()).thenReturn(4);
        when(mockSettings.getWeightsConfig()).thenReturn(null);
        when(mockSettings.getOvertimeLimit()).thenReturn(null);
        when(mockApi.getSolverSettingsMetadata()).thenAnswer((_) async => Result.success([]));
        when(mockApi.getSolverSettingsRegistry()).thenAnswer((_) async => Result.success({}));

        final solverState = _MockSolverStateForCommit(apiService: mockApi);
        final configState = AppConfigState(settingsService: mockSettings, apiService: mockApi);
        final dataState = DataState();
        final layoutState = LayoutState();
        final draftingState = DraftingState();

        final mockLayout = GanttLayoutResult(
          days: [
            GanttDayLayout(
              date: DateTime(2026, 10, 1),
              cells: [
                GanttCellLayout(colIndex: 0, type: GanttCellType.task, taskId: 'TASK-1'),
              ],
            ),
          ],
          totalCols: 1,
        );

        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        Widget buildTestApp() {
          return MultiProvider(
            providers: [
              ChangeNotifierProvider<DraftingState>.value(value: draftingState),
              ChangeNotifierProvider<DataState>.value(value: dataState),
              ChangeNotifierProvider<SolverState>.value(value: solverState),
              ChangeNotifierProvider<AppConfigState>.value(value: configState),
              ChangeNotifierProvider<LayoutState>.value(value: layoutState),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 1200,
                  height: 600,
                  child: GanttChart(layout: mockLayout),
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // 1. Senza override: né Applica né Undo sono visibili
        expect(find.byIcon(Icons.undo), findsNothing);
        expect(find.textContaining('Applica Modifiche'), findsNothing);

        // 2. Aggiunge un override
        draftingState.addOverride(
          DraftOverride(
            taskId: 'TASK-1',
            originalDays: {DateTime(2026, 10, 1)},
            deltaDays: 2,
            deltaLanes: 0,
          ),
        );
        await tester.pumpAndSettle();

        // Entrambi sono visibili
        expect(find.byIcon(Icons.undo), findsOneWidget);
        expect(find.text('Applica Modifiche (1)'), findsOneWidget);

        // 3. Tap sull'IconButton Undo
        await tester.tap(find.byIcon(Icons.undo));
        await tester.pumpAndSettle();

        // 4. Overrides svuotati immediatamente e pulsanti rimossi
        expect(draftingState.pendingOverrides, isEmpty);
        expect(find.byIcon(Icons.undo), findsNothing);
        expect(find.textContaining('Applica Modifiche'), findsNothing);
      },
    );
  });

  group('DraftingState Rollback Lifecycle (Stato Reale)', () {
    test('ciclo di vita rollback base: addOverride -> verifica pendenti -> clearOverrides -> svuotamento', () {
      final state = DraftingState();
      int notifyCount = 0;
      state.addListener(() => notifyCount++);

      expect(state.pendingOverrides, isEmpty);

      final override = DraftOverride(
        taskId: 'TASK-ALPHA',
        originalDays: {DateTime(2026, 10, 1)},
        deltaDays: 3,
        deltaLanes: 0,
      );

      state.addOverride(override);

      expect(state.pendingOverrides.length, equals(1));
      expect(state.pendingOverrides.first, equals(override));
      expect(notifyCount, equals(1));

      state.clearOverrides();

      expect(state.pendingOverrides, isEmpty);
      expect(notifyCount, equals(2));
    });

    test('ciclo di vita rollback granulare: aggiunta multipla, rimozione selettiva con removeOverride e clear finale', () {
      final state = DraftingState();
      int notifyCount = 0;
      state.addListener(() => notifyCount++);

      final ov1 = DraftOverride(
        taskId: 'TASK-1',
        originalDays: {DateTime(2026, 10, 1)},
        deltaDays: 1,
        deltaLanes: 0,
      );
      final ov2 = DraftOverride(
        taskId: 'TASK-2',
        originalDays: {DateTime(2026, 10, 2)},
        deltaDays: 2,
        deltaLanes: 0,
      );
      final ov3 = DraftOverride(
        taskId: 'TASK-3',
        originalDays: {DateTime(2026, 10, 3)},
        deltaDays: -1,
        deltaLanes: 0,
      );

      state.addOverride(ov1);
      state.addOverride(ov2);
      state.addOverride(ov3);

      expect(state.pendingOverrides.length, equals(3));
      expect(notifyCount, equals(3));

      // Rollback del singolo TASK-2
      state.removeOverride('TASK-2');
      expect(state.pendingOverrides.length, equals(2));
      expect(state.pendingOverrides.map((o) => o.taskId), containsAllInOrder(['TASK-1', 'TASK-3']));
      expect(notifyCount, equals(4));

      // Rimozione taskId inesistente non muta né notifica
      state.removeOverride('TASK-NON-EXISTENT');
      expect(state.pendingOverrides.length, equals(2));
      expect(notifyCount, equals(4));

      // Clear totale
      state.clearOverrides();
      expect(state.pendingOverrides, isEmpty);
      expect(notifyCount, equals(5));

      // Chiamata su lista già vuota non emette notifiche ridondanti
      state.clearOverrides();
      expect(notifyCount, equals(5));
    });

    test('disattivazione di isDraftMode = false esegue il reset automatico di selezione e pendingOverrides', () {
      final state = DraftingState();
      state.setDraftMode(true);
      state.selectSource(
        DraftSelection(
          taskId: 'TASK-ACTIVE',
          selectedDays: {DateTime(2026, 10, 1)},
        ),
      );
      state.addOverride(
        DraftOverride(
          taskId: 'TASK-ACTIVE',
          originalDays: {DateTime(2026, 10, 1)},
          deltaDays: 4,
          deltaLanes: 0,
        ),
      );

      expect(state.isDraftMode, isTrue);
      expect(state.sourceSelection, isNotNull);
      expect(state.pendingOverrides.isNotEmpty, isTrue);

      // Disattivazione modalità draft
      state.setDraftMode(false);

      expect(state.isDraftMode, isFalse);
      expect(state.sourceSelection, isNull);
      expect(state.targetSelections, isEmpty);
      expect(state.pendingOverrides, isEmpty);
    });

    test('integrazione reale DataState e DraftingState: il rollback previene mutazioni sul modello di dominio', () {
      final dataState = DataState();
      final draftingState = DraftingState();

      final originalTask = TaskModel(
        id: 'TASK-ORIGINAL',
        wJ: 6.5,
        startDateUserJ: '2026-10-01',
        isFixed: false,
      );
      dataState.loadTasks(['ID_Task', 'W_j'], [originalTask]);

      draftingState.setDraftMode(true);
      draftingState.addOverride(
        DraftOverride(
          taskId: 'TASK-ORIGINAL',
          originalDays: {DateTime(2026, 10, 1)},
          deltaDays: 5,
          deltaLanes: 0,
        ),
      );
      expect(draftingState.pendingOverrides.length, equals(1));

      // L'utente esegue il rollback (clearOverrides)
      draftingState.clearOverrides();
      expect(draftingState.pendingOverrides, isEmpty);

      // Invoca applyDraftOverrides con la lista svuotata
      dataState.applyDraftOverrides(draftingState.pendingOverrides);

      final taskAfterUndo = dataState.tasks.firstWhere((t) => t.id == 'TASK-ORIGINAL');
      expect(taskAfterUndo.startDateUserJ, equals('2026-10-01'));
      expect(taskAfterUndo.isFixed, isFalse);
      expect(taskAfterUndo.isManualModification, isFalse);
    });
  });

  group('Gantt Phase 4: Transaction Controls & Keyboard Handling', () {
    test('isSwapReady e confirmSwap aggiornano e resettano la selezione', () {
      final state = DraftingState();
      final day1 = DateTime(2026, 10, 1);
      final day2 = DateTime(2026, 10, 2);

      expect(state.isSwapReady, isFalse);

      state.selectSource(DraftSelection(taskId: 'T1', selectedDays: {day1, day2}));
      expect(state.isSwapReady, isFalse);

      state.toggleTargetDay('T2', day1, 2);
      expect(state.targetDaysCount, equals(1));
      expect(state.isSwapReady, isFalse);

      state.toggleTargetDay('T3', day2, 2);
      expect(state.targetDaysCount, equals(2));
      expect(state.isSwapReady, isTrue);

      state.confirmSwap();
      expect(state.sourceSelection, isNull);
      expect(state.targetSelections, isEmpty);
      expect(state.isSwapReady, isFalse);
    });

    testWidgets('Tasto Escape in GanttCanvasChart annulla la selezione', (tester) async {
      final state = DraftingState();
      state.setDraftMode(true);
      state.selectSource(DraftSelection(taskId: 'T1', selectedDays: {DateTime(2026, 10, 1)}));

      await tester.pumpWidget(
        ChangeNotifierProvider<DraftingState>.value(
          value: state,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 400,
                child: GanttCanvasChart(
                  dayCount: 10,
                  slotCount: 5,
                  technicianColumnWidth: 60.0,
                  monthSeparatorRows: const {},
                  colorScheme: const ColorScheme.light(),
                  isDraftMode: true,
                ),
              ),
            ),
          ),
        ),
      );

      expect(state.sourceSelection, isNotNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(state.sourceSelection, isNull);
      expect(state.targetSelections, isEmpty);
    });

    testWidgets('Tasto Enter quando isSwapReady invoca confirmSwap', (tester) async {
      final state = DraftingState();
      state.setDraftMode(true);
      final day1 = DateTime(2026, 10, 1);
      state.selectSource(DraftSelection(taskId: 'T1', selectedDays: {day1}));
      state.toggleTargetDay('T2', day1, 1);
      expect(state.isSwapReady, isTrue);

      await tester.pumpWidget(
        ChangeNotifierProvider<DraftingState>.value(
          value: state,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 400,
                child: GanttCanvasChart(
                  dayCount: 10,
                  slotCount: 5,
                  technicianColumnWidth: 60.0,
                  monthSeparatorRows: const {},
                  colorScheme: const ColorScheme.light(),
                  isDraftMode: true,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(state.sourceSelection, isNull);
      expect(state.targetSelections, isEmpty);
    });

    testWidgets('Banner di transazione mostra passi 1, 2 e 3 con pulsanti funzionanti', (tester) async {
      final mockApi = MockApiService();
      final mockSettings = MockSettingsService();
      when(mockSettings.getHMax()).thenReturn(6.0);
      when(mockSettings.getNMax()).thenReturn(4);
      when(mockSettings.getVansCount()).thenReturn(4);
      when(mockSettings.getWeightsConfig()).thenReturn(null);
      when(mockSettings.getOvertimeLimit()).thenReturn(null);
      when(mockApi.getSolverSettingsMetadata()).thenAnswer((_) async => Result.success([]));
      when(mockApi.getSolverSettingsRegistry()).thenAnswer((_) async => Result.success({}));

      final state = DraftingState();
      final dataState = DataState();
      final solverState = SolverState(apiService: mockApi);
      final configState = AppConfigState(settingsService: mockSettings, apiService: mockApi);
      final layoutState = LayoutState();

      final day1 = DateTime(2026, 10, 1);
      final day2 = DateTime(2026, 10, 2);

      final mockLayout = GanttLayoutResult(
        days: [
          GanttDayLayout(date: day1, cells: [GanttCellLayout(colIndex: 0, type: GanttCellType.task, taskId: 'T1')]),
        ],
        totalCols: 1,
      );

      Widget buildApp() {
        return MultiProvider(
          providers: [
            ChangeNotifierProvider<DraftingState>.value(value: state),
            ChangeNotifierProvider<DataState>.value(value: dataState),
            ChangeNotifierProvider<SolverState>.value(value: solverState),
            ChangeNotifierProvider<AppConfigState>.value(value: configState),
            ChangeNotifierProvider<LayoutState>.value(value: layoutState),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 1200,
                height: 600,
                child: GanttChart(layout: mockLayout),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Passo 0: Fuori da Draft Mode
      expect(find.text('Pianificazione Gantt'), findsOneWidget);

      // Entra in Draft Mode -> Passo 1
      state.setDraftMode(true);
      await tester.pumpAndSettle();
      expect(find.textContaining('Passo 1: Seleziona il cantiere'), findsOneWidget);
      expect(find.text('Annulla (ESC)'), findsOneWidget);
      expect(find.text('Conferma Scambio (INVIO)'), findsOneWidget);

      // Seleziona sorgente con 2 giorni -> Passo 2
      state.selectSource(DraftSelection(taskId: 'T1', selectedDays: {day1, day2}));
      await tester.pumpAndSettle();
      expect(find.textContaining('Passo 2: Seleziona destinazione (Assegnati 0 su 2 gg)'), findsOneWidget);

      // Aggiunge 1 giorno target -> Passo 2 aggiornato
      state.toggleTargetDay('T2', day1, 2);
      await tester.pumpAndSettle();
      expect(find.textContaining('Passo 2: Seleziona destinazione (Assegnati 1 su 2 gg)'), findsOneWidget);

      // Completa target -> Passo 3
      state.toggleTargetDay('T3', day2, 2);
      await tester.pumpAndSettle();
      expect(find.textContaining('Passo 3: Pronto per lo scambio. Premi INVIO.'), findsOneWidget);

      // Click su 'Conferma Scambio (INVIO)'
      await tester.tap(find.text('Conferma Scambio (INVIO)'));
      await tester.pumpAndSettle();
      expect(state.sourceSelection, isNull);
      expect(state.targetSelections, isEmpty);
      expect(state.isDraftMode, isFalse);
      expect(find.text('Pianificazione Gantt'), findsOneWidget);

      // Riattiva bozza, imposta selezione e click su 'Annulla (ESC)'
      state.setDraftMode(true);
      await tester.pumpAndSettle();
      state.selectSource(DraftSelection(taskId: 'T1', selectedDays: {day1}));
      await tester.pumpAndSettle();
      expect(find.textContaining('Passo 2: Seleziona destinazione'), findsOneWidget);

      await tester.tap(find.text('Annulla (ESC)'));
      await tester.pumpAndSettle();
      expect(state.sourceSelection, isNull);
      expect(find.textContaining('Passo 1: Seleziona il cantiere'), findsOneWidget);
    });

    test('addSourceDaysRange accumula correttamente tutti i giorni nell intervallo', () {
      final state = DraftingState();
      final day1 = DateTime(2026, 10, 1);
      final day5 = DateTime(2026, 10, 5);

      state.addSourceDaysRange('TASK-X', day1, day5);

      expect(state.sourceSelection, isNotNull);
      expect(state.sourceSelection!.taskId, equals('TASK-X'));
      expect(state.sourceSelection!.selectedDays.length, equals(5));
      expect(state.sourceSelection!.selectedDays.contains(DateTime(2026, 10, 1)), isTrue);
      expect(state.sourceSelection!.selectedDays.contains(DateTime(2026, 10, 2)), isTrue);
      expect(state.sourceSelection!.selectedDays.contains(DateTime(2026, 10, 3)), isTrue);
      expect(state.sourceSelection!.selectedDays.contains(DateTime(2026, 10, 4)), isTrue);
      expect(state.sourceSelection!.selectedDays.contains(DateTime(2026, 10, 5)), isTrue);
    });
  });
}

class _MockSolverStateForCommit extends SolverState {
  _MockSolverStateForCommit({required super.apiService});
  bool optimizeCalled = false;

  @override
  Future<bool> optimize({
    required AppConfigState config,
    required DataState dataState,
  }) async {
    optimizeCalled = true;
    return true;
  }
}
