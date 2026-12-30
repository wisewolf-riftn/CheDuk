import 'dart:math';

import '../game/engine.dart';
import '../game/hex.dart';
import '../game/model.dart';
import 'actions.dart';
import 'profiles.dart';

double pieceValue(PieceType type) => switch (type) {
  PieceType.chief => 0,
  PieceType.diplomat => 8,
  PieceType.envoy => 6,
  PieceType.ambassador => 5,
  PieceType.spy => 5,
  PieceType.guard => 4,
};

class PositionFeatures {
  PositionFeatures(CheDukGame game) {
    for (final piece in game.state.pieces.where(
      (piece) => piece.position != null,
    )) {
      final moves = game.legalMoves(piece.id);
      attacks[piece.team]!.addAll(moves);
      mobility[piece.team] = mobility[piece.team]! + moves.length;
    }
  }
  final attacks = {Team.red: <Hex>{}, Team.blue: <Hex>{}};
  final mobility = {Team.red: 0, Team.blue: 0};
}

/// Directed, obstruction-free spy distances, computed once for each opening.
class EvaluationContext {
  EvaluationContext(GameState state) {
    for (final team in Team.values) {
      final goals = Hex.cells.where(
        (cell) => state.isInTerritory(team.opponent, cell),
      );
      distances[team] = _spyDistances(team, goals);
    }
  }
  final distances = <Team, Map<Hex, int>>{};
  int spyDistance(Team team, Hex cell) => distances[team]![cell] ?? 99;

  static Map<Hex, int> _spyDistances(Team team, Iterable<Hex> goals) {
    final result = {for (final cell in goals) cell: 0};
    final queue = result.keys.toList();
    final directions = team == Team.red ? [2, 3, 4, 5] : [0, 1, 2, 5];
    for (var index = 0; index < queue.length; index++) {
      final cell = queue[index];
      for (final direction in directions) {
        final delta = Hex.directions[direction];
        final previous = Hex(cell.q - delta.q, cell.r - delta.r);
        if (previous.isOnBoard && !result.containsKey(previous)) {
          result[previous] = result[cell]! + 1;
          queue.add(previous);
        }
      }
    }
    return result;
  }
}

class BotAgent {
  BotAgent(this.spec, this.random, this.settings);
  final PlayerSpec spec;
  final Random random;
  final SearchSettings settings;
  int searchNodes = 0;

  Hex chooseEmbassy(GameState initial, Team team) {
    final choices = CheDukGame.embassyCandidates(team).toList()
      ..sort(
        (a, b) => canonical(team, a).label.compareTo(canonical(team, b).label),
      );
    if (spec.embassy == EmbassyStrategy.random) {
      return choices[random.nextInt(choices.length)];
    }
    final chief = initial.pieces.firstWhere(
      (piece) => piece.team == team && piece.type == PieceType.chief,
    );
    double score(Hex cell) {
      final setup = initial.copyWith(embassies: {team: Embassy(cell)});
      final size = Hex.cells
          .where((target) => setup.isInTerritory(team, target))
          .length;
      final capacity = setup.emptyTerritory(team).length - 1;
      return switch (spec.embassy) {
        EmbassyStrategy.near => -CheDukGame.embassyDistance(
          team,
          cell,
        ).toDouble(),
        EmbassyStrategy.wide => size.toDouble(),
        EmbassyStrategy.safe =>
          -chief.position!.distanceTo(cell) -
              max(0, CheDukGame.spyAllowance(team, cell) - capacity) * 8.0,
        EmbassyStrategy.random => 0,
      };
    }

    return _bestCell(choices, score);
  }

  Hex chooseSpyPlacement(CheDukGame game, EvaluationContext context) {
    final state = game.state;
    final team = state.turn;
    final choices = state.emptyTerritory(team).toList()
      ..sort(
        (a, b) => canonical(team, a).label.compareTo(canonical(team, b).label),
      );
    if (spec.spies == SpyStrategy.random) {
      return choices[random.nextInt(choices.length)];
    }
    final allies = state.pieces
        .where(
          (piece) =>
              piece.team == team &&
              piece.type == PieceType.spy &&
              piece.position != null,
        )
        .toList();
    final chief = state.pieces
        .firstWhere(
          (piece) => piece.team == team && piece.type == PieceType.chief,
        )
        .position!;
    final features = PositionFeatures(game);
    return _bestCell(choices, (cell) {
      final distance = context.spyDistance(team, cell);
      final spread = allies.isEmpty
          ? 0
          : allies.map((piece) => piece.position!.distanceTo(cell)).reduce(min);
      final danger = features.attacks[team.opponent]!.contains(cell) ? 8 : 0;
      return switch (spec.spies) {
        SpyStrategy.frontline => -distance * 6.0 - danger,
        SpyStrategy.spread => -distance * 3.0 + min(spread, 5) * 3 - danger,
        SpyStrategy.defensive =>
          -chief.distanceTo(cell) * 3.0 + min(spread, 3) - danger,
        SpyStrategy.random => 0,
      };
    });
  }

  Hex _bestCell(List<Hex> cells, double Function(Hex) score) {
    var best = double.negativeInfinity;
    final tied = <Hex>[];
    for (final cell in cells) {
      final value = score(cell);
      if (value > best + 1e-9) {
        best = value;
        tied.clear();
      }
      if ((value - best).abs() < 1e-9) tied.add(cell);
    }
    return tied[random.nextInt(tied.length)];
  }

  SimAction chooseAction(CheDukGame game, EvaluationContext context) {
    final actions = legalActions(game);
    if (actions.isEmpty) {
      throw StateError(
        'The engine must settle automatic passes before agent input.',
      );
    }
    if (spec.profile.randomPlay) return actions[random.nextInt(actions.length)];
    final winning = actions
        .where((action) => _winsImmediately(game.state, action))
        .toList();
    if (winning.isNotEmpty) return winning[random.nextInt(winning.length)];
    final team = game.state.turn;
    final features = PositionFeatures(game);
    final ranked = _ordered(game, actions, features, context);
    final scores = <(SimAction, double)>[];
    for (final action in ranked.take(settings.beam)) {
      final branch = game.fork();
      applyResolved(branch, action, context);
      searchNodes++;
      var value = evaluate(branch, team, context);
      if (settings.depth >= 2 &&
          branch.state.phase == GamePhase.playing &&
          branch.state.turn != team) {
        var worst = double.infinity;
        final replies = _ordered(
          branch,
          legalActions(branch),
          PositionFeatures(branch),
          context,
        );
        for (final reply in replies.take(settings.replyBeam)) {
          final response = branch.fork();
          applyResolved(response, reply, context);
          searchNodes++;
          worst = min(worst, evaluate(response, team, context));
        }
        if (worst != double.infinity) value = worst;
      }
      value -= branch.currentRepetitionCount * .2;
      scores.add((action, value));
    }
    scores.sort((a, b) => b.$2.compareTo(a.$2));
    final best = scores.first.$2;
    final nearBest = scores
        .where((entry) => entry.$2 >= best - 5)
        .take(3)
        .toList();
    if (random.nextDouble() < spec.profile.exploration && nearBest.length > 1) {
      return nearBest[random.nextInt(nearBest.length)].$1;
    }
    final tied = scores
        .where((entry) => (entry.$2 - best).abs() < 1e-9)
        .toList();
    return tied[random.nextInt(tied.length)].$1;
  }

  bool _winsImmediately(GameState state, SimAction action) {
    if (action.kind == ActionKind.collectIntel) {
      return state.intel[state.turn]! == 4;
    }
    if (action.kind != ActionKind.move) return false;
    if (state.pieceAt(action.destination!)?.type == PieceType.chief) {
      return true;
    }
    final enemy = state.embassies[state.turn.opponent]!;
    return state.piece(action.pieceId).type == PieceType.spy &&
        action.destination == enemy.position &&
        !enemy.hasEverBeenOccupied &&
        state.intel[state.turn]! == 4;
  }

  List<SimAction> _ordered(
    CheDukGame game,
    List<SimAction> actions,
    PositionFeatures features,
    EvaluationContext context,
  ) {
    // Seeded shuffle breaks equal ordering without introducing a color preference.
    final ordered = [...actions]..shuffle(random);
    final inDanger = _chiefAttacked(game.state, features);
    final priorities = {
      for (final action in ordered)
        action:
            _priority(game, action, features, context) +
            // Keep every defence inside the beam: besides moving the chief or
            // taking the attacker, this covers blocks and moving a bridge away.
            (inDanger && _savesChief(game, action, context) ? 20000 : 0),
    };
    ordered.sort((a, b) => priorities[b]!.compareTo(priorities[a]!));
    return ordered;
  }

  bool _chiefAttacked(GameState state, PositionFeatures features) {
    final chief = state.pieces
        .where(
          (piece) => piece.team == state.turn && piece.type == PieceType.chief,
        )
        .firstOrNull
        ?.position;
    return chief != null &&
        features.attacks[state.turn.opponent]!.contains(chief);
  }

  /// Whether the acting team's threatened chief is safe after [action].
  bool _savesChief(
    CheDukGame game,
    SimAction action,
    EvaluationContext context,
  ) {
    final team = game.state.turn;
    final branch = game.fork();
    applyResolved(branch, action, context);
    if (branch.state.result != null) {
      return branch.state.result!.winner != team.opponent;
    }
    final chief = branch.state.pieces
        .firstWhere(
          (piece) => piece.team == team && piece.type == PieceType.chief,
        )
        .position;
    return !PositionFeatures(branch).attacks[team.opponent]!.contains(chief);
  }

  double _priority(
    CheDukGame game,
    SimAction action,
    PositionFeatures features,
    EvaluationContext context,
  ) {
    final state = game.state;
    final actor = state.piece(action.pieceId);
    final team = state.turn;
    if (_winsImmediately(state, action)) return 1e9;
    if (action.kind == ActionKind.collectIntel) return spec.profile.intel * 12;
    if (action.kind == ActionKind.repatriate ||
        action.kind == ActionKind.reviveAmbassador) {
      return spec.profile.material * 8;
    }
    final destination = action.destination!;
    final target = state.pieceAt(destination);
    var score = 0.0;
    if (target != null) {
      score += pieceValue(target.type) * spec.profile.material * 8;
      if (target.type == PieceType.spy &&
          state.intel[target.team]! >= 3 &&
          state.isInTerritory(team, target.position!)) {
        score += 5000;
      }
    }
    final ownChief = state.pieces
        .where((piece) => piece.team == team && piece.type == PieceType.chief)
        .firstOrNull;
    if (ownChief?.position != null &&
        features.attacks[team.opponent]!.contains(ownChief!.position)) {
      if (actor.type == PieceType.chief &&
          !features.attacks[team.opponent]!.contains(destination)) {
        score += 5000;
      }
      if (target != null &&
          game.legalMoves(target.id).contains(ownChief.position)) {
        score += 5000;
      }
    }
    if (actor.type == PieceType.spy) {
      score +=
          (context.spyDistance(team, actor.position!) -
              context.spyDistance(team, destination)) *
          spec.profile.spyProgress *
          4;
      if (destination == state.embassies[team.opponent]!.position) {
        score += spec.profile.embassy * 12;
      }
    }
    if (features.attacks[team.opponent]!.contains(destination)) {
      score -= (actor.type == PieceType.chief
          ? 5000
          : pieceValue(actor.type) * spec.profile.safety * 2);
    }
    if (action.kind == ActionKind.returnSpy) score -= 15;
    final enemyChief = state.pieces
        .where((piece) => piece.team != team && piece.type == PieceType.chief)
        .firstOrNull;
    if (enemyChief?.position != null && actor.position != null) {
      score +=
          (actor.position!.distanceTo(enemyChief!.position!) -
              destination.distanceTo(enemyChief.position!)) *
          spec.profile.pressure;
    }
    return score;
  }

  /// Common adversarial spawn policy, shared by real play and search branches.
  /// The opponent chooses the least useful legal square for the returning spy.
  Hex chooseRepatriationDestination(
    CheDukGame game,
    EvaluationContext context,
  ) {
    final owner = game.state.turn;
    final choices =
        game.repatriationDestinations(game.state.pendingSpyId!).toList()..sort(
          (a, b) =>
              canonical(owner, a).label.compareTo(canonical(owner, b).label),
        );
    final attacks = PositionFeatures(game).attacks[owner.opponent]!;
    choices.sort((a, b) {
      final sa =
          context.spyDistance(owner, a) * 3 + (attacks.contains(a) ? 8 : 0);
      final sb =
          context.spyDistance(owner, b) * 3 + (attacks.contains(b) ? 8 : 0);
      final order = sb.compareTo(sa);
      return order != 0
          ? order
          : canonical(owner, a).label.compareTo(canonical(owner, b).label);
    });
    return choices.first;
  }

  void applyResolved(
    CheDukGame game,
    SimAction action,
    EvaluationContext context,
  ) {
    action.apply(game);
    if (game.state.phase == GamePhase.choosingRepatriation) {
      game.chooseRepatriationDestination(
        chooseRepatriationDestination(game, context),
      );
    }
  }

  double evaluate(
    CheDukGame game,
    Team perspective,
    EvaluationContext context,
  ) {
    final state = game.state;
    if (state.result != null) {
      if (state.result!.winner == null) return 0;
      return state.result!.winner == perspective ? 1e9 : -1e9;
    }
    final p = spec.profile;
    final features = PositionFeatures(game);
    double side(Team team) {
      var value = pow(state.intel[team]!, 1.65).toDouble() * p.intel;
      final chief = state.pieces
          .where((piece) => piece.team == team && piece.type == PieceType.chief)
          .firstOrNull
          ?.position;
      final enemyChief = state.pieces
          .where((piece) => piece.team != team && piece.type == PieceType.chief)
          .firstOrNull
          ?.position;
      for (final piece in state.pieces.where(
        (piece) => piece.team == team && piece.position != null,
      )) {
        final cell = piece.position!;
        value += pieceValue(piece.type) * p.material;
        final attacked = features.attacks[team.opponent]!.contains(cell);
        if (piece.type == PieceType.chief && attacked) {
          value -= state.turn == team.opponent ? 20000 : 600;
        }
        if (attacked) value -= pieceValue(piece.type) * p.safety * .6;
        if (enemyChief != null && piece.type != PieceType.chief) {
          value += p.pressure * 5 / (1 + cell.distanceTo(enemyChief));
        }
        if (piece.type == PieceType.guard && chief != null) {
          value += p.safety * 2 / (1 + cell.distanceTo(chief));
        }
        if (piece.type == PieceType.spy) {
          value += p.spyProgress * max(0, 8 - context.spyDistance(team, cell));
          if (state.isInTerritory(team.opponent, cell)) {
            if (game.isSpyBlocked(piece)) {
              value -= p.denial * 2;
            } else {
              value += p.spyProgress * 2;
              if (state.intel[team]! == 4) {
                value += state.turn == team ? 20000 : 800;
              }
            }
          }
        }
      }
      value += features.mobility[team]! * p.mobility;
      if (state.embassies[team]!.isOccupied) value -= p.embassy * 2;
      return value;
    }

    return side(perspective) - side(perspective.opponent);
  }
}
