import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  runApp(const TweakerVsZombieApp());
}

class TweakerVsZombieApp extends StatelessWidget {
  const TweakerVsZombieApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tweaker vs Zombie',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFF4FA3),
          secondary: Color(0xFFFFC14A),
        ),
      ),
      home: const Material(
        color: Color(0xFF07040C),
        child: DefaultTextStyle(
          style: TextStyle(
            decoration: TextDecoration.none,
            color: Color(0xFFFFF6DC),
            fontWeight: FontWeight.w500,
          ),
          child: GameViewport(),
        ),
      ),
    );
  }
}

/// Portrait phones and tablets fill the screen. Landscape/desktop centers a
/// portrait stage at 100% of the window height.
class GameViewport extends StatelessWidget {
  const GameViewport({super.key});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF07040C),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final portrait = h >= w;
          if (portrait) {
            return const SizedBox.expand(child: GameRoot());
          }
          final stageW = h * 9 / 16;
          return Center(
            child: SizedBox(
              width: stageW,
              height: h,
              child: const GameRoot(),
            ),
          );
        },
      ),
    );
  }
}

enum Phase { title, briefing, playing, confirm, result }

enum Kind { zombie, tweaker, innocent }

enum Walk { leftSidewalk, rightSidewalk, crosswalk }

/// Image-space ground plane for the 720x1280 rooftop Strip plate.
/// One vanishing point and one meters-to-pixels curve size every sprite.
class Strip {
  static const imgW = 720.0;
  static const imgH = 1280.0;
  static const vanishX = 404.0;
  static const vanishY = 508.0;
  static const doorFootY = 730.0;
  static const doorHeightPx = 212.0;
  static const doorMeters = 2.25;
  /// Backdrop road is narrower than a metric door, so the shared scale
  /// keeps cars in the painted lanes while preserving real height ratios.
  static const worldScale = 0.44;
  static const humanM = 1.72;
  static const sedanM = 1.45;
  static const taxiM = 1.45;
  static const zooxM = 1.93;
  static const busM = 3.30;
  static const yFar = 592.0;
  static const yNear = 1048.0;
  static const crosswalkY = 908.0;

  static double ppm(double footY) {
    final depth = (footY - vanishY).clamp(16.0, 920.0);
    return (doorHeightPx / doorMeters) * worldScale * depth / (doorFootY - vanishY);
  }

  static double heightPx(double footY, double meters) => ppm(footY) * meters;

  static double _lerp(double y, List<double> ys, List<double> xs) {
    if (y <= ys.first) return xs.first;
    if (y >= ys.last) return xs.last;
    for (var i = 0; i < ys.length - 1; i++) {
      if (y >= ys[i] && y <= ys[i + 1]) {
        final t = (y - ys[i]) / (ys[i + 1] - ys[i]);
        return xs[i] + (xs[i + 1] - xs[i]) * t;
      }
    }
    return xs.last;
  }

  static const _ys = <double>[580, 640, 700, 760, 820, 880, 940, 1000, 1060];

  static double leftCurb(double y) =>
      _lerp(y, _ys, const [268, 246, 214, 178, 146, 112, 78, 48, 28]);

  static double rightCurb(double y) =>
      _lerp(y, _ys, const [512, 538, 568, 600, 632, 662, 688, 706, 716]);

  static double sidewalkX(Walk walk, double y) {
    if (walk == Walk.leftSidewalk) {
      final curb = leftCurb(y);
      return (curb * 0.42).clamp(34.0, 128.0);
    }
    final curb = rightCurb(y);
    final inset = math.min(26.0, math.max(14.0, (imgW - curb) * 0.45));
    return curb + inset;
  }

  static double laneX(int lane, double y) {
    final left = leftCurb(y);
    final right = rightCurb(y);
    final mid = (left + right) / 2;
    if (lane == 0) return mid;
    return lane < 0 ? left + (mid - left) * 0.58 : mid + (right - mid) * 0.42;
  }

  static double depthY(double t) => yFar + t.clamp(0.0, 1.0) * (yNear - yFar);
}

/// Cover-fits the Strip plate and keeps the pink SHOWGIRLS sign on screen.
class SceneFit {
  SceneFit(this.size) {
    scale = math.max(size.width / Strip.imgW, size.height / Strip.imgH);
    final dw = Strip.imgW * scale;
    final dh = Strip.imgH * scale;
    if (dw > size.width + 0.5) {
      const signLeft = 22.0;
      final margin = size.width * 0.012;
      ox = (margin - signLeft * scale).clamp(size.width - dw, 0.0);
    } else {
      ox = (size.width - dw) / 2;
    }
    oy = (size.height - dh) / 2;
  }

  final Size size;
  late final double scale;
  late final double ox;
  late final double oy;

  Offset map(double ix, double iy) => Offset(ox + ix * scale, oy + iy * scale);

  double px(double imagePx) => imagePx * scale;
}

class Actor {
  Actor({
    required this.id,
    required this.kind,
    required this.name,
    required this.tell,
    required this.line,
    required this.asset,
    required this.walk,
    required this.footX,
    required this.footY,
    required this.speed,
    required this.heightM,
    required this.aspect,
  });

  final int id;
  final Kind kind;
  final String name;
  final String tell;
  final String line;
  final String asset;
  final Walk walk;
  double footX;
  double footY;
  double speed;
  final double heightM;
  final double aspect;
  double phase = 0;
  bool down = false;
  bool spooked = false;
  double spookT = 0;
  String bubble = '';
  double bubbleT = 0;

  double get x => footX;
  double get y => footY;
}

class Car {
  Car({
    required this.asset,
    required this.lane,
    required this.depth,
    required this.speed,
    required this.aspect,
    required this.heightM,
  });

  final String asset;
  final int lane;
  double depth;
  final double speed;
  final double aspect;
  final double heightM;

  double get footY => Strip.depthY(depth);
  double get footX => Strip.laneX(lane, footY);
  double get y => footY;
  double get x => footX;
}

class Dust {
  Dust(this.x, this.y);
  final double x;
  final double y;
  double t = 0;
}

class Floater {
  Floater(this.x, this.y, this.text, this.color);
  final double x;
  final double y;
  final String text;
  final Color color;
  double t = 0;
}

class GameRoot extends StatefulWidget {
  const GameRoot({super.key});

  @override
  State<GameRoot> createState() => _GameRootState();
}

class _GameRootState extends State<GameRoot>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  final rng = math.Random(11);

  Phase phase = Phase.title;
  double panX = 0;
  double panY = 0;
  double zoom = 1;
  double pinchBase = 1;
  double recoil = 0;
  double muzzle = 0;
  double timeLeft = 90;
  double titlePulse = 0;
  int mag = 4;
  int reserve = 12;
  int score = 0;
  int combo = 0;
  int zombiesLeft = 6;
  int strikes = 0;
  int shots = 0;
  int hits = 0;
  bool won = false;
  String confirmTitle = '';
  String confirmBody = '';
  Color confirmColor = const Color(0xFFFFC14A);
  Actor? confirmActor;
  double confirmT = 0;
  String toast = '';
  double toastT = 0;

  final actors = <Actor>[];
  final cars = <Car>[];
  final dust = <Dust>[];
  final floaters = <Floater>[];

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  Actor _walker({
    required int id,
    required Kind kind,
    required String name,
    required String tell,
    required String line,
    required String asset,
    required Walk walk,
    required double footY,
    required double speed,
    required double heightM,
    required double aspect,
    double? footX,
  }) {
    final x = footX ??
        (walk == Walk.crosswalk
            ? Strip.leftCurb(footY) + 40
            : Strip.sidewalkX(walk, footY));
    return Actor(
      id: id,
      kind: kind,
      name: name,
      tell: tell,
      line: line,
      asset: asset,
      walk: walk,
      footX: x,
      footY: walk == Walk.crosswalk ? Strip.crosswalkY : footY,
      speed: speed,
      heightM: heightM,
      aspect: aspect,
    );
  }

  void _spawn() {
    actors
      ..clear()
      ..addAll([
        _walker(
          id: 1,
          kind: Kind.zombie,
          name: 'Goldie Graves',
          tell: 'Gray-green skin, glowing eyes, slack showgirl jaw.',
          line: 'The feathers stayed. The pulse did not.',
          asset: 'assets/art/z_showgirl_gold.png',
          walk: Walk.leftSidewalk,
          footY: 668,
          speed: 22,
          heightM: 1.78,
          aspect: 0.36,
        ),
        _walker(
          id: 2,
          kind: Kind.zombie,
          name: 'Elvis Undead',
          tell: 'Green pallor, stiff hips, cape dragging.',
          line: 'Thankyouverymuch... brains.',
          asset: 'assets/art/z_elvis.png',
          walk: Walk.rightSidewalk,
          footY: 704,
          speed: -18,
          heightM: 1.80,
          aspect: 0.53,
        ),
        _walker(
          id: 3,
          kind: Kind.zombie,
          name: 'Shutterbug Shambler',
          tell: 'Camera still on. Nobody is blinking.',
          line: 'Say cheese. Forever.',
          asset: 'assets/art/z_tourist.png',
          walk: Walk.crosswalk,
          footY: Strip.crosswalkY,
          footX: 250,
          speed: 26,
          heightM: 1.74,
          aspect: 0.42,
        ),
        _walker(
          id: 4,
          kind: Kind.zombie,
          name: 'Bellhop Bitey',
          tell: 'Vacant stare, pillbox hat, arms hanging wrong.',
          line: 'Luggage... and lobes.',
          asset: 'assets/art/z_bellhop.png',
          walk: Walk.rightSidewalk,
          footY: 792,
          speed: -16,
          heightM: 1.70,
          aspect: 0.36,
        ),
        _walker(
          id: 5,
          kind: Kind.zombie,
          name: 'Velvet Vera',
          tell: 'Purple feathers, glowing eyes, no small talk.',
          line: 'Encore. Then lunch.',
          asset: 'assets/art/z_showgirl_purple.png',
          walk: Walk.leftSidewalk,
          footY: 624,
          speed: -20,
          heightM: 1.76,
          aspect: 0.48,
        ),
        _walker(
          id: 6,
          kind: Kind.zombie,
          name: 'Crawl-een',
          tell: 'On all fours, yellow eyes, still in showgirl red.',
          line: 'Standing is overrated.',
          asset: 'assets/art/z_crawler.png',
          walk: Walk.crosswalk,
          footY: Strip.crosswalkY,
          footX: 470,
          speed: -24,
          heightM: 0.92,
          aspect: 1.02,
        ),
        _walker(
          id: 7,
          kind: Kind.tweaker,
          name: 'Cart Carl',
          tell: 'Human eyes, yelling at a shopping cart of junk.',
          line: 'This cart is a small business!',
          asset: 'assets/art/t_cart.png',
          walk: Walk.leftSidewalk,
          footY: 846,
          speed: -18,
          heightM: 1.72,
          aspect: 0.67,
        ),
        _walker(
          id: 8,
          kind: Kind.tweaker,
          name: 'Lamp Larry',
          tell: 'Carrying a floor lamp like a royal scepter.',
          line: 'Hands off the lighting!',
          asset: 'assets/art/t_lamp.png',
          walk: Walk.rightSidewalk,
          footY: 648,
          speed: 17,
          heightM: 1.74,
          aspect: 0.37,
        ),
        _walker(
          id: 9,
          kind: Kind.tweaker,
          name: 'Conehead Cody',
          tell: 'Traffic cone as a hat. Still a person.',
          line: 'I AM the detour!',
          asset: 'assets/art/t_cone.png',
          walk: Walk.crosswalk,
          footY: Strip.crosswalkY,
          footX: 360,
          speed: -22,
          heightM: 1.70,
          aspect: 0.62,
        ),
        _walker(
          id: 10,
          kind: Kind.tweaker,
          name: 'Manny and Date',
          tell: 'Walking a mannequin to brunch.',
          line: 'She said yes to brunch!',
          asset: 'assets/art/t_mannequin.png',
          walk: Walk.rightSidewalk,
          footY: 756,
          speed: 15,
          heightM: 1.70,
          aspect: 0.59,
        ),
        _walker(
          id: 11,
          kind: Kind.tweaker,
          name: 'Bus-Stop Boogie',
          tell: 'Dancing at a bus stop that is not a club.',
          line: 'This is my cardio!',
          asset: 'assets/art/t_dance.png',
          walk: Walk.leftSidewalk,
          footY: 742,
          speed: 14,
          heightM: 1.68,
          aspect: 0.70,
        ),
        _walker(
          id: 12,
          kind: Kind.tweaker,
          name: 'Change Chuck',
          tell: 'Cardboard sign, paper cup, hopeful eyebrows.',
          line: 'Spare a taco? I mean change?',
          asset: 'assets/art/t_change.png',
          walk: Walk.rightSidewalk,
          footY: 828,
          speed: -14,
          heightM: 1.66,
          aspect: 0.53,
        ),
        _walker(
          id: 13,
          kind: Kind.tweaker,
          name: 'Flamingo Fran',
          tell: 'Inflatable flamingo, proud, fully alive.',
          line: 'He is emotional support!',
          asset: 'assets/art/t_flamingo.png',
          walk: Walk.leftSidewalk,
          footY: 910,
          speed: 16,
          heightM: 1.72,
          aspect: 0.48,
        ),
        _walker(
          id: 14,
          kind: Kind.innocent,
          name: 'Marquee Mae',
          tell: 'Warm skin, human eyes, gold showgirl smile.',
          line: 'Wrong girl, sniper!',
          asset: 'assets/art/i_showgirl_gold.png',
          walk: Walk.leftSidewalk,
          footY: 790,
          speed: 19,
          heightM: 1.76,
          aspect: 0.42,
        ),
        _walker(
          id: 15,
          kind: Kind.innocent,
          name: 'Ember Elle',
          tell: 'Healthy glow, orange feathers, fully alive.',
          line: 'I just got off stage!',
          asset: 'assets/art/i_showgirl_orange.png',
          walk: Walk.crosswalk,
          footY: Strip.crosswalkY,
          footX: 560,
          speed: 20,
          heightM: 1.74,
          aspect: 0.52,
        ),
        _walker(
          id: 16,
          kind: Kind.innocent,
          name: 'Tide Tara',
          tell: 'Human eyes, teal feathers, walking the Strip.',
          line: 'These boots are rented!',
          asset: 'assets/art/i_showgirl_teal.png',
          walk: Walk.rightSidewalk,
          footY: 612,
          speed: 16,
          heightM: 1.70,
          aspect: 0.29,
        ),
        _walker(
          id: 17,
          kind: Kind.innocent,
          name: 'Cup Connor',
          tell: 'Plaid shirt, fountain drink, tourist pace.',
          line: 'I paid for the buffet!',
          asset: 'assets/art/i_tourist_man.png',
          walk: Walk.rightSidewalk,
          footY: 836,
          speed: -17,
          heightM: 1.78,
          aspect: 0.35,
        ),
        _walker(
          id: 18,
          kind: Kind.innocent,
          name: 'Boardwalk Bea',
          tell: 'Tank top, green drink, regular Vegas night.',
          line: 'This is my vacation!',
          asset: 'assets/art/i_tourist_woman.png',
          walk: Walk.leftSidewalk,
          footY: 700,
          speed: -15,
          heightM: 1.66,
          aspect: 0.36,
        ),
      ]);
    cars
      ..clear()
      ..addAll([
        Car(
          asset: 'assets/art/car_party_bus.png',
          lane: 0,
          depth: 0.24,
          speed: 0.032,
          aspect: 2.13,
          heightM: Strip.busM,
        ),
        Car(
          asset: 'assets/art/car_taxi.png',
          lane: 1,
          depth: 0.52,
          speed: -0.040,
          aspect: 1.78,
          heightM: Strip.taxiM,
        ),
        Car(
          asset: 'assets/art/car_taxi_b.png',
          lane: -1,
          depth: 0.44,
          speed: 0.036,
          aspect: 1.92,
          heightM: Strip.taxiM,
        ),
        Car(
          asset: 'assets/art/car_zoox.png',
          lane: 1,
          depth: 0.12,
          speed: -0.048,
          aspect: 1.18,
          heightM: Strip.zooxM,
        ),
        Car(
          asset: 'assets/art/car_tesla.png',
          lane: -1,
          depth: 0.08,
          speed: 0.058,
          aspect: 1.98,
          heightM: Strip.sedanM,
        ),
        Car(
          asset: 'assets/art/car_sedan.png',
          lane: 1,
          depth: 0.62,
          speed: -0.052,
          aspect: 1.85,
          heightM: Strip.sedanM,
        ),
      ]);
    for (final a in actors) {
      a.phase = rng.nextDouble() * math.pi * 2;
    }
    zombiesLeft = actors.where((a) => a.kind == Kind.zombie).length;
    dust.clear();
    floaters.clear();
  }

  void _tick(Duration elapsed) {
    final dt = _last == Duration.zero
        ? 0.016
        : (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final step = dt.clamp(0.0, 0.05);
    titlePulse += step;
    recoil = math.max(0, recoil - step * 6);
    muzzle = math.max(0, muzzle - step * 8);
    if (toastT > 0) toastT -= step;

    if (phase == Phase.playing || phase == Phase.confirm) {
      for (final a in actors) {
        if (a.down) continue;
        a.phase += step *
            (a.kind == Kind.zombie
                ? 3.4
                : a.kind == Kind.innocent
                    ? 5.4
                    : 6.2);
        final pace = a.spooked ? a.speed.abs() * 2.4 : a.speed.abs();
        final dir = a.speed >= 0 ? 1.0 : -1.0;
        if (a.spooked) {
          a.spookT -= step;
          if (a.spookT <= 0) a.spooked = false;
        }
        if (a.walk == Walk.crosswalk) {
          a.footX += dir * pace * step;
          final left = Strip.leftCurb(a.footY) + 18;
          final right = Strip.rightCurb(a.footY) - 18;
          if (a.footX < left) {
            a.footX = left;
            a.speed = a.speed.abs();
          }
          if (a.footX > right) {
            a.footX = right;
            a.speed = -a.speed.abs();
          }
        } else {
          a.footY += dir * pace * step;
          if (a.footY < 608) {
            a.footY = 608;
            a.speed = a.speed.abs();
          }
          final farLimit = a.walk == Walk.rightSidewalk ? 848.0 : 968.0;
          if (a.footY > farLimit) {
            a.footY = farLimit;
            a.speed = -a.speed.abs();
          }
          a.footX = Strip.sidewalkX(a.walk, a.footY);
        }
        if (a.bubbleT > 0) a.bubbleT -= step;
      }
      for (final c in cars) {
        c.depth += c.speed * step;
        if (c.speed >= 0 && c.depth > 1.10) c.depth = -0.08;
        if (c.speed < 0 && c.depth < -0.10) c.depth = 1.08;
      }
      for (final d in dust) {
        d.t += step;
      }
      dust.removeWhere((d) => d.t > 1.05);
      for (final f in floaters) {
        f.t += step;
      }
      floaters.removeWhere((f) => f.t > 1.15);
    }

    if (phase == Phase.playing) {
      timeLeft -= step;
      if (zombiesLeft <= 0) {
        _end(true);
      } else if (timeLeft <= 0 || strikes >= 3) {
        timeLeft = math.max(0, timeLeft);
        _end(false);
      }
    }

    if (phase == Phase.confirm) {
      confirmT += step;
      if (confirmT > 2.2) {
        phase = Phase.playing;
        confirmActor = null;
      }
    }

    setState(() {});
  }

  void _startMission() {
    _spawn();
    panX = 0;
    panY = 0;
    zoom = 1;
    timeLeft = 90;
    mag = 4;
    reserve = 12;
    score = 0;
    combo = 0;
    strikes = 0;
    shots = 0;
    hits = 0;
    won = false;
    toast = '';
    phase = Phase.briefing;
  }

  void _end(bool victory) {
    won = victory;
    phase = Phase.result;
  }

  void _setZoom(double z) {
    zoom = z.clamp(1.0, 6.0);
    _clampPan();
  }

  void _clampPan() {
    final limit = 0.42 * (zoom - 1).clamp(0.0, 5.0);
    panX = panX.clamp(-limit, limit);
    panY = panY.clamp(-limit, limit);
  }

  void _reload() {
    if (reserve <= 0) {
      toast = 'OUT OF AMMO';
      toastT = 1.3;
      return;
    }
    final need = 4 - mag;
    final take = math.min(need, reserve);
    mag += take;
    reserve -= take;
    toast = 'RELOAD';
    toastT = 0.7;
  }

  Offset _aimLocal(Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    return Offset(
      cx + (cx - cx - panX * size.width) / zoom,
      cy + (cy - cy - panY * size.height) / zoom,
    );
  }

  void _fire(Size size) {
    if (phase != Phase.playing) return;
    if (mag <= 0) {
      _reload();
      return;
    }
    mag -= 1;
    shots += 1;
    recoil = 1;
    muzzle = 1;
    HapticFeedback.mediumImpact();

    final fit = SceneFit(size);
    final aim = _aimLocal(size);
    Actor? hit;
    var best = 9999.0;
    for (final a in actors) {
      if (a.down) continue;
      final bob = math.sin(a.phase) * fit.px(4);
      final foot = fit.map(a.footX, a.footY);
      final h = fit.px(Strip.heightPx(a.footY, a.heightM * 1.08));
      final w = h * a.aspect;
      final ax = foot.dx;
      final ay = foot.dy + bob;
      final hw = w * 0.48;
      final hh = h * 0.52;
      final dx = (aim.dx - ax).abs();
      final dy = (aim.dy - (ay - h * 0.48)).abs();
      if (dx < hw && dy < hh) {
        final d = dx + dy;
        if (d < best) {
          best = d;
          hit = a;
        }
      }
    }

    if (hit == null) {
      combo = 0;
      floaters.add(Floater(Strip.imgW / 2, 560, 'MISS', const Color(0xFFD0D0D0)));
      return;
    }

    hits += 1;
    if (hit.kind == Kind.zombie) {
      hit.down = true;
      zombiesLeft -= 1;
      combo += 1;
      final pts = 100 + combo * 15 + (zoom * 8).round();
      score += pts;
      dust.add(Dust(hit.footX, hit.footY));
      floaters.add(
        Floater(hit.footX, hit.footY - 80, '+$pts', const Color(0xFFFFC14A)),
      );
      confirmActor = hit;
      confirmTitle = 'ZOMBIE DOWN';
      confirmBody =
          '${hit.name} vanished in a cartoon dust cloud.\n${hit.line}';
      confirmColor = const Color(0xFFFFC14A);
      confirmT = 0;
      phase = Phase.confirm;
    } else {
      combo = 0;
      strikes += 1;
      score = math.max(0, score - 75);
      hit.spooked = true;
      hit.spookT = 1.5;
      hit.bubble = hit.line;
      hit.bubbleT = 2.1;
      floaters.add(
        Floater(
          hit.footX,
          hit.footY - 80,
          '-75  NOT A ZOMBIE',
          const Color(0xFFFF6B8A),
        ),
      );
      confirmActor = hit;
      confirmTitle = 'WHOOPS';
      final who = hit.kind == Kind.innocent
          ? 'an innocent bystander'
          : 'a tweaker';
      confirmBody =
          '${hit.name} is $who, not a zombie.\n"${hit.line}"\nStrikes: $strikes / 3';
      confirmColor = const Color(0xFFFF6B8A);
      confirmT = 0;
      phase = Phase.confirm;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final box = context.findRenderObject() as RenderBox?;
        if (event.logicalKey == LogicalKeyboardKey.space ||
            event.logicalKey == LogicalKeyboardKey.enter) {
          if (box != null) _fire(box.size);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.keyR) {
          _reload();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.equal ||
            event.logicalKey == LogicalKeyboardKey.add) {
          _setZoom(zoom + 0.35);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.minus) {
          _setZoom(zoom - 0.35);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return Listener(
            onPointerSignal: (signal) {
              if (signal is PointerScrollEvent &&
                  (phase == Phase.playing || phase == Phase.confirm)) {
                _setZoom(zoom - signal.scrollDelta.dy * 0.004);
              }
            },
            child: GestureDetector(
              onScaleStart: (_) => pinchBase = zoom,
              onScaleUpdate: (d) {
                if (phase != Phase.playing && phase != Phase.confirm) return;
                if (d.pointerCount >= 2) {
                  _setZoom(pinchBase * d.scale);
                } else {
                  panX -= d.focalPointDelta.dx / size.width;
                  panY -= d.focalPointDelta.dy / size.height;
                  _clampPan();
                }
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _scene(size),
                  if (zoom >= 2.05 &&
                      (phase == Phase.playing || phase == Phase.confirm))
                    IgnorePointer(child: _scope(size)),
                  if (muzzle > 0)
                    IgnorePointer(
                      child: ColoredBox(
                        color: Color.fromRGBO(255, 196, 80, 0.18 * muzzle),
                      ),
                    ),
                  if (phase == Phase.title) _title(size),
                  if (phase == Phase.briefing) _briefing(size),
                  if (phase == Phase.playing || phase == Phase.confirm)
                    _hud(size),
                  if (phase == Phase.confirm) _confirm(size),
                  if (phase == Phase.result) _result(size),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _scene(Size size) {
    final far = zoom < 2.05;
    final fit = SceneFit(size);
    final plate = phase == Phase.title
        ? 'assets/art/scene_v10.jpg'
        : 'assets/art/bg_strip.jpg';
    return ClipRect(
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..translateByDouble(panX * size.width, panY * size.height + recoil * size.height * 0.012, 0, 1)
          ..scaleByDouble(zoom, zoom, 1, 1),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0xFF07040C)),
            if (phase == Phase.title)
              Image.asset(
                plate,
                fit: BoxFit.cover,
                alignment: Alignment.center,
                filterQuality: FilterQuality.medium,
              )
            else
              Positioned(
                left: fit.ox,
                top: fit.oy,
                width: Strip.imgW * fit.scale,
                height: Strip.imgH * fit.scale,
                child: Image.asset(
                  plate,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            if (phase != Phase.title) ..._crowd(size, fit, far),
            ...dust.map((d) => _dust(fit, d)),
            ...floaters.map((f) => _floater(size, fit, f)),
          ],
        ),
      ),
    );
  }

  List<Widget> _crowd(Size size, SceneFit fit, bool far) {
    final layers = <({double y, Widget child})>[
      for (final c in cars)
        if (c.depth > -0.04 && c.depth < 1.06) (y: c.y, child: _car(fit, c, far)),
      for (final a in actors)
        if (!a.down) (y: a.y, child: _sprite(size, fit, a, far)),
    ]..sort((a, b) => a.y.compareTo(b.y));
    return [for (final layer in layers) layer.child];
  }

  Widget _car(SceneFit fit, Car c, bool far) {
    final h = fit.px(Strip.heightPx(c.footY, c.heightM)) * (far ? 0.96 : 1);
    final w = h * c.aspect;
    final foot = fit.map(c.footX, c.footY);
    Widget img = Image.asset(
      c.asset,
      width: w,
      height: h,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
    if (c.lane > 0) {
      img = Transform.flip(flipX: true, child: img);
    }
    if (far) {
      img = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.92, 0.06, 0.02, 0, 0,
          0.04, 0.92, 0.04, 0, 0,
          0.03, 0.05, 0.90, 0, 0,
          0, 0, 0, 1, 0,
        ]),
        child: img,
      );
    }
    return Positioned(
      left: foot.dx - w / 2,
      top: foot.dy - h,
      width: w,
      height: h,
      child: img,
    );
  }

  Widget _sprite(Size size, SceneFit fit, Actor a, bool far) {
    final bob = math.sin(a.phase) * fit.px(3.2);
    final sway = math.sin(a.phase * 0.6) * fit.px(1.6);
    final h = fit.px(Strip.heightPx(a.footY, a.heightM * 1.08)) * (far ? 0.96 : 1);
    final w = h * a.aspect;
    final foot = fit.map(a.footX, a.footY);
    Widget img = Image.asset(
      a.asset,
      height: h,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
    if (far) {
      img = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.92, 0.06, 0.02, 0, 0,
          0.04, 0.92, 0.04, 0, 0,
          0.03, 0.05, 0.90, 0, 0,
          0, 0, 0, 1, 0,
        ]),
        child: img,
      );
    }
    return Positioned(
      left: foot.dx - w / 2 + sway,
      top: foot.dy - h + bob,
      width: w,
      height: h,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          img,
          if (!far && a.bubbleT > 0)
            Positioned(
              bottom: h * 0.92,
              child: Container(
                constraints: BoxConstraints(maxWidth: size.width * 0.42),
                padding: EdgeInsets.symmetric(
                  horizontal: size.width * 0.02,
                  vertical: size.height * 0.006,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF4D6),
                  borderRadius: BorderRadius.circular(size.width * 0.02),
                ),
                child: Text(
                  a.bubble,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: const Color(0xFF1A1020),
                    fontWeight: FontWeight.w700,
                    fontSize: size.width * 0.028,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dust(SceneFit fit, Dust d) {
    final t = d.t;
    final foot = fit.map(d.x, d.y);
    final w = fit.px(90);
    final h = fit.px(70);
    return Positioned(
      left: foot.dx - w / 2,
      top: foot.dy - h - t * fit.px(18),
      width: w,
      height: h,
      child: CustomPaint(painter: DustPainter(t)),
    );
  }

  Widget _floater(Size size, SceneFit fit, Floater f) {
    final p = fit.map(f.x, f.y - f.t * 36);
    return Positioned(
      left: size.width * 0.08,
      right: size.width * 0.08,
      top: p.dy,
      child: Text(
        f.text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: f.color.withValues(alpha: (1 - f.t).clamp(0, 1)),
          fontWeight: FontWeight.w900,
          fontSize: size.width * 0.045,
          shadows: const [Shadow(color: Colors.black, blurRadius: 6)],
        ),
      ),
    );
  }

  Widget _scope(Size size) {
    return CustomPaint(
      painter: ScopePainter(zoom: zoom),
      size: size,
    );
  }

  Widget _title(Size size) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'assets/art/poster.jpg',
          fit: BoxFit.cover,
          alignment: Alignment.center,
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            width: double.infinity,
            constraints: BoxConstraints(minHeight: size.height * 0.30),
            padding: EdgeInsets.fromLTRB(
              size.width * 0.08,
              size.height * 0.08,
              size.width * 0.08,
              size.height * 0.035,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x0007040C),
                  Color(0xE607040C),
                  Color(0xFF07040C),
                  Color(0xFF07040C),
                ],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _btn(
                  size,
                  'PLAY',
                  const Color(0xFFFF4FA3),
                  Colors.white,
                  _startMission,
                ),
                SizedBox(height: size.height * 0.012),
                Text(
                  'DRAG TO AIM   PINCH OR SCROLL TO ZOOM   TAP FIRE',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: const Color(0xFFFFF6DC),
                    fontWeight: FontWeight.w800,
                    fontSize: size.width * 0.03,
                    decoration: TextDecoration.none,
                    shadows: const [Shadow(color: Colors.black, blurRadius: 8)],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _briefing(Size size) {
    return Container(
      color: const Color(0x9907040C),
      padding: EdgeInsets.fromLTRB(
        size.width * 0.06,
        size.height * 0.06,
        size.width * 0.06,
        size.height * 0.04,
      ),
      child: Column(
        children: [
          Text(
            'TOUR 1',
            style: TextStyle(
              color: const Color(0xFFFFC14A),
              fontWeight: FontWeight.w900,
              letterSpacing: size.width * 0.008,
              fontSize: size.width * 0.04,
            ),
          ),
          SizedBox(height: size.height * 0.012),
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(size.width * 0.04),
            decoration: BoxDecoration(
              color: const Color(0xEE2A1A12),
              borderRadius: BorderRadius.circular(size.width * 0.04),
              border: Border.all(color: const Color(0xFFFFC14A), width: size.width * 0.006),
            ),
            child: Column(
              children: [
                Text(
                  'STRIP NIGHT SHIFT',
                  style: TextStyle(
                    color: const Color(0xFFFFF6DC),
                    fontWeight: FontWeight.w900,
                    fontSize: size.width * 0.055,
                    decoration: TextDecoration.none,
                  ),
                ),
                SizedBox(height: size.height * 0.01),
                ClipRRect(
                  borderRadius: BorderRadius.circular(size.width * 0.03),
                  child: Image.asset(
                    'assets/art/scene_v10.jpg',
                    height: size.height * 0.22,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                SizedBox(height: size.height * 0.012),
                Text(
                  'From the roof they shuffle the same. Zoom in. Shoot zombies. Spare tweakers and innocent bystanders walking the Strip.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: const Color(0xFFFFF6DC),
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                    fontSize: size.width * 0.038,
                    decoration: TextDecoration.none,
                  ),
                ),
                SizedBox(height: size.height * 0.01),
                Text(
                  '6 ZOMBIES   90 SEC   3 STRIKES',
                  style: TextStyle(
                    color: const Color(0xFFFFC14A),
                    fontWeight: FontWeight.w800,
                    fontSize: size.width * 0.032,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          _btn(
            size,
            'START HUNT',
            const Color(0xFF3DDC62),
            const Color(0xFF083014),
            () => phase = Phase.playing,
          ),
        ],
      ),
    );
  }

  Widget _hud(Size size) {
    return Stack(
      children: [
        Positioned(
          top: size.height * 0.015,
          left: size.width * 0.03,
          right: size.width * 0.03,
          child: Row(
            children: [
              _chip(size, 'ZEDS  $zombiesLeft'),
              SizedBox(width: size.width * 0.015),
              _chip(size, 'TIME  ${timeLeft.ceil()}'),
              const Spacer(),
              _chip(size, 'SCORE  $score'),
            ],
          ),
        ),
        Positioned(
          top: size.height * 0.065,
          left: size.width * 0.03,
          child: _chip(size, 'STRIKES  $strikes/3'),
        ),
        Positioned(
          left: size.width * 0.03,
          bottom: size.height * 0.03,
          child: Column(
            children: [
              _round(size, Icons.add, () => _setZoom(zoom + 0.4)),
              SizedBox(height: size.height * 0.01),
              _chip(size, '${zoom.toStringAsFixed(1)}X'),
              SizedBox(height: size.height * 0.01),
              _round(size, Icons.remove, () => _setZoom(zoom - 0.4)),
            ],
          ),
        ),
        Positioned(
          right: size.width * 0.03,
          bottom: size.height * 0.03,
          child: Column(
            children: [
              Text(
                'AMMO  $mag / ${mag + reserve}',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: size.width * 0.036,
                  color: const Color(0xFFFFF6DC),
                  decoration: TextDecoration.none,
                  shadows: const [Shadow(color: Colors.black, blurRadius: 6)],
                ),
              ),
              SizedBox(height: size.height * 0.01),
              GestureDetector(
                onTap: () => _fire(size),
                child: Container(
                  width: size.width * 0.22,
                  height: size.width * 0.22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      colors: [Color(0xFFFFE08A), Color(0xFFFF6A2A)],
                    ),
                    border: Border.all(
                      color: Colors.white,
                      width: size.width * 0.008,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      'FIRE',
                      style: TextStyle(
                        color: const Color(0xFF2A1208),
                        fontWeight: FontWeight.w900,
                        fontSize: size.width * 0.045,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: size.height * 0.01),
              GestureDetector(onTap: _reload, child: _chip(size, 'RELOAD')),
            ],
          ),
        ),
        if (toastT > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: size.height * 0.18,
            child: Text(
              toast,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: size.width * 0.045,
                color: const Color(0xFFFFC14A),
              ),
            ),
          ),
      ],
    );
  }

  Widget _confirm(Size size) {
    final a = confirmActor;
    return Container(
      color: const Color(0xE6121018),
      padding: EdgeInsets.all(size.width * 0.06),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            confirmTitle,
            style: TextStyle(
              fontSize: size.width * 0.08,
              fontWeight: FontWeight.w900,
              color: confirmColor,
            ),
          ),
          SizedBox(height: size.height * 0.015),
          if (a != null)
            Image.asset(a.asset, height: size.height * 0.28, fit: BoxFit.contain),
          SizedBox(height: size.height * 0.012),
          if (a != null)
            Text(
              a.name.toUpperCase(),
              style: TextStyle(
                fontSize: size.width * 0.045,
                fontWeight: FontWeight.w800,
              ),
            ),
          SizedBox(height: size.height * 0.01),
          Text(
            confirmBody,
            textAlign: TextAlign.center,
            style: TextStyle(height: 1.35, fontSize: size.width * 0.036),
          ),
          SizedBox(height: size.height * 0.012),
          if (a != null)
            Text(
              'TELL: ${a.tell}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: size.width * 0.03,
                fontStyle: FontStyle.italic,
                color: Colors.white70,
              ),
            ),
          SizedBox(height: size.height * 0.016),
          Text(
            'SCORE  $score',
            style: TextStyle(
              color: const Color(0xFFFFC14A),
              fontWeight: FontWeight.w900,
              fontSize: size.width * 0.055,
            ),
          ),
        ],
      ),
    );
  }

  Widget _result(Size size) {
    final stars = won ? (strikes == 0 ? 3 : strikes == 1 ? 2 : 1) : 0;
    return Container(
      color: const Color(0xF207040C),
      padding: EdgeInsets.fromLTRB(
        size.width * 0.07,
        size.height * 0.06,
        size.width * 0.07,
        size.height * 0.04,
      ),
      child: Column(
        children: [
          Text(
            won ? 'MISSION COMPLETE' : 'MISSION FAILED',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: size.width * 0.07,
              fontWeight: FontWeight.w900,
              color: won ? const Color(0xFFFFC14A) : const Color(0xFFFF6B8A),
            ),
          ),
          SizedBox(height: size.height * 0.012),
          Text(
            won
                ? 'The Strip stays loud, neon, and only mildly haunted.'
                : strikes >= 3
                    ? 'Too many locals got startled. The night manager is furious.'
                    : 'The clock ran out. Zombies still want a buffet.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: size.width * 0.036),
          ),
          SizedBox(height: size.height * 0.02),
          Text(
            '${'★' * stars}${'☆' * (3 - stars)}',
            style: TextStyle(
              fontSize: size.width * 0.08,
              color: const Color(0xFFFFC14A),
            ),
          ),
          SizedBox(height: size.height * 0.02),
          _reward(size, 'SCORE', '$score'),
          _reward(size, 'ZOMBIES LEFT', '$zombiesLeft'),
          _reward(size, 'STRIKES', '$strikes'),
          _reward(
            size,
            'ACCURACY',
            shots == 0 ? '0%' : '${((hits / shots) * 100).round()}%',
          ),
          _reward(size, 'CHIPS', won ? '${200 + score}' : '${score ~/ 4}'),
          const Spacer(),
          _btn(size, 'PLAY AGAIN', const Color(0xFFFF4FA3), Colors.white, _startMission),
          TextButton(
            onPressed: () => phase = Phase.title,
            child: Text(
              'TITLE',
              style: TextStyle(fontSize: size.width * 0.035),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reward(Size size, String k, String v) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: size.height * 0.006),
      child: Row(
        children: [
          Text(
            k,
            style: TextStyle(
              fontSize: size.width * 0.036,
              color: const Color(0xFFFFF6DC),
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.none,
            ),
          ),
          const Spacer(),
          Text(v, style: TextStyle(fontWeight: FontWeight.w900, fontSize: size.width * 0.042)),
        ],
      ),
    );
  }

  Widget _chip(Size size, String text) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: size.width * 0.03,
        vertical: size.height * 0.009,
      ),
      decoration: BoxDecoration(
        color: const Color(0xF20B0710),
        borderRadius: BorderRadius.circular(size.width * 0.04),
        border: Border.all(color: const Color(0xFFFFD36A), width: size.width * 0.004),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: const Color(0xFFFFF6DC),
          fontWeight: FontWeight.w900,
          fontSize: size.width * 0.034,
          decoration: TextDecoration.none,
        ),
      ),
    );
  }

  Widget _round(Size size, IconData icon, VoidCallback onTap) {
    final d = size.width * 0.11;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: d,
        height: d,
        decoration: BoxDecoration(
          color: const Color(0xDD1A1020),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFFF8A3D), width: size.width * 0.005),
        ),
        child: Icon(icon, color: const Color(0xFFFFC14A), size: d * 0.55),
      ),
    );
  }

  Widget _btn(
    Size size,
    String label,
    Color color,
    Color textColor,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: size.height * 0.07,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(size.width * 0.04),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: size.width * 0.05,
            letterSpacing: size.width * 0.004,
            color: textColor,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }
}

class DustPainter extends CustomPainter {
  DustPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    for (var i = 0; i < 9; i++) {
      final ang = i / 9 * math.pi * 2;
      final dist = size.width * (0.08 + t * 0.28);
      canvas.drawCircle(
        c.translate(math.cos(ang) * dist, math.sin(ang) * dist * 0.7 - t * size.height * 0.2),
        size.width * (0.08 - t * 0.04).clamp(0.02, 0.08),
        Paint()..color = Color.fromRGBO(230, 214, 255, (1 - t).clamp(0, 1)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant DustPainter oldDelegate) => oldDelegate.t != t;
}

class ScopePainter extends CustomPainter {
  ScopePainter({required this.zoom});
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.42;
    final overlay = Path()
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: c, radius: r))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(overlay, Paint()..color = const Color(0xF2141418));
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = const Color(0xFFFF8A3D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.018,
    );
    final hair = Paint()
      ..color = const Color(0xEE111111)
      ..strokeWidth = size.width * 0.003;
    canvas.drawLine(Offset(c.dx - r + size.width * 0.04, c.dy), Offset(c.dx + r - size.width * 0.04, c.dy), hair);
    canvas.drawLine(Offset(c.dx, c.dy - r + size.width * 0.04), Offset(c.dx, c.dy + r - size.width * 0.04), hair);
    canvas.drawCircle(c, size.width * 0.006, Paint()..color = const Color(0xFFFF3B3B));
    final tp = TextPainter(
      text: TextSpan(
        text: '${zoom.toStringAsFixed(0)}X',
        style: TextStyle(
          color: const Color(0xFFFF8A3D),
          fontWeight: FontWeight.w900,
          fontSize: size.width * 0.04,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - r - size.height * 0.03));
  }

  @override
  bool shouldRepaint(covariant ScopePainter oldDelegate) => oldDelegate.zoom != zoom;
}
