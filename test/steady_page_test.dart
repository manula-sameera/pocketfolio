import 'package:flutter_test/flutter_test.dart';
import 'package:pocketfolio/engine/page_finder.dart';
import 'package:pocketfolio/engine/page_image.dart';
import 'package:pocketfolio/scan/steady_page.dart';

FoundPage page(double shift, {bool certain = true}) => (
  corners: [Corner(0.1 + shift, 0.1), Corner(0.8 + shift, 0.1), Corner(0.8 + shift, 0.9), Corner(0.1 + shift, 0.9)],
  certain: certain,
);

void main() {
  late SteadyPage steady;
  var now = Duration.zero;

  /// Feeds [frames], 200 ms apart. Returns the number of the frame that asked for a photo, or null.
  int? feed(Iterable<FoundPage?> frames) {
    for (final (i, frame) in frames.indexed) {
      now += const Duration(milliseconds: 200);
      if (steady.add(frame, now).take) return i;
    }
    return null;
  }

  setUp(() {
    steady = SteadyPage();
    now = Duration.zero;
  });

  test('takes a page that stays still, with a little shake', () {
    expect(feed([for (var i = 0; i < 10; i++) page(i.isEven ? 0 : 0.01)]), 5);
  });

  test('does not take a moving, doubtful or missing page', () {
    expect(feed([for (var i = 0; i < 20; i++) page(i * 0.01)]), isNull);
    expect(feed([for (var i = 0; i < 20; i++) page(0, certain: false)]), isNull);
    expect(feed(List.filled(20, null)), isNull);
  });

  test('one slow gap between frames is not enough', () {
    expect(steady.add(page(0), Duration.zero).take, isFalse);
    expect(steady.add(page(0), const Duration(seconds: 3)).take, isFalse);
  });

  test('does not take the same page twice', () {
    expect(feed(List.filled(10, page(0))), isNotNull);
    steady.photoTaken(page(0).corners);
    expect(feed(List.filled(20, page(0.02))), isNull);
    // One missed frame does not mean that the page is gone.
    expect(feed([null, ...List.filled(20, page(0))]), isNull);
    expect(steady.add(page(0), now).advice, CameraAdvice.next);
  });

  test('takes the next page after the last one moved or went away', () {
    for (final change in [
      [page(0.15)],
      [null, null, null],
    ]) {
      steady.photoTaken(page(0).corners);
      feed(change);
      expect(feed(List.filled(10, page(0))), isNotNull);
    }
  });
}
