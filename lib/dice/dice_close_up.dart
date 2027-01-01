import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/widgets.dart' show Element, Size;
import 'package:flutter_scene/scene.dart';
import 'package:polyhedral_dice/polyhedral_dice.dart';
import 'package:vector_math/vector_math.dart' as vm;

/// Distance between the centers of gathered dice. The widest die, a d4,
/// measures about 1.4.
const _spacing = 1.5;

/// Room kept around the centers of the outer dice.
const _reach = 0.85;

/// Share of the view's height, at the bottom, left to the result text.
const _captionShare = 0.24;

/// Closest the camera gets, so a single die does not fill the whole view.
const _minDistance = 3.8;

/// How far the top of a die rises toward the camera above its center.
const _dieHeight = 0.7;

/// Where the close-up looks: almost straight down, so the face that gives the
/// result is the one seen best.
final _forward = vm.Vector3(0, -1, -0.15).normalized();

/// A camera looking at [target] from [distance] away.
typedef CloseUpShot = ({int columns, double distance, vm.Vector3 target});

/// Frames [count] dice, gathered in a grid, as large as they fit a view of
/// [aspect] (width / height).
CloseUpShot closeUpShot({
  required int count,
  required double aspect,
  required double fovRadiansY,
}) {
  final spread = math.tan(fovRadiansY / 2);
  var columns = 1;
  var distance = double.infinity;
  for (var candidate = 1; candidate <= count; candidate++) {
    final rows = (count / candidate).ceil();
    final halfWidth = (candidate - 1) / 2 * _spacing + _reach;
    final halfDepth = (rows - 1) / 2 * _spacing + _reach;
    final fit =
        math.max(
          halfWidth / (spread * aspect),
          halfDepth / (spread * (1 - _captionShare)),
        ) +
        _dieHeight;
    if (fit < distance) {
      columns = candidate;
      distance = fit;
    }
  }
  distance = math.max(distance, _minDistance);
  // Looking below the dice lifts them clear of the result text.
  final down = vm.Vector3(0, _forward.z, -_forward.y);
  return (
    columns: columns,
    distance: distance,
    target: down * (distance * spread * _captionShare),
  );
}

/// Where die [index] of [count] goes on the table, in reading order. The table
/// is seen with its x axis pointing left.
(double, double) closeUpSlot(int index, int count, int columns) {
  final rows = (count / columns).ceil();
  final row = index ~/ columns;
  final inRow = math.min(columns, count - row * columns);
  return (
    ((inRow - 1) / 2 - index % columns) * _spacing,
    (row - (rows - 1) / 2) * _spacing,
  );
}

/// Once a roll settles, gathers its dice in the middle of the table and moves
/// the camera in, so they can be read at a glance.
///
/// `DiceView` has a fixed camera and no zoom, so this drives the camera and
/// the dice nodes of the scene it built. It gives them up as soon as the next
/// roll replaces the dice.
class DiceCloseUp {
  DiceCloseUp._(this._dice, this._animate);

  /// Starts a close-up of [bodies] in the `DiceView` under [root]. Returns
  /// null when there is no scene, or the dice are too many to look larger.
  static DiceCloseUp? start(
    Element root,
    Size size,
    List<DieBody> bodies, {
    required bool animate,
  }) {
    final view = _sceneViewUnder(root);
    final scene = view?.scene;
    final camera = view?.camera;
    if (scene == null ||
        camera is! PerspectiveCamera ||
        size.isEmpty ||
        bodies.isEmpty) {
      return null;
    }
    final home = _home ??= (
      position: camera.position.clone(),
      target: camera.target.clone(),
    );
    final offset = home.target - home.position;
    final shot = closeUpShot(
      count: bodies.length,
      aspect: size.aspectRatio,
      fovRadiansY: camera.fovRadiansY,
    );
    if (shot.distance >= offset.length) return null;
    final nodes = {for (final node in scene.root.children) node.name: node};
    final dice = <_GatheredDie>[];
    for (var i = 0; i < bodies.length; i++) {
      final node = nodes['die-$i'];
      if (node == null) return null;
      dice.add(_GatheredDie(node, bodies[i]));
    }
    return DiceCloseUp._(dice, animate);
  }

  /// Where `DiceView` looks at its table from, always the same. Read from its
  /// camera before the first close-up moves it.
  static ({vm.Vector3 position, vm.Vector3 target})? _home;

  static const _duration = Duration(milliseconds: 650);

  final List<_GatheredDie> _dice;
  final bool _animate;
  Duration? _start;

  /// The camera and view size the finished close-up was last applied to.
  (Camera, Size)? _applied;

  /// Applies the close-up to the frame at [elapsed]. Returns false once the
  /// dice are gone and the close-up is over.
  bool update(Element root, Size size, Duration elapsed) {
    final view = _sceneViewUnder(root);
    final camera = view?.camera;
    final onTable = view?.scene?.root.children ?? const <Node>[];
    if (camera is! PerspectiveCamera || size.isEmpty) return true;
    final home = _home!;
    if (!onTable.any((node) => identical(node, _dice.first.node))) {
      camera
        ..position = home.position.clone()
        ..target = home.target.clone();
      return false;
    }

    if (_applied == (camera, size)) return true;

    final start = _start ??= elapsed;
    final progress = _animate
        ? ((elapsed - start).inMicroseconds / _duration.inMicroseconds).clamp(
            0.0,
            1.0,
          )
        : 1.0;
    final t = Curves.easeInOutCubic.transform(progress);
    final shot = closeUpShot(
      count: _dice.length,
      aspect: size.aspectRatio,
      fovRadiansY: camera.fovRadiansY,
    );
    camera
      ..position = _mix(
        home.position,
        shot.target - _forward * shot.distance,
        t,
      )
      ..target = _mix(home.target, shot.target, t);
    for (var i = 0; i < _dice.length; i++) {
      final (x, z) = closeUpSlot(i, _dice.length, shot.columns);
      _dice[i].moveToward(x, z, t);
    }
    if (progress == 1) _applied = (camera, size);
    return true;
  }

  static SceneView? _sceneViewUnder(Element root) {
    SceneView? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget case final SceneView view) {
        found = view;
      } else {
        element.visitChildElements(visit);
      }
    }

    root.visitChildElements(visit);
    return found;
  }
}

/// The turn that levels a [body] resting with [rotation], so that the feature
/// its result is read from points straight up.
///
/// A die can settle leaning on another. Once they part, the lean would make a
/// side face look like the result.
({vm.Vector3 axis, double angle}) levelingTurn(
  vm.Matrix3 rotation,
  DieBody body,
) {
  final model = DieModel.of(body);
  var top = vm.Vector3(0, -2, 0);
  for (var i = 0; i < model.featureCount; i++) {
    final direction = rotation.transformed(model.axis(i));
    if (direction.y > top.y) top = direction;
  }
  final axis = top.cross(vm.Vector3(0, 1, 0));
  if (axis.length < 1e-6) return (axis: vm.Vector3(1, 0, 0), angle: 0);
  return (axis: axis.normalized(), angle: math.acos(top.y.clamp(-1.0, 1.0)));
}

class _GatheredDie {
  _GatheredDie(this.node, this._body)
    : _position = node.localTransform.getTranslation(),
      _rotation = node.localTransform.getRotation() {
    _turn = levelingTurn(_rotation, _body);
    final level = _turned(1).getRotation();
    _restY = -DieModel.of(
      _body,
    ).vertices.map((vertex) => level.transformed(vertex).y).reduce(math.min);
  }

  final Node node;
  final DieBody _body;
  final vm.Vector3 _position;
  final vm.Matrix3 _rotation;
  late final ({vm.Vector3 axis, double angle}) _turn;

  /// Height of the center of the leveled die when it touches the table.
  late final double _restY;

  vm.Matrix4 _turned(double t) => vm.Matrix4.identity()
    ..rotate(_turn.axis, _turn.angle * t)
    ..multiply(vm.Matrix4.identity()..setRotation(_rotation));

  void moveToward(double x, double z, double t) {
    node.localTransform = _turned(t)
      ..setTranslation(_mix(_position, vm.Vector3(x, _restY, z), t));
  }
}

vm.Vector3 _mix(vm.Vector3 a, vm.Vector3 b, double t) => a * (1 - t) + b * t;
