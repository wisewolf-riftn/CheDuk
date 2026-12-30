import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../game/engine.dart';
import '../game/hex.dart';
import '../game/model.dart';

const redColor = Color(0xFFC53E46);
const blueColor = Color(0xFF376BC4);
const inkColor = Color(0xFF263B38);
const accentColor = Color(0xFF277B68);

Color teamColor(Team team) => team == Team.red ? redColor : blueColor;

class HexBoard extends StatelessWidget {
  const HexBoard({
    super.key,
    required this.state,
    required this.targets,
    required this.onCellTap,
    this.selectedCell,
    this.showTerritories = true,
    this.showCoordinates = false,
  });

  final GameState state;
  final Set<Hex> targets;
  final ValueChanged<Hex> onCellTap;
  final Hex? selectedCell;
  final bool showTerritories;
  final bool showCoordinates;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: _BoardGeometry.aspectRatio,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final geometry = _BoardGeometry(constraints.maxWidth);
        return Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _BoardPainter(
                  state: state,
                  targets: targets,
                  selected: selectedCell,
                  geometry: geometry,
                  showTerritories: showTerritories,
                ),
              ),
            ),
            for (final cell in Hex.cells) _tile(context, cell, geometry),
          ],
        );
      },
    ),
  );

  Widget _tile(BuildContext context, Hex cell, _BoardGeometry geometry) {
    final piece = state.pieceAt(cell);
    final center = geometry.center(cell);
    final r = geometry.radius;
    final embassyTeam = state.embassies.entries
        .where((entry) => entry.value.position == cell)
        .firstOrNull
        ?.key;
    final embassy = embassyTeam == null ? null : state.embassies[embassyTeam];
    final isCandidate =
        state.phase == GamePhase.choosingEmbassy && targets.contains(cell);
    final description =
        '${cell.label}${piece == null ? ', 빈 칸' : ', ${piece.team.label} ${piece.type.label}'}'
        '${targets.contains(cell) ? ', 선택 가능' : ''}'
        '${embassyTeam == null ? '' : ', ${embassyTeam.label} 대사관'}';
    return Positioned(
      left: center.dx - r * math.sqrt(3) / 2,
      top: center.dy - r,
      width: r * math.sqrt(3),
      height: r * 2,
      child: Semantics(
        label: description,
        button: true,
        child: Tooltip(
          message: description,
          child: ClipPath(
            clipper: const _HexClipper(),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: ValueKey('cell-${cell.label}'),
                onTap: () => onCellTap(cell),
                hoverColor: accentColor.withValues(alpha: .13),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (piece != null)
                      Padding(
                        padding: EdgeInsets.only(bottom: r * .15),
                        child: Image.asset(
                          piece.asset,
                          width: r * 1.44,
                          height: r * 1.44,
                          excludeFromSemantics: true,
                        ),
                      ),
                    if (isCandidate)
                      Text(
                        '${CheDukGame.embassyDistance(state.turn, cell)}',
                        style: TextStyle(
                          fontSize: r * .65,
                          fontWeight: FontWeight.w800,
                          color: teamColor(state.turn),
                        ),
                      ),
                    if (isCandidate)
                      Positioned(
                        bottom: r * .21,
                        child: Text(
                          '첩자 ${CheDukGame.spyAllowance(state.turn, cell)}',
                          style: TextStyle(
                            fontSize: (r * .26).clamp(7, 13),
                            fontWeight: FontWeight.w700,
                            color: teamColor(state.turn),
                          ),
                        ),
                      ),
                    if (piece != null)
                      Positioned(
                        bottom: r * .21,
                        child: Text(
                          piece.type.label,
                          style: TextStyle(
                            fontSize: (r * .26).clamp(7, 13),
                            fontWeight: FontWeight.w700,
                            color: teamColor(piece.team),
                          ),
                        ),
                      ),
                    if (embassy != null)
                      Positioned(
                        top: r * .13,
                        right: r * .25,
                        child: Icon(
                          embassy.isOccupied ? Icons.flag : Icons.outlined_flag,
                          size: (r * .42).clamp(10, 20),
                          color: embassy.isOccupied
                              ? const Color(0xFF9C640D)
                              : teamColor(embassyTeam!),
                        ),
                      ),
                    if (showCoordinates)
                      Positioned(
                        top: r * .13,
                        left: r * .28,
                        child: Text(
                          cell.label,
                          style: TextStyle(
                            fontSize: (r * .23).clamp(7, 11),
                            color: inkColor.withValues(alpha: .55),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BoardGeometry {
  _BoardGeometry(double width) : radius = width / (9.5 * math.sqrt(3));
  static const aspectRatio = 9.5 * 1.7320508075688772 / 12.5;
  final double radius;

  Offset center(Hex cell) => Offset(
    (cell.column + (cell.row.isEven ? .5 : 0) + .5) * math.sqrt(3) * radius,
    radius + 1.5 * radius * cell.row,
  );
}

Path _hexPath(Offset center, double radius) {
  final path = Path();
  for (var i = 0; i < 6; i++) {
    final angle = -math.pi / 2 + i * math.pi / 3;
    final point = center + Offset(math.cos(angle), math.sin(angle)) * radius;
    if (i == 0) {
      path.moveTo(point.dx, point.dy);
    } else {
      path.lineTo(point.dx, point.dy);
    }
  }
  return path..close();
}

class _HexClipper extends CustomClipper<Path> {
  const _HexClipper();
  @override
  Path getClip(Size size) =>
      _hexPath(Offset(size.width / 2, size.height / 2), size.height / 2);
  @override
  bool shouldReclip(_HexClipper oldClipper) => false;
}

class _BoardPainter extends CustomPainter {
  _BoardPainter({
    required this.state,
    required this.targets,
    required this.selected,
    required this.geometry,
    required this.showTerritories,
  });
  final GameState state;
  final Set<Hex> targets;
  final Hex? selected;
  final _BoardGeometry geometry;
  final bool showTerritories;

  @override
  void paint(Canvas canvas, Size size) {
    for (final cell in Hex.cells) {
      final center = geometry.center(cell);
      final path = _hexPath(center, geometry.radius * .96);
      var color = (cell.row + cell.column).isEven
          ? const Color(0xFFF9F6EF)
          : const Color(0xFFF0EDE4);
      if (showTerritories) {
        if (state.isInTerritory(Team.red, cell)) {
          color = const Color(0xFFF8E0DC);
        }
        if (state.isInTerritory(Team.blue, cell)) {
          color = const Color(0xFFDCE7F8);
        }
      }
      if (state.phase == GamePhase.choosingEmbassy && targets.contains(cell)) {
        color = state.turn == Team.red
            ? const Color(0xFFF8E0DC)
            : const Color(0xFFDCE7F8);
      }
      if (cell == selected) color = const Color(0xFFD6EBDF);
      canvas.drawPath(path, Paint()..color = color);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xFFD4D8CC),
      );
      final embassy = state.embassies.values
          .where((value) => value.position == cell)
          .firstOrNull;
      if (embassy != null) {
        canvas.drawPath(
          _hexPath(center, geometry.radius * .86),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = const Color(0xFFBA8C32),
        );
      }
      if (cell == selected) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = accentColor,
        );
      } else if (targets.contains(cell) &&
          state.phase != GamePhase.choosingEmbassy) {
        if (state.pieceAt(cell) == null) {
          canvas.drawCircle(
            center,
            geometry.radius * .16,
            Paint()..color = accentColor.withValues(alpha: .7),
          );
        } else {
          canvas.drawPath(
            _hexPath(center, geometry.radius * .87),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..color = accentColor,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_BoardPainter oldDelegate) => true;
}
