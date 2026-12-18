import 'schedule_improvement_service.dart';

typedef Lesson = Map<String, Object?>;

/// Searches a bounded chain of displacements. A chain succeeds only after
/// every displaced lesson has been placed again and the result passes audit.
class EjectionChainRepair {
  const EjectionChainRepair();

  List<Lesson>? repair({
    required List<Lesson> initial,
    required List<Lesson> days,
    required List<Lesson> slots,
    required bool Function(List<Lesson>) partialValid,
    required bool Function(List<Lesson>) completeValid,
    List<Lesson> locks = const [],
    int maxNodes = 3000,
    int maxMoved = 24,
    bool Function()? shouldStop,
    void Function(int)? onNode,
  }) {
    if (initial.isEmpty || maxNodes <= 0 || shouldStop?.call() == true) {
      return null;
    }
    final pending = <int>{};
    for (var i = 0; i < initial.length; i++) {
      if (shouldStop?.call() == true) return null;
      if (!partialValid([initial[i]])) pending.add(i);
    }
    final cells = [
      for (final day in days)
        if (day['is_active'] != 0)
          for (final slot in slots)
            if (slot['kind'] == 'lesson' && slot['is_available'] != 0)
              (day['id'], slot['id']),
    ];
    Iterable<Lesson> candidates(Lesson lesson) sync* {
      for (final (day, slot) in cells) {
        if (shouldStop?.call() == true) return;
        final row = {...lesson, 'day_id': day, 'slot_id': slot};
        if (partialValid([row])) yield row;
      }
    }

    return _rearrange(
      initial: initial,
      pending: pending,
      candidates: candidates,
      partialValid: partialValid,
      accept: completeValid,
      locks: locks,
      maxNodes: maxNodes,
      maxMoved: maxMoved,
      widenByDay: true,
      shouldStop: shouldStop,
      onNode: onNode,
    );
  }

  /// Places one missing lesson while preserving all existing lesson counts.
  /// [candidates] may provide a different qualified teacher for a displaced
  /// lesson. It must supply the permitted placements for the same requirement.
  List<Lesson>? insert({
    required List<Lesson> initial,
    required Lesson missing,
    required Iterable<Lesson> Function(Lesson) candidates,
    required bool Function(List<Lesson>) partialValid,
    required List<Lesson> locks,
    bool Function(List<Lesson>)? accept,
    required int maxNodes,
    required int maxMoves,
    required bool Function() shouldStop,
    void Function(int)? onNode,
  }) => _rearrange(
    initial: [...initial, missing],
    pending: {initial.length},
    candidates: candidates,
    partialValid: partialValid,
    accept: accept ?? partialValid,
    locks: locks,
    maxNodes: maxNodes,
    // The pending lesson at the root is new, so it does not count as a move.
    maxMoved: maxMoves + 1,
    widenByDay: false,
    shouldStop: shouldStop,
    onNode: onNode,
  );

  List<Lesson>? _rearrange({
    required List<Lesson> initial,
    required Set<int> pending,
    required Iterable<Lesson> Function(Lesson) candidates,
    required bool Function(List<Lesson>) partialValid,
    required bool Function(List<Lesson>) accept,
    required List<Lesson> locks,
    required int maxNodes,
    required int maxMoved,
    required bool widenByDay,
    bool Function()? shouldStop,
    void Function(int)? onNode,
  }) {
    if (maxNodes <= 0 || shouldStop?.call() == true) return null;
    final identity = ScheduleImprovementService.identity;
    final lockedKeys = locks.map(identity).toSet();
    final pinned = <int>{
      for (var i = 0; i < initial.length; i++)
        if (lockedKeys.contains(identity(initial[i]))) i,
    };
    if (!lockedKeys.every(
          pinned.map((i) => identity(initial[i])).toSet().contains,
        ) ||
        pending.any(pinned.contains) ||
        pending.length > maxMoved) {
      return null;
    }
    if (pending.isEmpty)
      return accept(initial) ? initial.map(Lesson.from).toList() : null;
    final start = <int, Lesson>{
      for (var i = 0; i < initial.length; i++)
        if (!pending.contains(i)) i: initial[i],
    };
    if (!partialValid(start.values.toList())) return null;

    final domains = <int, List<Lesson>>{};
    List<Lesson> domain(int id) =>
        domains.putIfAbsent(id, () => candidates(initial[id]).toList());
    final rootSections = pending.map((i) => initial[i]['section_id']).toSet();
    var nodes = 0;
    // Existing repair starts with same-day moves. Insertion can follow a
    // collision across weekdays from its first attempt.
    for (final scope in widenByDay ? [0, 1, 2] : [2]) {
      final limit = maxNodes * (scope + 1) ~/ 3;
      final seen = <String>{};
      bool stopped() => nodes >= limit || shouldStop?.call() == true;
      bool visit() {
        if (stopped()) return false;
        onNode?.call(++nodes);
        return true;
      }

      List<Lesson>? search(
        Map<int, Lesson> board,
        Set<int> todo,
        Set<int> committed,
      ) {
        if (!visit()) return null;
        if (todo.isEmpty) {
          final result = [for (var i = 0; i < initial.length; i++) board[i]!];
          return accept(result) ? result.map(Lesson.from).toList() : null;
        }
        if (committed.length + todo.length > maxMoved) return null;
        final fingerprint = [
          for (final id in todo.toList()..sort()) '-$id',
          for (final id in committed.toList()..sort())
            '$id:${identity(board[id]!)}',
        ].join('|');
        if (!seen.add(fingerprint)) return null;

        final id = todo.reduce(
          (a, b) => domain(a).length <= domain(b).length ? a : b,
        );
        bool movable(int other) =>
            !pinned.contains(other) &&
            !committed.contains(other) &&
            (scope != 0 || rootSections.contains(initial[other]['section_id']));
        final moves = <({Lesson lesson, Set<int> blockers, int cost})>[];
        for (final row in domain(id)) {
          if (stopped()) return null;
          final sameDay = row['day_id'] == initial[id]['day_id'];
          if (scope < 2 && !sameDay) continue;
          final blockers = board.keys
              .where((other) => _collide(row, board[other]!))
              .toSet();
          if (!blockers.every(
            (other) =>
                movable(other) &&
                (widenByDay ||
                    domain(other).any(
                      (alternate) =>
                          !_collide(row, alternate) &&
                          !pinned.any(
                            (fixed) => _collide(alternate, initial[fixed]),
                          ) &&
                          !committed.any(
                            (fixed) => _collide(alternate, board[fixed]!),
                          ),
                    )),
          )) {
            continue;
          }
          final teacherChanged =
              initial[id]['teacher_id'] != null &&
              row['teacher_id'] != initial[id]['teacher_id'];
          moves.add((
            lesson: row,
            blockers: blockers,
            cost: widenByDay
                ? blockers.length * 10 + (sameDay ? 0 : 100)
                : blockers.length * 12 +
                      (sameDay ? 0 : 4) +
                      (teacherChanged ? 3 : 0),
          ));
        }
        moves.sort((a, b) => a.cost.compareTo(b.cost));
        final deferred =
            <
              ({
                Map<int, Lesson> board,
                Set<int> todo,
                Set<int> committed,
                List<int> related,
                int limit,
              })
            >[];
        for (final move in moves) {
          if (stopped()) return null;
          final next = {...board}
            ..removeWhere((key, _) => move.blockers.contains(key));
          next[id] = move.lesson;
          final nextTodo = {...todo, ...move.blockers}..remove(id);
          final nextCommitted = {...committed, id};
          if (nextTodo.length + nextCommitted.length > maxMoved) continue;
          if (!widenByDay && !visit()) return null;
          if (partialValid(next.values.toList())) {
            final result = search(next, nextTodo, nextCommitted);
            if (result != null) return result;
            continue;
          }

          // A teacher's load or a section's daily rules can block an otherwise
          // free period. Release related lessons and put them back in the chain.
          final related =
              [
                for (final entry in next.entries)
                  if (entry.key != id &&
                      movable(entry.key) &&
                      (!widenByDay ||
                          entry.value['day_id'] == move.lesson['day_id']) &&
                      (entry.value['teacher_id'] == move.lesson['teacher_id'] ||
                          (entry.value['section_id'] ==
                                  move.lesson['section_id'] &&
                              entry.value['day_id'] == move.lesson['day_id'])))
                    entry.key,
              ]..sort(
                (a, b) => (next[a]!['day_id'] == move.lesson['day_id'] ? 0 : 1)
                    .compareTo(
                      next[b]!['day_id'] == move.lesson['day_id'] ? 0 : 1,
                    ),
              );
          final openMoves = maxMoved - nextTodo.length - nextCommitted.length;
          if (openMoves <= 0) continue;
          if (widenByDay) {
            for (final other in related) {
              if (stopped()) return null;
              final reduced = {...next}..remove(other);
              if (!partialValid(reduced.values.toList())) continue;
              final result = search(reduced, {
                ...nextTodo,
                other,
              }, nextCommitted);
              if (result != null) return result;
            }
            continue;
          }
          if (stopped()) return null;
          deferred.add((
            board: next,
            todo: nextTodo,
            committed: nextCommitted,
            related: related,
            limit: openMoves,
          ));
        }

        // Try all admissible cells with one additional release before looking
        // for larger sets at any one cell.
        for (var size = 1; size <= maxMoved; size++) {
          var hasLargerSet = false;
          for (final option in deferred) {
            if (stopped()) return null;
            if (size > option.limit || size > option.related.length) continue;
            hasLargerSet = true;
            final extra = <int>{};
            List<Lesson>? release(int start) {
              if (stopped()) return null;
              if (extra.length == size) {
                if (!visit()) return null;
                final reduced = {...option.board}
                  ..removeWhere((key, _) => extra.contains(key));
                if (!partialValid(reduced.values.toList())) return null;
                return search(reduced, {
                  ...option.todo,
                  ...extra,
                }, option.committed);
              }
              final last = option.related.length - (size - extra.length);
              for (var i = start; i <= last; i++) {
                final blocker = option.related[i];
                extra.add(blocker);
                final result = release(i + 1);
                extra.remove(blocker);
                if (result != null || stopped()) return result;
              }
              return null;
            }

            final result = release(0);
            if (result != null || stopped()) return result;
          }
          if (!hasLargerSet) break;
        }
        return null;
      }

      final result = search(start, pending, {});
      if (result != null) return result;
    }
    return null;
  }

  bool _collide(Lesson a, Lesson b) =>
      a['day_id'] == b['day_id'] &&
      a['slot_id'] == b['slot_id'] &&
      (a['section_id'] == b['section_id'] ||
          (a['teacher_id'] != null && a['teacher_id'] == b['teacher_id']) ||
          (a['room_id'] != null && a['room_id'] == b['room_id']));
}
