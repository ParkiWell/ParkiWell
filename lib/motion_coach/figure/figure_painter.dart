/// Draws a [FigureSpec]. All paths are in meters, and the canvas is scaled to
/// the size of the picture, so everything that does not move is built once.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart' show Vector3;

import 'figure_body.dart';
import 'figure_specs.dart';

/// The colors of a figure on one kind of ground.
@immutable
class FigureTones {
  const FigureTones({
    required this.ground,
    required this.shirt,
    required this.trousers,
    required this.shoe,
    required this.hair,
    required this.edge,
    required this.highlight,
    required this.highlightEdge,
    required this.chair,
    required this.floor,
    required this.arrow,
  });

  /// Over the dark blue of a demonstration.
  static const FigureTones onStage = FigureTones(
    ground: Color(0xFF0D2A6B),
    shirt: Color(0xFF8FB2F5),
    trousers: Color(0xFF7197E3),
    shoe: Color(0xFF557CCB),
    hair: Color(0xFF3F62AF),
    edge: Color(0xFF284B9B),
    highlight: Color(0xFFFFFFFF),
    highlightEdge: Color(0xFF6C8FD8),
    chair: Color(0xFF3A5AA6),
    floor: Color(0xFF17377D),
    arrow: Color(0xFF5CE1E6),
  );

  /// On a light card.
  static const FigureTones onLight = FigureTones(
    ground: Color(0xFFEBF1FF),
    shirt: Color(0xFFA9C4F8),
    trousers: Color(0xFF93B2EF),
    shoe: Color(0xFF7999DC),
    hair: Color(0xFF6586CC),
    edge: Color(0xFFEBF1FF),
    highlight: Color(0xFF2763E6),
    highlightEdge: Color(0xFFEBF1FF),
    chair: Color(0xFFC6D5F2),
    floor: Color(0xFFDCE7FC),
    arrow: Color(0xFF0B7A83),
  );

  /// On a card of the dark theme.
  static const FigureTones onDark = FigureTones(
    ground: Color(0xFF1D2B47),
    shirt: Color(0xFF6F90CF),
    trousers: Color(0xFF5B7BB8),
    shoe: Color(0xFF486599),
    hair: Color(0xFF38517F),
    edge: Color(0xFF24365C),
    highlight: Color(0xFFDCE8FF),
    highlightEdge: Color(0xFF4F70AE),
    chair: Color(0xFF3B5180),
    floor: Color(0xFF263857),
    arrow: Color(0xFF2ED9D1),
  );

  final Color ground, shirt, trousers, shoe, hair, edge;

  /// The parts that move, and the line around them.
  final Color highlight, highlightEdge;
  final Color chair, floor, arrow;
}

/// Turns points of the room into points of the picture, in meters.
class _View {
  _View(double yaw, double pitch) : this._(_rad(yaw), _rad(pitch));

  _View._(double yaw, double pitch)
    : right = Vector3(math.cos(yaw), 0, -math.sin(yaw)),
      up = Vector3(
        -math.sin(yaw) * math.sin(pitch),
        math.cos(pitch),
        -math.cos(yaw) * math.sin(pitch),
      ),
      near = Vector3(
        math.sin(yaw) * math.cos(pitch),
        math.sin(pitch),
        math.cos(yaw) * math.cos(pitch),
      );

  /// The axes of the picture. [near] points at the viewer.
  final Vector3 right, up, near;

  static double _rad(double degrees) => degrees * math.pi / 180;

  Offset at(Vector3 p) => Offset(p.dot(right), -p.dot(up));
  double depth(Vector3 p) => p.dot(near);
}

typedef _Ball = (Vector3 center, double radius);

const int _corners = 28;
final Float64List _directions = Float64List.fromList(<double>[
  for (int i = 0; i < _corners; i += 1) ...<double>[
    math.cos(2 * math.pi * i / _corners),
    math.sin(2 * math.pi * i / _corners),
  ],
]);

/// Adds the outline around [balls] to [path], grown by [grow].
///
/// For each direction, the outline touches the ball that reaches farthest.
void _addOutline(Path path, _View view, List<_Ball> balls, [double grow = 0]) {
  final int count = balls.length;
  final Float64List flat = Float64List(count * 3);
  for (int i = 0; i < count; i += 1) {
    final (Vector3 center, double radius) = balls[i];
    final Offset at = view.at(center);
    flat[i * 3] = at.dx;
    flat[i * 3 + 1] = at.dy;
    flat[i * 3 + 2] = radius;
  }
  final List<Offset> points = List<Offset>.filled(_corners, Offset.zero);
  for (int corner = 0; corner < _corners; corner += 1) {
    final double dx = _directions[corner * 2];
    final double dy = _directions[corner * 2 + 1];
    double farthest = double.negativeInfinity;
    int best = 0;
    for (int i = 0; i < flat.length; i += 3) {
      final double reach = flat[i] * dx + flat[i + 1] * dy + flat[i + 2];
      if (reach > farthest) {
        farthest = reach;
        best = i;
      }
    }
    final double radius = flat[best + 2] + grow;
    points[corner] = Offset(
      flat[best] + dx * radius,
      flat[best + 1] + dy * radius,
    );
  }
  path.addPolygon(points, true);
}

/// Width of the line around each part of the body.
const double _edge = 0.0105;

/// One part of the body: shapes of one or more colors inside one outline.
class _Part {
  _Part(this.depth, this.edge);

  final double depth;
  final Color edge;
  final Path outline = Path();
  final List<(Path, Color)> fills = <(Path, Color)>[];
}

/// The view, the size, and all still parts of one demonstration.
class FigureScene {
  FigureScene._(this.spec)
    : _view = _View(spec.yaw, spec.pitch),
      _inset = switch (spec.inset) {
        FigureInset.none => null,
        FigureInset.feet => _View(-84, 2),
        FigureInset.above => _View(0, 89.9),
      };

  /// The scene of [spec], built at its first use.
  factory FigureScene.of(FigureSpec spec) =>
      _scenes.putIfAbsent(spec, () => FigureScene._(spec));

  static final Map<FigureSpec, FigureScene> _scenes =
      <FigureSpec, FigureScene>{};

  final FigureSpec spec;
  final _View _view;
  final _View? _inset;

  /// Everything that the picture has to hold during the whole movement.
  late final Rect _bounds = _measure();

  late final Path _floor = _floorPath();
  late final Path _chair = _chairPath();
  late final Path _arrow = _arrowPath(_view, otherSide: false);
  late final Path _otherArrow = _arrowPath(_view, otherSide: true);
  late final Path _insetArrow = _arrowPath(_inset!, otherSide: false);
  late final Path _otherInsetArrow = _arrowPath(_inset!, otherSide: true);

  /// The part of the inset picture that its circle shows, in meters.
  late final Rect _insetBounds = spec.inset == FigureInset.feet
      ? Rect.fromCircle(
          center: _inset!.at(
            mixPoints(
                  spec.bodyAt(0).right.heel,
                  spec.bodyAt(0).right.toe,
                  0.5,
                ) +
                const Vector3(0, 0.07, 0.014),
          ),
          radius: 0.22,
        )
      : Rect.fromCircle(
          center: _inset!.at(const Vector3(0, 0, 0.19)),
          radius: 0.52,
        );

  /// The height at which the picture fills [width]. A taller box would only add
  /// empty ground above and below it.
  double heightFor(double width) {
    final double steep = _bounds.height / _bounds.width;
    if (_inset != null) {
      // The body and the circle, with three gaps, take the whole width.
      return width / (_lensShare * (1 + 3 * _gapShare) + _bodyShare / steep);
    }
    // The margin belongs to the shorter side of the box.
    return steep < 1
        ? width * steep / (1 - 2 * _margin * (1 - steep))
        : width * (steep * (1 - 2 * _margin) + 2 * _margin);
  }

  static const double _margin = 0.05;

  /// Beside an inset: the height of the circle and of the body as shares of the
  /// height of the picture, and the gap as a share of the circle.
  static const double _lensShare = 0.86, _bodyShare = 0.92, _gapShare = 0.08;

  /// Draws the body at [amount], from 0 at the start to 1 at the peak. [arrow]
  /// is how clearly the arrow shows, from 0 to 1.
  void paint(
    Canvas canvas,
    Size size,
    FigureTones tones, {
    required double amount,
    bool otherSide = false,
    double arrow = 1,
  }) {
    if (size.isEmpty) return;
    final FigureBody body = spec.bodyAt(amount, otherSide: otherSide);
    final Rect box = Offset.zero & size;
    if (_inset == null) {
      _inside(canvas, box, _bounds, () {
        _paintRoom(canvas, tones);
        _paintBody(canvas, _view, body, otherSide, tones);
        _paintArrow(canvas, otherSide ? _otherArrow : _arrow, arrow, 1, tones);
      });
      return;
    }
    // The body and the circle stand side by side in the middle of the picture.
    final double lens = math.min(size.width * 0.5, size.height * _lensShare);
    final double gap = lens * _gapShare;
    final double room = size.width - lens - gap * 3;
    final double beside = math.min(
      room,
      size.height * _bodyShare * _bounds.width / _bounds.height,
    );
    final double left = (size.width - beside - gap - lens) / 2;
    final Rect circle = Rect.fromCircle(
      center: Offset(left + beside + gap + lens / 2, size.height / 2),
      radius: lens / 2,
    );
    _inside(canvas, Rect.fromLTWH(left, 0, beside, size.height), _bounds, () {
      _paintRoom(canvas, tones);
      _paintBody(canvas, _view, body, otherSide, tones);
    }, margin: 0);
    _paintInset(canvas, circle, body, otherSide, arrow, tones);
  }

  void _paintInset(
    Canvas canvas,
    Rect circle,
    FigureBody body,
    bool otherSide,
    double arrow,
    FigureTones tones,
  ) {
    canvas
      ..drawOval(circle, Paint()..color = tones.floor)
      ..save()
      ..clipPath(Path()..addOval(circle));
    final bool isFeet = spec.inset == FigureInset.feet;
    _inside(canvas, circle, _insetBounds, margin: 0, () {
      if (isFeet) {
        canvas.drawRect(
          Rect.fromLTRB(
            _insetBounds.left,
            _inset!.at(const Vector3(0, 0, 0)).dy,
            _insetBounds.right,
            _insetBounds.bottom,
          ),
          Paint()..color = tones.chair,
        );
      }
      _paintBody(canvas, _inset!, body, otherSide, tones);
      _paintArrow(
        canvas,
        otherSide ? _otherInsetArrow : _insetArrow,
        arrow,
        isFeet ? 0.42 : 1.1,
        tones,
      );
    });
    canvas
      ..restore()
      ..drawOval(
        circle,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = circle.width * 0.022
          ..color = tones.shirt,
      );
  }

  /// Runs [draw] with the canvas scaled so that [content] fills [box].
  static void _inside(
    Canvas canvas,
    Rect box,
    Rect content,
    VoidCallback draw, {
    double margin = _margin,
  }) {
    final Rect room = box.deflate(box.shortestSide * margin);
    final double scale = math.min(
      room.width / content.width,
      room.height / content.height,
    );
    canvas
      ..save()
      ..translate(
        room.center.dx - content.center.dx * scale,
        room.center.dy - content.center.dy * scale,
      )
      ..scale(scale);
    draw();
    canvas.restore();
  }

  Rect _measure() {
    Rect? bounds;
    void include(Vector3 p, double radius) {
      final Rect spot = Rect.fromCircle(center: _view.at(p), radius: radius);
      bounds = bounds?.expandToInclude(spot) ?? spot;
    }

    for (final bool other in <bool>[false, if (spec.alternates) true]) {
      for (double amount = 0; amount <= 1; amount += 0.125) {
        final FigureBody body = spec.bodyAt(amount, otherSide: other);
        include(body.head, 0.125);
        for (final FigureSide side in <FigureSide>[body.left, body.right]) {
          include(side.elbow, 0.05);
          include(side.hand, 0.05);
          include(side.knee, 0.07);
          include(side.toe, 0.03);
          include(side.heel, 0.04);
        }
      }
    }
    for (final List<_Ball> bar in _chairParts(spec.prop)) {
      for (final (Vector3 center, double radius) in bar) {
        include(center, radius);
      }
    }
    Rect all = bounds!.expandToInclude(_floor.getBounds());
    if (_inset == null) {
      all = all.expandToInclude(_arrow.getBounds().inflate(0.02));
      if (spec.alternates) {
        all = all.expandToInclude(_otherArrow.getBounds().inflate(0.02));
      }
    }
    return all;
  }

  void _paintRoom(Canvas canvas, FigureTones tones) => canvas
    ..drawPath(_floor, Paint()..color = tones.floor)
    ..drawPath(_chair, Paint()..color = tones.chair);

  /// A round mat, so that a lifted foot has a floor to lift from.
  Path _floorPath() {
    final (Vector3 center, double width, double depth) = switch (spec.prop) {
      FigureProp.seat => (const Vector3(0, 0, 0.16), 0.46, 0.54),
      FigureProp.beside => (const Vector3(0.27, 0, 0.08), 0.72, 0.56),
      FigureProp.inFront => (const Vector3(0, 0, 0.34), 0.48, 0.66),
    };
    return Path()..addPolygon(<Offset>[
      for (int i = 0; i < 60; i += 1)
        _view.at(
          center +
              Vector3(
                width * math.cos(math.pi * i / 30),
                0,
                depth * math.sin(math.pi * i / 30),
              ),
        ),
    ], true);
  }

  Path _chairPath() {
    final Path path = Path();
    for (final List<_Ball> part in _chairParts(spec.prop)) {
      _addOutline(path, _view, part);
    }
    return path;
  }

  Path _arrowPath(_View view, {required bool otherSide}) {
    final FigureArrow arrow = spec.arrow;
    final Path path = Path();
    final double k = switch (spec.inset) {
      FigureInset.none => 1,
      FigureInset.feet => 0.42,
      FigureInset.above => 1.1,
    };
    final int worker = otherSide ? 1 : -1;
    for (final int outward in <int>[worker, if (arrow.onBothSides) -worker]) {
      final List<Offset> points = <Offset>[
        for (int i = 0; i <= 20; i += 1)
          view.at(switch (arrow.point) {
            null => mixPoints(arrow.start!, arrow.end!, i / 20),
            final point => () {
              final FigureBody body = spec.bodyAt(
                arrow.from + (arrow.to - arrow.from) * i / 20,
                otherSide: otherSide,
              );
              return point(body, body.side(outward));
            }(),
          }),
      ];
      final Offset tip = points.last;
      final Offset way = tip - points[points.length - 4];
      final Offset axis = way / way.distance;
      final Offset side = Offset(-axis.dy, axis.dx);
      final Offset left = tip - (axis + side) * k * 0.062;
      final Offset right = tip - (axis - side) * k * 0.062;
      path
        ..addPolygon(points, false)
        ..moveTo(left.dx, left.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(right.dx, right.dy);
    }
    return path;
  }

  static void _paintArrow(
    Canvas canvas,
    Path path,
    double strength,
    double k,
    FigureTones tones,
  ) {
    if (strength <= 0) return;
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = k * 0.028
        ..color = tones.arrow.withValues(alpha: strength),
    );
  }

  void _paintBody(
    Canvas canvas,
    _View view,
    FigureBody body,
    bool otherSide,
    FigureTones tones,
  ) {
    // From in front and from behind, neither side is the far one.
    final int far = view.near.x > 0.4
        ? -1
        : view.near.x < -0.4
        ? 1
        : 0;
    // In a movement of one side, only that side is lit.
    bool works(int outward) => !spec.isOneSided || (outward < 0) != otherSide;
    final List<_Part> parts = <_Part>[
      _trunk(view, body, tones),
      _head(view, body, tones),
      for (final int outward in const <int>[1, -1]) ...<_Part>[
        _arm(
          view,
          body.side(outward),
          tones,
          isFar: outward == far,
          works: works(outward),
        ),
        _leg(
          view,
          body.side(outward),
          tones,
          isFar: outward == far,
          works: works(outward),
        ),
      ],
    ]..sort((_Part a, _Part b) => a.depth.compareTo(b.depth));
    final Paint paint = Paint();
    for (final _Part part in parts) {
      canvas.drawPath(part.outline, paint..color = part.edge);
      for (final (Path fill, Color color) in part.fills) {
        canvas.drawPath(fill, paint..color = color);
      }
    }
  }

  bool _isLit(FigurePart part) => spec.moving.contains(part);

  /// A color on the far side of the body.
  static Color _shaded(Color color, bool isFar, FigureTones tones) => !isFar
      ? color
      : color == tones.highlight
      ? Color.lerp(color, tones.shirt, 0.42)!
      : Color.lerp(color, tones.ground, 0.26)!;

  _Part _trunk(_View view, FigureBody body, FigureTones tones) {
    final bool lit = _isLit(FigurePart.trunk);
    final bool hips = lit && _isLit(FigurePart.thigh);
    final Vector3 across = (body.left.shoulder - body.right.shoulder).unit;
    // The hips do not turn with the chest, and the waist is between them.
    final Vector3 waistAcross = (across + const Vector3(1, 0, 0)).unit;
    final Vector3 hem = mixPoints(body.pelvis, body.waist, 0.3);
    final _Part part = _Part(
      (view.depth(body.chest) + view.depth(body.pelvis)) / 2,
      lit ? tones.highlightEdge : tones.edge,
    );
    void add(List<List<_Ball>> shapes, Color color) {
      final Path fill = Path();
      for (final List<_Ball> shape in shapes) {
        _addOutline(part.outline, view, shape, _edge);
        _addOutline(fill, view, shape);
      }
      part.fills.add((fill, color));
    }

    add(<List<_Ball>>[
      <_Ball>[
        (body.pelvis + const Vector3(0.076, 0.005, 0), 0.09),
        (body.pelvis + const Vector3(-0.076, 0.005, 0), 0.09),
        (hem + const Vector3(0.07, 0, 0), 0.088),
        (hem + const Vector3(-0.07, 0, 0), 0.088),
      ],
    ], hips ? tones.highlight : tones.trousers);
    final List<_Ball> waist = <_Ball>[
      (body.waist + waistAcross * 0.058, 0.086),
      (body.waist - waistAcross * 0.058, 0.086),
    ];
    add(<List<_Ball>>[
      <_Ball>[
        (body.chest + across * 0.115 + const Vector3(0, -0.02, 0), 0.08),
        (body.chest - across * 0.115 + const Vector3(0, -0.02, 0), 0.08),
        ...waist,
      ],
      <_Ball>[
        ...waist,
        (hem + const Vector3(0.068, 0, 0), 0.09),
        (hem + const Vector3(-0.068, 0, 0), 0.09),
      ],
      // The slope from the neck to the shoulders.
      <_Ball>[
        (body.chest + body.crown * 0.07, 0.046),
        (mixPoints(body.chest, body.left.shoulder, 0.8), 0.055),
        (mixPoints(body.chest, body.right.shoulder, 0.8), 0.055),
      ],
    ], lit ? tones.highlight : tones.shirt);
    return part;
  }

  static const double _skull = 0.087;

  _Part _head(_View view, FigureBody body, FigureTones tones) {
    final Vector3 center = body.head + body.crown * 0.022;
    final List<_Ball> neck = <_Ball>[
      (body.chest + body.crown * 0.072, 0.044),
      (body.head, 0.046),
    ];
    final List<_Ball> face = <_Ball>[
      (center, _skull),
      (body.head - body.crown * 0.044 + body.face * 0.02, 0.066),
    ];
    final _Part part = _Part(view.depth(body.chest) + 0.06, tones.edge);
    final Path fill = Path();
    for (final List<_Ball> shape in <List<_Ball>>[
      neck,
      face,
      // The nose tells which way the face is turned.
      if (view.depth(body.face) > -0.4)
        <_Ball>[
          (body.head + body.face * 0.07, 0.022),
          (body.nose - body.crown * 0.012, 0.0125),
        ],
    ]) {
      _addOutline(part.outline, view, shape, _edge);
      _addOutline(fill, view, shape);
    }
    final Path hair = Path()..addPolygon(_hair(view, body, center), true);
    part.fills
      ..add((fill, tones.shirt))
      ..add((hair, tones.hair));
    final Vector3 across = _cross(body.crown, body.face);
    for (final double outward in const <double>[1, -1]) {
      if (view.depth(across) * outward < 0.25) continue;
      final Vector3 ear =
          body.head + across * (outward * 0.082) - body.face * 0.004;
      final Path path = Path();
      _addOutline(path, view, <_Ball>[
        (ear + body.crown * 0.012, 0.0165),
        (ear - body.crown * 0.012, 0.012),
      ]);
      part.fills.add((path, tones.trousers));
    }
    return part;
  }

  /// The part of the head that hair covers: a cap that ends at the forehead and
  /// at the neck. The line where it ends is a circle on the head, and the viewer
  /// sees the nearer part of it.
  static List<Offset> _hair(_View view, FigureBody body, Vector3 center) {
    const double radius = _skull + 0.006;
    final Vector3 axis = (body.crown * 0.62 - body.face * 0.78).unit;
    final Vector3 across = _cross(axis, body.face).unit;
    final Vector3 forward = _cross(across, axis).unit;
    const double depth = radius * 0.1;
    final double ring = math.sqrt(radius * radius - depth * depth);
    const int steps = 40;
    final List<Offset> line = <Offset>[];
    final List<bool> seen = <bool>[];
    for (int i = 0; i < steps; i += 1) {
      final double angle = 2 * math.pi * i / steps;
      final Vector3 way =
          axis * depth +
          forward * (ring * math.cos(angle)) +
          across * (ring * math.sin(angle));
      line.add(view.at(center + way));
      seen.add(view.depth(way) > 0);
    }
    final int first =
        <int>[
          for (int i = 0; i < steps; i += 1)
            if (seen[i] && !seen[(i + steps - 1) % steps]) i,
        ].firstOrNull ??
        -1;
    if (first < 0) {
      // The whole line shows, or none of it.
      final bool facing = view.depth(axis) > 0;
      return facing ? line : const <Offset>[];
    }
    final List<Offset> shape = <Offset>[];
    int i = first;
    while (seen[i % steps] && shape.length < steps) {
      shape.add(line[i % steps]);
      i += 1;
    }
    // Close along the edge of the head, on the side of the hair.
    final Offset middle = view.at(center);
    final double end = (shape.last - middle).direction;
    double back = (shape.first - middle).direction - end;
    final Offset top = view.at(axis);
    while (back <= 0) {
      back += 2 * math.pi;
    }
    final double half = end + back / 2;
    if (math.cos(half) * top.dx + math.sin(half) * top.dy < 0) {
      back -= 2 * math.pi;
    }
    for (int step = 1; step < 20; step += 1) {
      shape.add(middle + Offset.fromDirection(end + back * step / 20, radius));
    }
    return shape;
  }

  static Vector3 _cross(Vector3 a, Vector3 b) => Vector3(
    a.y * b.z - a.z * b.y,
    a.z * b.x - a.x * b.z,
    a.x * b.y - a.y * b.x,
  );

  _Part _arm(
    _View view,
    FigureSide side,
    FigureTones tones, {
    required bool isFar,
    required bool works,
  }) {
    final bool lit = works && _isLit(FigurePart.arms);
    final double depth =
        (view.depth(side.shoulder) +
            view.depth(side.elbow) +
            view.depth(side.hand)) /
        3;
    final _Part part = _Part(
      depth + 0.07,
      lit ? tones.highlightEdge : tones.edge,
    );
    final Path fill = Path();
    for (final List<_Ball> shape in <List<_Ball>>[
      <_Ball>[(side.shoulder, 0.057), (side.elbow, 0.042)],
      <_Ball>[(side.elbow, 0.042), (side.wrist, 0.029)],
      <_Ball>[(side.wrist, 0.029), (side.hand, 0.037)],
    ]) {
      _addOutline(part.outline, view, shape, _edge);
      _addOutline(fill, view, shape);
    }
    part.fills.add((
      fill,
      _shaded(lit ? tones.highlight : tones.shirt, isFar, tones),
    ));
    return part;
  }

  _Part _leg(
    _View view,
    FigureSide side,
    FigureTones tones, {
    required bool isFar,
    required bool works,
  }) {
    final double depth =
        (view.depth(side.hip) +
            view.depth(side.knee) +
            view.depth(side.ankle)) /
        3;
    final bool thigh = works && _isLit(FigurePart.thigh);
    final bool shin = works && _isLit(FigurePart.shin);
    final bool foot = works && _isLit(FigurePart.foot);
    final _Part part = _Part(
      // The shirt of someone who stands hangs over the hips.
      spec.base == FigureBase.feet ? depth - 0.3 : depth + 0.01,
      thigh || shin ? tones.highlightEdge : tones.edge,
    );
    void add(List<List<_Ball>> shapes, Color color) {
      final Path fill = Path();
      for (final List<_Ball> shape in shapes) {
        _addOutline(part.outline, view, shape, _edge);
        _addOutline(fill, view, shape);
      }
      part.fills.add((fill, _shaded(color, isFar, tones)));
    }

    add(<List<_Ball>>[
      <_Ball>[
        (side.ankle + const Vector3(0, 0.005, 0), 0.036),
        (side.heel + const Vector3(0, 0.031, 0.004), 0.031),
        (side.ball + const Vector3(0.022, 0.027, 0), 0.027),
        (side.ball + const Vector3(-0.022, 0.027, 0), 0.027),
      ],
      <_Ball>[
        (side.ball + const Vector3(0.022, 0.027, 0), 0.027),
        (side.ball + const Vector3(-0.022, 0.027, 0), 0.027),
        (side.toe + const Vector3(0.016, 0.022, 0), 0.022),
        (side.toe + const Vector3(-0.016, 0.022, 0), 0.022),
      ],
    ], foot ? tones.highlight : tones.shoe);
    add(<List<_Ball>>[
      <_Ball>[
        (side.knee, 0.055),
        (mixPoints(side.knee, side.ankle, 0.35), 0.053),
        (mixPoints(side.knee, side.ankle, 0.92), 0.037),
      ],
    ], shin ? tones.highlight : tones.trousers);
    add(<List<_Ball>>[
      <_Ball>[(side.hip, 0.08), (side.knee, 0.057)],
    ], thigh ? tones.highlight : tones.trousers);
    return part;
  }
}

const double _seatTop = 0.465;

/// The bars and the seat of the chair.
List<List<_Ball>> _chairParts(FigureProp prop) {
  // One chair, with its back at the origin and its seat toward +z.
  const double half = 0.205, depth = 0.4, top = 0.94;
  List<_Ball> bar(Vector3 a, Vector3 b, [double radius = 0.0155]) => <_Ball>[
    (a, radius),
    (b, radius),
  ];
  final List<List<_Ball>> parts = <List<_Ball>>[
    for (final double x in const <double>[-half, half]) ...<List<_Ball>>[
      bar(
        Vector3(x, 0.016, depth - 0.01),
        Vector3(x, _seatTop - 0.02, depth - 0.02),
      ),
      bar(Vector3(x, 0.016, 0), Vector3(x, top, 0)),
    ],
    bar(const Vector3(-half, top, 0), const Vector3(half, top, 0), 0.028),
    bar(const Vector3(-half, 0.79, 0), const Vector3(half, 0.79, 0), 0.016),
    bar(const Vector3(-half, 0.66, 0), const Vector3(half, 0.66, 0), 0.016),
    <_Ball>[
      for (final double x in const <double>[-half, half])
        for (final double z in const <double>[0, depth])
          (Vector3(x, _seatTop - 0.022, z), 0.022),
    ],
  ];
  Vector3 place(Vector3 p) => switch (prop) {
    FigureProp.seat => Vector3(p.x, p.y, p.z - 0.21),
    FigureProp.beside => Vector3(0.4 + p.z, p.y, 0.19 - p.x),
    FigureProp.inFront => Vector3(p.x, p.y, 0.36 + p.z),
  };
  return <List<_Ball>>[
    for (final List<_Ball> part in parts)
      <_Ball>[
        for (final (Vector3 center, double radius) in part)
          (place(center), radius),
      ],
  ];
}
