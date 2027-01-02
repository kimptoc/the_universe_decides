import 'package:flutter_test/flutter_test.dart';
import 'package:polyhedral_dice/polyhedral_dice.dart';
import 'package:theuniversedecides/dice/dice_close_up.dart';
import 'package:vector_math/vector_math.dart' as vm;

void main() {
  final camera = diceCamera();
  final usualDistance = camera.position.distanceTo(camera.target);

  CloseUpShot shot(int count, double aspect) => closeUpShot(
    count: count,
    aspect: aspect,
    fovRadiansY: camera.fovRadiansY,
  );

  test('one to five dice look clearly larger on any screen', () {
    for (final aspect in [0.8, 1.0, 1.9]) {
      for (var count = 1; count <= 5; count++) {
        expect(
          shot(count, aspect).distance,
          lessThan(usualDistance / (count <= 2 ? 2 : 1.5)),
          reason: '$count dice at $aspect',
        );
      }
    }
  });

  test('a crowd of dice would not look larger, so it is left alone', () {
    expect(shot(100, 1).distance, greaterThan(usualDistance));
  });

  test('dice are laid out in reading order around the center', () {
    expect(closeUpSlot(0, 1, 1), (0, 0));
    expect(closeUpSlot(0, 3, 2), (0.75, -0.75));
    expect(closeUpSlot(1, 3, 2), (-0.75, -0.75));
    expect(closeUpSlot(2, 3, 2), (0, 0.75));
  });

  test('a leaning die is leveled without changing its result', () {
    for (final body in DieBody.values) {
      final model = DieModel.of(body);
      for (var step = 0; step < 20; step++) {
        final lean = vm.Matrix4.identity()
          ..rotateX(step * 0.7)
          ..rotateZ(step * 1.3);
        final rotation = lean.getRotation();
        double heightOf(vm.Matrix3 pose, int i) =>
            pose.transformed(model.axis(i)).y;
        int topOf(vm.Matrix3 pose) => [
          for (var i = 0; i < model.featureCount; i++) i,
        ].reduce((a, b) => heightOf(pose, a) >= heightOf(pose, b) ? a : b);

        final turn = levelingTurn(rotation, body);
        final level =
            ((vm.Matrix4.identity()..rotate(turn.axis, turn.angle))
                  ..multiply(lean))
                .getRotation();
        final top = topOf(rotation);
        expect(topOf(level), top, reason: '$body at step $step');
        expect(heightOf(level, top), closeTo(1, 1e-4));
      }
    }
  });
}
