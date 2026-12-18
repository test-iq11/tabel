import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

enum HighsStatus {
  unavailable,
  invalid,
  limit,
  feasible,
  optimal,
  infeasible,
  cancelled,
}

/// Sparse row-wise model. All variables used by the timetable are integral.
class HighsModel {
  static const maxColumns = 30000;
  static const maxRows = 30000;
  static const maxNonzeros = 350000;
  static const infinity = 1e30;

  final cost = <double>[];
  final lower = <double>[];
  final upper = <double>[];
  final rowLower = <double>[];
  final rowUpper = <double>[];
  final starts = <int>[0];
  final indices = <int>[];
  final coefficients = <double>[];
  final hint = <int>[];

  int variable({double weight = 0, int minimum = 0, int maximum = 1}) {
    if (cost.length >= maxColumns) throw const HighsModelLimit();
    cost.add(weight);
    lower.add(minimum.toDouble());
    upper.add(maximum.toDouble());
    return cost.length - 1;
  }

  void bound(Iterable<int> variables, {int? min, int? max, String? reason}) =>
      row(
        variables.map((index) => (index, 1.0)),
        min: min,
        max: max,
        reason: reason,
      );

  void row(
    Iterable<(int, double)> terms, {
    int? min,
    int? max,
    String? reason,
  }) {
    if (rowLower.length >= maxRows) throw const HighsModelLimit();
    if (terms.isEmpty) {
      if ((min ?? 0) > 0 || (max ?? 0) < 0) {
        throw HighsEmptyDomain(
          reason ?? 'أحد القيود الإجبارية لا يملك أي توزيع ممكن.',
        );
      }
      return;
    }
    for (final (index, coefficient) in terms) {
      if (indices.length >= maxNonzeros) throw const HighsModelLimit();
      indices.add(index);
      coefficients.add(coefficient);
    }
    starts.add(indices.length);
    rowLower.add(min?.toDouble() ?? -infinity);
    rowUpper.add(max?.toDouble() ?? infinity);
  }
}

class HighsModelLimit implements Exception {
  const HighsModelLimit();
}

class HighsEmptyDomain implements Exception {
  const HighsEmptyDomain(this.reason);
  final String reason;
}

final class _NativeModel extends Struct {
  @Int32()
  external int columns;
  @Int32()
  external int rows;
  @Int32()
  external int nonzeros;
  @Int32()
  external int warmCount;
  external Pointer<Int32> starts;
  external Pointer<Int32> indices;
  external Pointer<Double> coefficients;
  external Pointer<Double> cost;
  external Pointer<Double> lower;
  external Pointer<Double> upper;
  external Pointer<Double> rowLower;
  external Pointer<Double> rowUpper;
  external Pointer<Int32> warmIndex;
  external Pointer<Double> solution;
}

final class _NativeBuffer implements Finalizable {
  _NativeBuffer(this._finalizer, int words) : base = calloc<Uint64>(words) {
    _finalizer.attach(this, base.cast(), detach: this, externalSize: words * 8);
  }

  final NativeFinalizer _finalizer;
  final Pointer<Uint64> base;

  void release() {
    _finalizer.detach(this);
    calloc.free(base);
  }
}

/// Load the packaged solver on Android and Windows. Only the test host
/// may substitute the Windows DLL, never the installed release.
class HighsNative {
  HighsNative._(DynamicLibrary library)
    : version = library.lookupFunction<Int32 Function(), int Function()>(
        'jadwali_highs_version',
      )(),
      createSession = library.lookupFunction<Uint64 Function(), int Function()>(
        'jadwali_highs_session',
      ),
      closeSession = library
          .lookupFunction<Void Function(Uint64), void Function(int)>(
            'jadwali_highs_close',
          ),
      // Windows calloc uses CoTaskMemAlloc, which cannot be freed by std::free.
      _finalizer = NativeFinalizer(
        Platform.isWindows
            ? calloc.nativeFree
            : library.lookup('jadwali_highs_free'),
      ),
      _solve = library
          .lookupFunction<
            Int32 Function(Pointer<_NativeModel>, Uint64, Int32, Int32, Int32),
            int Function(Pointer<_NativeModel>, int, int, int, int)
          >('jadwali_highs_solve');

  static final instance = _open();
  static HighsNative? _open() {
    String? path;
    if (Platform.isAndroid) {
      path = 'libjadwali_highs.so';
    } else if (Platform.isWindows) {
      if (!const bool.fromEnvironment('dart.vm.product') &&
          Platform.environment.containsKey('FLUTTER_TEST')) {
        path = Platform.environment['JADWALI_HIGHS_LIBRARY'];
      }
      path ??= p.join(
        p.dirname(Platform.resolvedExecutable),
        'jadwali_highs.dll',
      );
    } else if (Platform.isLinux) {
      path = Platform.environment['JADWALI_HIGHS_LIBRARY'];
    }
    if (path == null) return null;
    try {
      final native = HighsNative._(DynamicLibrary.open(path));
      return native.version == 11200 ? native : null;
    } on ArgumentError {
      return null;
    }
  }

  final int version;
  final int Function() createSession;

  /// Closing a running session sets its interrupt flag. The native call retains
  /// ownership of the flag until it returns, even if the Dart isolate is killed.
  final void Function(int) closeSession;
  final NativeFinalizer _finalizer;
  final int Function(Pointer<_NativeModel>, int, int, int, int) _solve;

  (HighsStatus, List<double>) solve(
    HighsModel model, {
    required int session,
    required Duration timeLimit,
    required int nodeLimit,
    bool firstFeasible = false,
  }) {
    final clock = Stopwatch()..start();
    int intWords(int length) => (length + 1) ~/ 2;
    final header = (sizeOf<_NativeModel>() + 7) ~/ 8;
    final columns = model.cost.length;
    final buffer = _NativeBuffer(
      _finalizer,
      header +
          columns * 4 +
          model.rowLower.length * 2 +
          model.coefficients.length +
          intWords(model.starts.length) +
          intWords(model.indices.length) +
          intWords(model.hint.length),
    );
    try {
      var offset = header;
      Pointer<Uint64> take(int words) {
        final pointer = buffer.base + offset;
        offset += words;
        return pointer;
      }

      Pointer<Int32> ints(List<int> values) =>
          take(intWords(values.length)).cast<Int32>()
            ..asTypedList(values.length).setAll(0, values);
      Pointer<Double> doubles(List<double> values) =>
          take(values.length).cast<Double>()
            ..asTypedList(values.length).setAll(0, values);
      final data = buffer.base.cast<_NativeModel>();
      final solution = take(columns).cast<Double>();
      data.ref
        ..columns = columns
        ..rows = model.rowLower.length
        ..nonzeros = model.indices.length
        ..warmCount = model.hint.length
        ..starts = ints(model.starts)
        ..indices = ints(model.indices)
        ..coefficients = doubles(model.coefficients)
        ..cost = doubles(model.cost)
        ..lower = doubles(model.lower)
        ..upper = doubles(model.upper)
        ..rowLower = doubles(model.rowLower)
        ..rowUpper = doubles(model.rowUpper)
        ..warmIndex = model.hint.isEmpty ? nullptr : ints(model.hint)
        ..solution = solution;
      final millis = (timeLimit - clock.elapsed).inMilliseconds.clamp(0, 20000);
      if (millis == 0) return (HighsStatus.limit, const <double>[]);
      final result = _solve(
        data,
        session,
        millis,
        nodeLimit.clamp(1, 2000000),
        firstFeasible ? 1 : 0,
      );
      final status = switch (result) {
        0 => HighsStatus.limit,
        1 => HighsStatus.feasible,
        2 => HighsStatus.optimal,
        3 => HighsStatus.infeasible,
        4 => HighsStatus.cancelled,
        _ => HighsStatus.invalid,
      };
      return (
        status,
        switch (status) {
          HighsStatus.feasible ||
          HighsStatus.optimal => solution.asTypedList(columns).toList(),
          _ => const <double>[],
        },
      );
    } finally {
      buffer.release();
    }
  }
}
