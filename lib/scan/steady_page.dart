import '../engine/page_finder.dart';
import '../engine/page_image.dart';

enum CameraAdvice { searching, unsure, hold, next }

/// Decides from the camera's frames when to take a photo by itself.
///
/// A page must be certain and stay in place for [holdFor]. After a photo, the page must move or go away first,
/// so that the same page is not taken twice.
class SteadyPage {
  SteadyPage({this.holdFor = const Duration(milliseconds: 900)});

  final Duration holdFor;

  /// How far a corner may move, as a share of the picture, and still count as steady.
  static const _still = 0.025;
  static const _moved = 0.12;
  static const _framesWithoutPage = 3;

  PageCorners? _anchor;
  Duration _since = Duration.zero;
  int _steadyFrames = 0;
  PageCorners? _taken;
  int _missing = 0;

  /// Takes in one frame seen at time [now]. The photo is due when `take` is true.
  ({CameraAdvice advice, bool take}) add(FoundPage? found, Duration now) {
    if (_taken case final taken?) {
      _missing = found == null ? _missing + 1 : 0;
      final gone = _missing >= _framesWithoutPage || (found != null && _distance(found.corners, taken) > _moved);
      if (!gone) return (advice: CameraAdvice.next, take: false);
      _taken = null;
    }
    if (found == null || !found.certain) {
      _anchor = null;
      return (advice: found == null ? CameraAdvice.searching : CameraAdvice.unsure, take: false);
    }
    if (_anchor == null || _distance(found.corners, _anchor!) > _still) {
      _anchor = found.corners;
      _since = now;
      _steadyFrames = 0;
    }
    _steadyFrames++;
    return (advice: CameraAdvice.hold, take: _steadyFrames >= 3 && now - _since >= holdFor);
  }

  /// Call after any photo, also one the user took. [corners] is where the page was, if it was seen.
  void photoTaken(PageCorners? corners) {
    _taken = corners;
    _missing = 0;
    _anchor = null;
  }

  static double _distance(PageCorners a, PageCorners b) {
    var most = 0.0;
    for (var i = 0; i < 4; i++) {
      final distance = a[i].distanceTo(b[i]);
      if (distance > most) most = distance;
    }
    return most;
  }
}

/// Turns corners found in a camera frame to match the upright photo. [degrees] is clockwise.
PageCorners uprightCorners(PageCorners corners, int degrees) {
  final turns = degrees ~/ 90 % 4;
  final turned = [
    for (final c in corners)
      switch (turns) {
        1 => Corner(1 - c.y, c.x),
        2 => Corner(1 - c.x, 1 - c.y),
        3 => Corner(c.y, 1 - c.x),
        _ => c,
      },
  ];
  // The corner that is now at the top left was [turns] places earlier in the list.
  return [for (var i = 0; i < 4; i++) turned[(i - turns) % 4]];
}
