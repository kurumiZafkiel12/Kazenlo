import 'dart:collection';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/widgets.dart';

enum VisualPreference {
  auto('自动'),
  full('完整玻璃效果'),
  simple('简化效果');

  const VisualPreference(this.label);
  final String label;

  bool useGlass({required bool constrained}) => switch (this) {
    auto => !constrained,
    full => true,
    simple => false,
  };
}

bool lowCapacity({required int? memoryBytes, required int processors}) =>
    processors <= 2 ||
    (memoryBytes != null && memoryBytes <= 4 * 1024 * 1024 * 1024);

Future<bool> detectLowCapacity() async {
  int? memoryBytes;
  try {
    if (Platform.isLinux || Platform.isAndroid) {
      final memory = await File('/proc/meminfo').readAsString();
      final match = RegExp(
        r'^MemTotal:\s+(\d+)\s+kB',
        multiLine: true,
      ).firstMatch(memory);
      if (match != null) memoryBytes = int.parse(match.group(1)!) * 1024;
      if (Platform.isLinux) {
        // In a container /proc/meminfo can report the host's capacity.
        for (final path in const [
          '/sys/fs/cgroup/memory.max',
          '/sys/fs/cgroup/memory/memory.limit_in_bytes',
        ]) {
          try {
            final limit = int.tryParse(
              (await File(path).readAsString()).trim(),
            );
            if (limit != null &&
                limit > 0 &&
                (memoryBytes == null || limit < memoryBytes)) {
              memoryBytes = limit;
            }
          } on FileSystemException {
            // No limit exposed at this mount.
          }
        }
      }
    } else if (Platform.isWindows) {
      final getMemory = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<
            Int32 Function(Pointer<Uint64>),
            int Function(Pointer<Uint64>)
          >('GetPhysicallyInstalledSystemMemory');
      final memory = calloc<Uint64>();
      try {
        if (getMemory(memory) != 0) memoryBytes = memory.value * 1024;
      } finally {
        calloc.free(memory);
      }
    }
  } on Exception {
    // Unknown memory: use processor count and live frame timings instead.
  } on ArgumentError {
    // The Windows API may not be available in every environment.
  }
  return lowCapacity(
    memoryBytes: memoryBytes,
    processors: Platform.numberOfProcessors,
  );
}

/// Count actual rendered frames only. Idle gaps cannot accrue strikes; use
/// several hundred milliseconds of samples before latching Auto to Simple.
class FrameBudget {
  static const _window = 48;
  final _samples = Queue<({int time, bool missed})>();
  int _misses = 0;

  void reset() {
    _samples.clear();
    _misses = 0;
  }

  bool record({
    required int timestampUs,
    required int workUs,
    required int budgetUs,
  }) {
    if (_samples.isNotEmpty && timestampUs - _samples.last.time > 250000) {
      reset();
    }
    // Small amount of slack for timer jitter near the refresh interval.
    final missed = workUs > budgetUs * 1.10;
    _samples.addLast((time: timestampUs, missed: missed));
    if (missed) _misses++;
    if (_samples.length > _window && _samples.removeFirst().missed) _misses--;
    return _samples.length == _window &&
        timestampUs - _samples.first.time >= 500000 &&
        _misses >= 18;
  }
}

class WorkspaceVisuals extends InheritedWidget {
  const WorkspaceVisuals({
    required this.glass,
    required this.compact,
    super.key,
    required super.child,
  });

  final bool glass;
  final bool compact;
  bool get blur => glass && !compact;

  static WorkspaceVisuals? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WorkspaceVisuals>();

  @override
  bool updateShouldNotify(WorkspaceVisuals oldWidget) =>
      glass != oldWidget.glass || compact != oldWidget.compact;
}
