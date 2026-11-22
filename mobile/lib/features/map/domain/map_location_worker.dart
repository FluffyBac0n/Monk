import 'dart:async';
import 'dart:isolate';

import '../../elevation/domain/route_point.dart';
import '../../stages/domain/stage.dart';
import '../../trail/domain/trail_direction.dart';
import 'map_location_context.dart';

/// Owns one route snapshot in a worker isolate. Only GPS fixes cross the port
/// after startup; callers retain their existing stale-result/camera safeguards.
class MapLocationWorker {
  MapLocationWorker({
    required this.points,
    required this.stages,
    required this.direction,
  });
  final List<RoutePoint> points;
  final List<TrailStage> stages;
  final TrailDirection direction;
  final _results = ReceivePort();
  final _errors = ReceivePort();
  final _exits = ReceivePort();
  final _port = Completer<SendPort>();
  final _requests = <int, Completer<MapLocationContext>>{};
  Future<void>? _starting;
  Isolate? _isolate;
  bool _closed = false;
  int _nextId = 0;

  bool matches(
    List<RoutePoint> points,
    List<TrailStage> stages,
    TrailDirection direction,
  ) =>
      !_closed &&
      identical(this.points, points) &&
      identical(this.stages, stages) &&
      this.direction == direction;

  Future<void> _start() async {
    _results.listen((message) {
      if (message is SendPort) {
        if (!_port.isCompleted) _port.complete(message);
      } else if (message is (int, MapLocationContext)) {
        _requests.remove(message.$1)?.complete(message.$2);
      } else if (message is (int, String)) {
        _requests.remove(message.$1)?.completeError(StateError(message.$2));
      }
    });
    _errors.listen((_) => dispose());
    _exits.listen((_) => dispose());
    try {
      final isolate = await Isolate.spawn(
        _locationMain,
        (
          reply: _results.sendPort,
          points: points,
          stages: stages,
          direction: direction,
        ),
        onError: _errors.sendPort,
        onExit: _exits.sendPort,
      );
      if (_closed) {
        isolate.kill(priority: Isolate.immediate);
      } else {
        _isolate = isolate;
      }
    } catch (_) {
      dispose();
      rethrow;
    }
  }

  Future<MapLocationContext> calculate({
    required double latitude,
    required double longitude,
    required double accuracyM,
  }) async {
    if (_closed) throw StateError('Location worker is closed');
    // Listen to the handshake before starting, including startup failures.
    final ready = _port.future;
    _starting ??= _start();
    await _starting;
    final port = await ready;
    if (_closed) throw StateError('Location worker is closed');
    final id = _nextId++;
    final result = Completer<MapLocationContext>();
    _requests[id] = result;
    port.send((id, latitude, longitude, accuracyM));
    return result.future;
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _isolate?.kill(priority: Isolate.immediate);
    // Complete a pending handshake without leaving an unobserved error future.
    if (!_port.isCompleted) _port.complete(_results.sendPort);
    for (final result in _requests.values) {
      result.completeError(StateError('Location worker is closed'));
    }
    _requests.clear();
    _results.close();
    _errors.close();
    _exits.close();
  }
}

void _locationMain(
  ({
    SendPort reply,
    List<RoutePoint> points,
    List<TrailStage> stages,
    TrailDirection direction,
  })
  route,
) {
  final requests = ReceivePort();
  route.reply.send(requests.sendPort);
  requests.listen((message) {
    final (id, latitude, longitude, accuracyM) =
        message as (int, double, double, double);
    try {
      final result = calculateMapLocationContext((
        latitude: latitude,
        longitude: longitude,
        accuracyM: accuracyM,
        points: route.points,
        stages: route.stages,
        direction: route.direction,
      ));
      route.reply.send((id, result));
    } catch (error) {
      route.reply.send((id, error.toString()));
    }
  });
}
