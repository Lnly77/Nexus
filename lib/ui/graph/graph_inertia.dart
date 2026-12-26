import 'dart:math' as math;

import 'package:flutter/widgets.dart';

class GraphInertia {
  static const _friction = 5.5;
  static const _stopSpeed = 10.0;

  static Offset displacement(Offset velocity, Duration elapsed) {
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (seconds <= 0) return Offset.zero;
    final decay = math.exp(-_friction * seconds);
    return velocity * ((1 - decay) / _friction);
  }

  static Offset decay(Offset velocity, Duration elapsed) {
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (seconds <= 0) return velocity;
    final next = velocity * math.exp(-_friction * seconds);
    return next.distance < _stopSpeed ? Offset.zero : next;
  }
}
