import 'dart:isolate';
import 'dart:math';

import '../game/engine.dart';
import '../game/hex.dart';
import '../game/model.dart';
import 'actions.dart';
import 'agent.dart';
import 'experiment.dart';

class _CoinRandom implements Random {
  const _CoinRandom(this.value);
  final int value;
  @override
  int nextInt(int max) => value % max;
  @override
  bool nextBool() => value.isOdd;
  @override
  double nextDouble() => value / 2;
}

Map<String, int> _metrics() => {
  'moves': 0,
  'captures': 0,
  'generalIntel': 0,
  'automaticIntel': 0,
  'returns': 0,
  'repatriations': 0,
  'revivals': 0,
  'occupations': 0,
  'liberations': 0,
  'passes': 0,
  for (final type in PieceType.values) 'captured_${type.name}': 0,
};

Map<String, dynamic> runGame(
  GameJob job,
  ExperimentConfig config, {
  bool trace = false,
}) {
  final redSpec = job.swapped ? job.b : job.a;
  final blueSpec = job.swapped ? job.a : job.b;
  final agents = {
    Team.red: BotAgent(
      redSpec,
      Random(mixedSeed(job.seed, job.swapped ? 2 : 1)),
      config.search,
    ),
    Team.blue: BotAgent(
      blueSpec,
      Random(mixedSeed(job.seed, job.swapped ? 1 : 2)),
      config.search,
    ),
  };
  final aWinsCoin = Random(mixedSeed(job.seed, 3)).nextBool();
  final redWinsCoin = aWinsCoin != job.swapped;
  final game = CheDukGame(
    random: _CoinRandom(redWinsCoin ? 0 : 1),
    recordHistory: trace,
  );
  final initial = game.state;
  final redFixed = job.swapped ? job.embassyB : job.embassyA;
  final blueCanonical = job.swapped ? job.embassyA : job.embassyB;
  // Both policies see the same uncommitted state; blue cannot peek at red's choice.
  final redEmbassy =
      redFixed ?? agents[Team.red]!.chooseEmbassy(initial, Team.red);
  final blueEmbassy = blueCanonical == null
      ? agents[Team.blue]!.chooseEmbassy(initial, Team.blue)
      : mirrored(blueCanonical);
  game.chooseEmbassy(redEmbassy);
  game.chooseEmbassy(blueEmbassy);
  if (game.state.phase == GamePhase.choosingOrder) {
    final first = switch (config.tieOrder) {
      TieOrder.first => true,
      TieOrder.second => false,
      TieOrder.random => agents[game.state.turn]!.random.nextBool(),
    };
    game.chooseOrder(playFirst: first);
  }
  final context = EvaluationContext(game.state);
  final fixedSpies = {
    Team.red: job.swapped ? job.spiesB : job.spiesA,
    Team.blue: (job.swapped ? job.spiesA : job.spiesB)?.map(mirrored).toList(),
  };
  for (final team in Team.values) {
    final cells = fixedSpies[team];
    if (cells != null && cells.length != game.state.spyQuotas[team]) {
      throw FormatException(
        '${team.label} spy list has ${cells.length} cells; opening requires ${game.state.spyQuotas[team]}.',
      );
    }
  }
  while (game.state.phase == GamePhase.placingSpies) {
    final team = game.state.turn;
    final cell =
        fixedSpies[team]?[game.spiesPlaced(team)] ??
        agents[team]!.chooseSpyPlacement(game, context);
    if (!game.state.emptyTerritory(team).contains(cell)) {
      throw FormatException(
        'Illegal fixed ${team.label} spy cell ${cell.label}.',
      );
    }
    game.placeSpy(cell);
  }
  Map<String, dynamic> opening(Team team) {
    final state = game.state;
    final cells = state.pieces
        .where(
          (piece) =>
              piece.team == team &&
              piece.type == PieceType.spy &&
              piece.position != null,
        )
        .map((piece) => piece.position!)
        .toList();
    final distances = cells
        .map((cell) => context.spyDistance(team, cell))
        .toList();
    var spread = 0.0;
    var pairs = 0;
    for (var a = 0; a < cells.length; a++) {
      for (var b = a + 1; b < cells.length; b++) {
        spread += cells[a].distanceTo(cells[b]);
        pairs++;
      }
    }
    final spec = team == Team.red ? redSpec : blueSpec;
    return {
      'embassy': state.embassies[team]!.position.label,
      'canonicalEmbassy': canonical(
        team,
        state.embassies[team]!.position,
      ).label,
      'distance': CheDukGame.embassyDistance(
        team,
        state.embassies[team]!.position,
      ),
      'territoryCells': Hex.cells
          .where((cell) => state.isInTerritory(team, cell))
          .length,
      'spyCount': cells.length,
      'spies': cells.map((cell) => cell.label).toList(),
      'canonicalSpies': cells
          .map((cell) => canonical(team, cell).label)
          .toList(),
      'spyFrontDistance': distances.isEmpty
          ? 0.0
          : distances.reduce((a, b) => a + b) / distances.length,
      'spySpread': pairs == 0 ? 0.0 : spread / pairs,
      'embassyStrategy': (team == Team.red ? redFixed : blueCanonical) == null
          ? spec.embassy.name
          : 'fixed',
      'spyStrategy': fixedSpies[team] == null ? spec.spies.name : 'fixed',
    };
  }

  final openings = {Team.red: opening(Team.red), Team.blue: opening(Team.blue)};
  final metrics = {Team.red: _metrics(), Team.blue: _metrics()};
  final traceRows = <Map<String, dynamic>>[];
  final initialBoard = trace
      ? [
          for (final piece in game.state.pieces)
            if (piece.position != null)
              {
                'team': piece.team.name,
                'type': piece.type.name,
                'cell': piece.position!.label,
              },
        ]
      : null;
  var decisions = 0;
  int? firstIntelTurn, firstCaptureTurn;
  var peakIntelLead = 0;
  while (game.state.phase == GamePhase.playing &&
      game.state.turnNumber <= config.maxTurns) {
    final before = game.state;
    final actor = before.turn;
    final action = agents[actor]!.chooseAction(game, context);
    action.apply(game);
    Hex? repatriationCell;
    if (game.state.phase == GamePhase.choosingRepatriation) {
      repatriationCell = agents[actor.opponent]!.chooseRepatriationDestination(
        game,
        context,
      );
      game.chooseRepatriationDestination(repatriationCell);
    }
    decisions++;
    final after = game.state;
    final counters = metrics[actor]!;
    final actionCounter = switch (action.kind) {
      ActionKind.move => 'moves',
      ActionKind.collectIntel => 'generalIntel',
      ActionKind.returnSpy => 'returns',
      ActionKind.repatriate => 'repatriations',
      ActionKind.reviveAmbassador => 'revivals',
    };
    counters[actionCounter] = counters[actionCounter]! + 1;
    for (final victim in before.pieces.where(
      (piece) => piece.status == PieceStatus.onBoard,
    )) {
      if (after.piece(victim.id).status == PieceStatus.captured) {
        counters['captures'] = counters['captures']! + 1;
        counters['captured_${victim.type.name}'] =
            counters['captured_${victim.type.name}']! + 1;
        firstCaptureTurn ??= before.turnNumber;
      }
    }
    for (final team in Team.values) {
      final wasOccupied = before.embassies[team]!.isOccupied;
      final occupied = after.embassies[team]!.isOccupied;
      if (!wasOccupied && occupied) {
        counters['occupations'] = counters['occupations']! + 1;
      }
      if (wasOccupied && !occupied) {
        counters['liberations'] = counters['liberations']! + 1;
      }
    }
    final intelDelta = after.intel[actor]! - before.intel[actor]!;
    if (intelDelta > 0) {
      firstIntelTurn ??= before.turnNumber;
      if (action.kind != ActionKind.collectIntel) {
        counters['automaticIntel'] = counters['automaticIntel']! + intelDelta;
      }
    }
    peakIntelLead = max(
      peakIntelLead,
      (after.intel[Team.red]! - after.intel[Team.blue]!).abs(),
    );
    final passes = max(0, after.turnNumber - before.turnNumber - 1);
    var passingTeam = actor.opponent;
    for (var i = 0; i < passes; i++) {
      metrics[passingTeam]!['passes'] = metrics[passingTeam]!['passes']! + 1;
      passingTeam = passingTeam.opponent;
    }
    if (trace) {
      traceRows.add({
        'turn': before.turnNumber,
        'team': actor.name,
        ...action.toJson(before),
        'repatriationCell': repatriationCell?.label,
        'intel': {for (final team in Team.values) team.name: after.intel[team]},
        'board': [
          for (final piece in after.pieces)
            if (piece.position != null)
              {
                'team': piece.team.name,
                'type': piece.type.name,
                'cell': piece.position!.label,
              },
        ],
      });
    }
  }
  final ended = game.state.phase == GamePhase.finished;
  final passes = metrics.values
      .map((value) => value['passes']!)
      .reduce((a, b) => a + b);
  return {
    'id': job.id,
    'pairId': job.pairId,
    'seed': job.seed,
    'experiment': job.experiment,
    'swapped': job.swapped,
    'redProfile': redSpec.profile.name,
    'blueProfile': blueSpec.profile.name,
    'firstPlayer': game.state.firstPlayer!.name,
    'orderChooser': game.state.orderChooser?.name,
    'winner': ended ? game.state.result!.winner?.name : null,
    'status': ended ? 'finished' : 'censored',
    'endReason': ended ? game.state.result!.reason.name : 'turnLimit',
    'turns': decisions + passes,
    'decisions': decisions,
    'redOpening': openings[Team.red],
    'blueOpening': openings[Team.blue],
    'redMetrics': metrics[Team.red],
    'blueMetrics': metrics[Team.blue],
    'redIntel': game.state.intel[Team.red],
    'blueIntel': game.state.intel[Team.blue],
    'firstIntelTurn': firstIntelTurn,
    'firstCaptureTurn': firstCaptureTurn,
    'peakIntelLead': peakIntelLead,
    'redSearchNodes': agents[Team.red]!.searchNodes,
    'blueSearchNodes': agents[Team.blue]!.searchNodes,
    if (trace) 'trace': traceRows,
    if (trace) 'initialBoard': initialBoard,
    if (trace)
      'history': game.history
          .map(
            (event) => {
              'text': event.text,
              'team': event.team?.name,
              'turn': event.turnNumber,
            },
          )
          .toList(),
  };
}

/// Record of the color-swapped leg [job], derived from its already played
/// partner [game] instead of searching the same moves again.
///
/// The rules are symmetric under a half turn of the board and both legs use the
/// same seeds, so the swapped leg is always the mirror image of the first one.
/// Traces are not mirrored; traced legs are played for real.
Map<String, dynamic> mirroredGame(Map<String, dynamic> game, GameJob job) {
  String? swapTeam(Object? team) =>
      team == null ? null : Team.values.byName(team as String).opponent.name;
  Map<String, dynamic> swapOpening(Object? opening) {
    final source = Map<String, dynamic>.from(opening as Map);
    String flip(Object? cell) => mirrored(parseCell(cell as String)).label;
    return {
      ...source,
      'embassy': flip(source['embassy']),
      'spies': (source['spies'] as List).map(flip).toList(),
    };
  }

  return {
    for (final MapEntry(:key, :value) in game.entries)
      if (!const {'trace', 'initialBoard', 'history'}.contains(key))
        key: switch (key) {
          'id' => job.id,
          'swapped' => job.swapped,
          'firstPlayer' || 'orderChooser' || 'winner' => swapTeam(value),
          'redOpening' => swapOpening(game['blueOpening']),
          'blueOpening' => swapOpening(game['redOpening']),
          'redMetrics' => {...game['blueMetrics'] as Map<String, int>},
          'blueMetrics' => {...game['redMetrics'] as Map<String, int>},
          _ when key.startsWith('red') => game['blue${key.substring(3)}'],
          _ when key.startsWith('blue') => game['red${key.substring(4)}'],
          _ => value,
        },
  };
}

List<Map<String, dynamic>> _runBatch(
  List<GameJob> batch,
  ExperimentConfig config,
) {
  final results = <Map<String, dynamic>>[];
  for (var i = 0; i < batch.length; i++) {
    final job = batch[i];
    final trace = job.id < config.traceGames;
    final followsPartner =
        i > 0 &&
        job.swapped &&
        !batch[i - 1].swapped &&
        batch[i - 1].pairId == job.pairId;
    results.add(
      followsPartner && !trace
          ? mirroredGame(results.last, job)
          : runGame(job, config, trace: trace),
    );
  }
  return results;
}

Future<List<Map<String, dynamic>>> runExperiment(
  List<GameJob> jobs,
  ExperimentConfig config, {
  int workers = 1,
  void Function(int completed, int total)? onProgress,
}) async {
  if (workers < 1) throw const FormatException('workers must be positive.');
  var next = 0;
  final results = <Map<String, dynamic>>[];
  Future<void> worker() async {
    while (next < jobs.length) {
      final start = next;
      // An even batch size keeps both legs of a planned pair together.
      next = min(next + 8, jobs.length);
      final batch = jobs.sublist(start, next);
      final computed = workers == 1
          ? _runBatch(batch, config)
          : await Isolate.run(() => _runBatch(batch, config));
      results.addAll(computed);
      onProgress?.call(results.length, jobs.length);
      // Yield for CLI progress callbacks even when no isolates are requested.
      await Future<void>.delayed(Duration.zero);
    }
  }

  await Future.wait([
    for (var i = 0; i < min(workers, max(1, jobs.length)); i++) worker(),
  ]);
  results.sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
  return results;
}
