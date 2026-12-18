import 'auto_scheduler_service.dart';
import 'complete_schedule_solver.dart';
import 'lns_rescue_service.dart';
import 'mandatory_period_capacity.dart';
import 'section_time_domain_flow.dart';
import 'schedule_improvement_service.dart';
import 'schedule_chain_completion.dart';
import 'highs/highs_schedule_service.dart';

/// One local pipeline. A seed guides search but only explicit pins constrain it.
/// Each strategy shares a bounded attempt; exhaustion of time is never a proof.
class UnifiedScheduleService {
  const UnifiedScheduleService();

  SchedulerResult generate({
    required Map<String, Object?> input,
    int nodeLimit = 600000,
    Duration timeLimit = const Duration(seconds: 60),
    bool deepSearch = false,
    int attempt = 0,
    int? highsSession,
    void Function(Map<String, Object?> event)? onProgress,
  }) {
    if (deepSearch) {
      return _completeWithChains(
        input,
        timeLimit,
        nodeLimit,
        attempt,
        highsSession,
        onProgress,
      );
    }
    final clock = Stopwatch()..start();
    final requested = _rows(input['requirements'])
        .fold<int>(0, (sum, row) => sum + _n(row['weekly_lessons']));
    List<Map<String, Object?>> rows(String key) => _rows(input[key]);
    Duration remaining() => timeLimit - clock.elapsed;
    void publish(
      List<Map<String, Object?>> board,
      String phase,
      int nodes, {
      bool native = false,
    }) => onProgress?.call({
      'phase': phase,
      'placements': board,
      'bestCount': board.length,
      'requestedCount': requested,
      'exploredNodes': nodes,
      if (native) 'engine': 'highs',
    });
    final initial = rows('initialPlacements');
    if (initial.length == requested &&
        ScheduleImprovementService.valid(input, initial) &&
        ScheduleImprovementService.validPartial(input, initial)) {
      publish(initial, 'done', 0);
      return SchedulerResult(
        placements: initial,
        requestedCount: requested,
        exploredNodes: 0,
        unscheduled: const [],
        searchLimitReached: false,
      );
    }
    final shortages = const MandatoryPeriodCapacity().inspect(input);
    if (shortages.isNotEmpty) {
      final safe = ScheduleImprovementService.retainValidSeed(input);
      publish(safe, 'infeasible', 0);
      return SchedulerResult(
        placements: safe,
        requestedCount: requested,
        exploredNodes: 0,
        searchLimitReached: false,
        provenInfeasible: true,
        unscheduled: shortages
            .map(
              (r) =>
                  '${r['dayName']}، ${r['slotName']}: تحتاج ${r['required']} شعب إلى معلمين متزامنين؛ المتاح وفق القيود ${r['capacity']} فقط.',
            )
            .toList(),
      );
    }
    // Detect a section-level Hall shortage before launching an expensive search.
    // Max-flow is a necessary bound only: success does not claim feasibility.
    final sectionShortages = const SectionTimeDomainFlow().inspect(input);
    if (sectionShortages.isNotEmpty) {
      final safe = ScheduleImprovementService.retainValidSeed(input);
      publish(safe, 'infeasible', 0);
      return SchedulerResult(
        placements: safe,
        requestedCount: requested,
        exploredNodes: 0,
        searchLimitReached: false,
        provenInfeasible: true,
        unscheduled: sectionShortages.map((r) => r.message).toList(),
      );
    }
    // Repair the saved week before rebuilding. This attempt searches up to
    // six changed subject positions and can reassign teachers in any cell.
    // Reserve half of the remaining time for rebuilding and unrestricted
    // search. A nearly complete draft does not make its neighborhood feasible.
    const nearbyMoveLimit = 6;
    final nearlyComplete = requested > 0 && initial.length * 4 >= requested * 3;
    if (nearlyComplete && remaining() > Duration.zero) {
      final repair = const CompleteScheduleSolver().solve(
        input: input,
        timeLimit: Duration(
          microseconds: (remaining().inMicroseconds ~/ 2).clamp(1, 4000000),
        ),
        nodeLimit: nodeLimit,
        maxMovedLessons: nearbyMoveLimit,
      );
      if (repair.complete) {
        publish(repair.placements, 'constraint_search', repair.exploredNodes);
        return SchedulerResult(
          placements: repair.placements,
          requestedCount: requested,
          exploredNodes: repair.exploredNodes,
          unscheduled: const [],
          searchLimitReached: false,
        );
      }
    }
    var nativeTried = false;
    SchedulerResult? tryHighs(List<Map<String, Object?>> hint) {
      final session = highsSession;
      if (session == null || nativeTried) return null;
      final millis = (remaining().inMilliseconds ~/ 5).clamp(0, 4000);
      if (millis < 250) return null;
      nativeTried = true;
      final result = const HighsScheduleService().solve(
        {
          ...input,
          'initialPlacements': hint,
          'comparisonPlacements': input['comparisonPlacements'] ?? initial,
        },
        timeLimit: Duration(milliseconds: millis),
        nodeLimit: (nodeLimit ~/ 10).clamp(1, 30000),
        session: session,
        maxChangedSavedLessons: nearlyComplete ? nearbyMoveLimit : null,
      );
      // The native adapter has already applied both independent audit gates.
      // All other statuses go back to Dart, including structural disagreement,
      // a missing library, and mathematical infeasibility (for diagnostics).
      if (!result.complete) return null;
      publish(result.placements, 'constraint_search', 0, native: true);
      return SchedulerResult(
        placements: result.placements,
        requestedCount: requested,
        exploredNodes: 0,
        unscheduled: const [],
        searchLimitReached: false,
      );
    }

    // Fit the strongest measured use case into the current time budget:
    // when repairing/completing a substantial draft, preserve it as a hint
    // before the broader Dart heuristic might replace it.
    if (requested > 0 && initial.length * 2 >= requested) {
      final native = tryHighs(initial);
      if (native != null) return native;
    }
    // Reserve a meaningful share for the complete search. Previously the
    // heuristic could consume 100% and starve that fallback entirely.
    final heuristicBudget = Duration(
      microseconds: (remaining().inMicroseconds * 55 ~/ 100)
          .clamp(1, 300000000)
          .toInt(),
    );
    final heuristic = AutoSchedulerService(nodeLimit: nodeLimit).generate(
      sections: rows('sections'),
      requirements: rows('requirements'),
      teachers: rows('teachers'),
      qualifications: rows('qualifications'),
      teacherGrades: rows('teacherGrades'),
      teacherSubjectGrades: rows('teacherSubjectGrades'),
      subjectBlockedSlots: rows('subjectBlockedSlots'),
      days: rows('days'),
      slots: rows('slots'),
      teacherAvailability: _rows(
        input['teacherAvailability'] ?? input['availability'],
      ),
      initialPlacements: rows('initialPlacements'),
      lockedPlacements: rows('lockedPlacements'),
      subjectPreferences: rows('subjectPreferences'),
      feasibilityOnly: true,
      timeLimit: remaining() > Duration.zero ? heuristicBudget : Duration.zero,
      onProgress: onProgress,
    );
    var best = heuristic;
    bool validated(SchedulerResult r) =>
        r.complete &&
        ScheduleImprovementService.valid(input, r.placements) &&
        ScheduleImprovementService.validPartial(input, r.placements);
    if (validated(best) || best.provenInfeasible) return best;
    // Defensive boundary: no engine may promote an unverified full board.
    if (!ScheduleImprovementService.validPartial(input, best.placements) ||
        best.complete) {
      best = SchedulerResult(
        placements: ScheduleImprovementService.retainValidSeed(input),
        unscheduled: const ['لم يُعثر بعد على جدول كامل صالح.'],
        requestedCount: requested,
        exploredNodes: best.exploredNodes,
        searchLimitReached: true,
      );
    }
    final native = tryHighs(best.placements);
    if (native != null) return native;
    if (remaining() > Duration.zero && best.placements.isNotEmpty) {
      publish(best.placements, 'rescuing', best.exploredNodes);
      final rescued = const LnsRescueService().rescue(
        input: input,
        seed: best,
        nodeLimit: (nodeLimit ~/ 3).clamp(1, 300000).toInt(),
        // Keep at least two thirds of the remaining time for the unrestricted
        // exact solver. A neighborhood attempt must never starve that fallback.
        timeLimit: Duration(
          microseconds: (remaining().inMicroseconds ~/ 3)
              .clamp(1, 15000000)
              .toInt(),
        ),
        onImproved: (candidate, round) {
          if (ScheduleImprovementService.validPartial(
            input,
            candidate.placements,
          )) {
            publish(candidate.placements, 'rescuing', candidate.exploredNodes);
          }
        },
      );
      if (validated(rescued)) return rescued;
      if ((rescued.placements.length > best.placements.length ||
              (rescued.placements.length == best.placements.length &&
                  rescued.exploredNodes > best.exploredNodes)) &&
          ScheduleImprovementService.validPartial(input, rescued.placements)) {
        best = rescued;
      }
    }
    if (remaining() > Duration.zero) {
      publish(best.placements, 'constraint_search', best.exploredNodes);
      final exactBudget = remaining();
      final exact = const CompleteScheduleSolver().solve(
        input: {...input, 'initialPlacements': best.placements},
        timeLimit: exactBudget > Duration.zero ? exactBudget : remaining(),
        nodeLimit: nodeLimit,
        onProgress: (board, nodes) {
          if (board.length > best.placements.length &&
              ScheduleImprovementService.validPartial(input, board)) {
            best = SchedulerResult(
              placements: board,
              requestedCount: requested,
              unscheduled: const ['لم يكتمل البحث بعد.'],
              exploredNodes: nodes,
              searchLimitReached: true,
            );
            publish(board, 'constraint_search', nodes);
          }
        },
      );
      if (exact.complete &&
          ScheduleImprovementService.valid(input, exact.placements) &&
          ScheduleImprovementService.validPartial(input, exact.placements)) {
        return SchedulerResult(
          placements: exact.placements,
          unscheduled: const [],
          requestedCount: requested,
          exploredNodes: best.exploredNodes + exact.exploredNodes,
          searchLimitReached: false,
        );
      }
      if (exact.provenInfeasible) {
        return SchedulerResult(
          placements: best.placements,
          unscheduled: [exact.reason],
          requestedCount: requested,
          exploredNodes: best.exploredNodes + exact.exploredNodes,
          searchLimitReached: false,
          provenInfeasible: true,
        );
      }
      if (exact.placements.length > best.placements.length &&
          ScheduleImprovementService.validPartial(input, exact.placements)) {
        best = SchedulerResult(
          placements: exact.placements,
          unscheduled: const ['لم يكتمل البحث بعد.'],
          requestedCount: requested,
          exploredNodes: best.exploredNodes + exact.exploredNodes,
          searchLimitReached: true,
        );
      }
    }
    return SchedulerResult(
      placements: best.placements,
      unscheduled: [
        ..._remainingLessons(input, best.placements, heuristic),
        'انتهت المحاولة المحدودة؛ لم تثبت استحالة التوزيع.',
      ],
      dailySpreadIssues: best.dailySpreadIssues,
      requestedCount: requested,
      exploredNodes: best.exploredNodes,
      searchLimitReached: true,
    );
  }

  SchedulerResult _completeWithChains(
    Map<String, Object?> input,
    Duration timeLimit,
    int nodeLimit,
    int attempt,
    int? highsSession,
    void Function(Map<String, Object?>)? onProgress,
  ) {
    final clock = Stopwatch()..start();
    final requested = _rows(input['requirements'])
        .fold<int>(0, (sum, row) => sum + _n(row['weekly_lessons']));
    var best = ScheduleImprovementService.retainValidSeed(input);
    var explored = 0;
    var moves = 3;
    var warmIssues = const <String>[];
    var proven = false;

    Duration remaining() => timeLimit - clock.elapsed;
    Duration phaseBudget(int share, Duration cap) => Duration(
      microseconds: (remaining().inMicroseconds * share ~/ 100).clamp(
        0,
        cap.inMicroseconds,
      ),
    );
    bool complete(List<Map<String, Object?>> entries) =>
        entries.length == requested &&
        ScheduleImprovementService.valid(input, entries);
    bool finished = complete(best);
    void publish(String phase, [int currentNodes = 0]) => onProgress?.call({
      'phase': phase,
      'placements': best,
      'bestCount': best.length,
      'requestedCount': requested,
      'exploredNodes': explored + currentNodes,
      if (phase == 'deep_chain') 'maxChainMoves': moves,
    });

    void consider(List<Map<String, Object?>> board) {
      if (board.length < best.length ||
          (board.length == best.length && board.length < requested))
        return;
      if (!ScheduleImprovementService.keepsLocks(input, board) ||
          !ScheduleImprovementService.validPartial(input, board))
        return;
      final solved = complete(board);
      if (board.length > best.length || solved) {
        best = board;
        finished = solved;
      }
    }

    void chains(int depth, Duration budget, int nodeShare) {
      final nodes = (nodeLimit - explored) * nodeShare ~/ 100;
      if (finished || best.isEmpty || budget <= Duration.zero || nodes <= 0)
        return;
      moves = depth;
      final phaseClock = Stopwatch()..start();
      publish('deep_chain');
      var used = 0;
      final board = const ScheduleChainCompletion().complete(
        input: input,
        draft: best,
        maxMoves: depth,
        nodeLimit: nodes,
        shouldStop: () =>
            remaining() <= Duration.zero || phaseClock.elapsed >= budget,
        onProgress: (count) => used = count,
        onImproved: (candidate, count) {
          // The chain has restored every displaced lesson before publishing.
          best = candidate;
          publish('deep_chain', count);
        },
      );
      explored += used;
      best = board;
      finished = complete(board);
    }

    publish('deep_start');
    final startDepth = attempt.isOdd ? 5 : 3;
    chains(startDepth, phaseBudget(15, const Duration(seconds: 12)), 12);
    chains(startDepth + 5, phaseBudget(20, const Duration(seconds: 24)), 18);

    if (!finished && remaining() > Duration.zero && explored < nodeLimit) {
      publish('deep_rebuild');
      final before = explored;
      final warm = generate(
        input: {...input, 'initialPlacements': best},
        nodeLimit: ((nodeLimit - explored) ~/ 3).clamp(1, nodeLimit),
        timeLimit: phaseBudget(30, const Duration(seconds: 28)),
        highsSession: highsSession,
        onProgress: (event) {
          consider(_rows(event['placements']));
          publish('deep_rebuild', _n(event['exploredNodes']));
        },
      );
      explored = before + warm.exploredNodes;
      consider(warm.placements);
      proven = warm.provenInfeasible && !finished;
      warmIssues = warm.unscheduled;
    }

    // Revisit the chain search after rebuilding gave it a different draft.
    if (!proven)
      chains(startDepth + 11, phaseBudget(30, const Duration(seconds: 35)), 18);
    for (var pass = 0; pass < 2 && !finished && !proven; pass++) {
      final remainingNodes = nodeLimit - explored;
      if (remainingNodes <= 0 || remaining() <= Duration.zero) break;
      final reuseDraft = (pass + attempt).isEven;
      final phase = reuseDraft ? 'deep_constraint_search' : 'deep_diversified';
      publish(phase);
      final exact = const CompleteScheduleSolver().solve(
        input: {
          ...input,
          'initialPlacements': reuseDraft ? best : <Map<String, Object?>>[],
        },
        timeLimit: pass == 0 ? phaseBudget(65, timeLimit) : remaining(),
        nodeLimit: pass == 0
            ? (remainingNodes * 65 ~/ 100).clamp(1, remainingNodes)
            : remainingNodes,
        branchSeed: reuseDraft ? 0 : attempt + 1,
        onProgress: (board, nodes) {
          consider(board);
          publish(phase, nodes);
        },
      );
      explored += exact.exploredNodes;
      consider(exact.placements);
      if (exact.provenInfeasible && !finished) {
        proven = true;
        warmIssues = [exact.reason];
      }
    }
    publish(proven ? 'infeasible' : 'done');
    return SchedulerResult(
      placements: best,
      requestedCount: requested,
      exploredNodes: explored,
      unscheduled: finished
          ? const []
          : [
              ...ScheduleImprovementService.missingLessons(input, best),
              if (proven) ...warmIssues else 'انتهت المحاولة الحالية. لا يزال من الممكن أن تسمح القيود بحل كامل.',
            ],
      searchLimitReached: !finished && !proven,
      provenInfeasible: proven,
    );
  }

  Iterable<String> _remainingLessons(
    Map<String, Object?> input,
    List<Map<String, Object?>> board,
    SchedulerResult heuristic,
  ) sync* {
    if (identical(heuristic.placements, board)) {
      yield* heuristic.unscheduled;
      return;
    }
    final counts = <(int, int), int>{};
    for (final lesson in board) {
      final key = (_n(lesson['section_id']), _n(lesson['subject_id']));
      counts.update(key, (count) => count + 1, ifAbsent: () => 1);
    }
    for (final req in _rows(input['requirements'])) {
      final key = (_n(req['section_id']), _n(req['subject_id']));
      final count = counts[key] ?? 0;
      final demand = _n(req['weekly_lessons']);
      if (count >= demand) continue;
      final grade = '${req['grade_name'] ?? ''}'.trim();
      final section = req['section_name'] ?? key.$1;
      final subject = req['subject_name'] ?? 'المادة ${key.$2}';
      yield '${grade.isEmpty ? '' : '$grade، '}الشعبة $section، $subject: المتبقي ${demand - count} من $demand. راجع إتاحة المعلمين ومنع الفترات وحدود النصاب.';
    }
  }
}

List<Map<String, Object?>> _rows(Object? value) => value is List
    ? value.map((row) => Map<String, Object?>.from(row as Map)).toList()
    : [];
int _n(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
