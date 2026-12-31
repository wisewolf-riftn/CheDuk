import 'dart:convert';
import 'dart:math';

import 'package:cheduk/game/engine.dart';
import 'package:cheduk/game/hex.dart';
import 'package:cheduk/game/model.dart';
import 'package:cheduk/simulation/actions.dart';
import 'package:cheduk/simulation/agent.dart';
import 'package:cheduk/simulation/analysis.dart';
import 'package:cheduk/simulation/experiment.dart';
import 'package:cheduk/simulation/profiles.dart';
import 'package:cheduk/simulation/report.dart';
import 'package:cheduk/simulation/runner.dart';
import 'package:flutter_test/flutter_test.dart';

GameState fixture({List<Piece> extras = const [], Map<Team, int>? intel}) =>
    GameState(
      phase: GamePhase.playing,
      turn: Team.red,
      pieces: [
        Piece(
          id: 'redChief',
          team: Team.red,
          type: PieceType.chief,
          position: Hex.at(0, 8),
        ),
        Piece(
          id: 'blueChief',
          team: Team.blue,
          type: PieceType.chief,
          position: Hex.at(7, 0),
        ),
        ...extras,
      ],
      embassies: {
        Team.red: Embassy(Hex.at(3, 5)),
        Team.blue: Embassy(Hex.at(5, 4)),
      },
      intel: intel ?? {Team.red: 0, Team.blue: 0},
    );

void main() {
  test(
    'search fork retains repetition counts and cannot mutate live state',
    () {
      final game = CheDukGame.fromState(fixture());
      void cycle(CheDukGame target) {
        target.move('redChief', Hex.at(0, 7));
        target.move('blueChief', Hex.at(7, 1));
        target.move('redChief', Hex.at(0, 8));
        target.move('blueChief', Hex.at(7, 0));
      }

      cycle(game);
      final before = game.state;
      final history = game.history.length;
      final branch = game.fork();
      expect(branch.currentRepetitionCount, 2);
      cycle(branch);
      expect(branch.state.result!.reason, EndReason.repetition);
      expect(identical(game.state, before), true);
      expect(game.currentRepetitionCount, 2);
      expect(game.history.length, history);
      expect(branch.history, isEmpty);
    },
  );

  test('action enumeration covers captures and only one interchangeable captured spy', () {
    final game = CheDukGame.fromState(
      fixture(
        extras: [
          const Piece(
            id: 'spy1',
            team: Team.red,
            type: PieceType.spy,
            status: PieceStatus.captured,
          ),
          const Piece(
            id: 'spy2',
            team: Team.red,
            type: PieceType.spy,
            status: PieceStatus.captured,
          ),
          const Piece(
            id: 'amb',
            team: Team.red,
            type: PieceType.ambassador,
            status: PieceStatus.captured,
          ),
        ],
      ),
    );
    final actions = legalActions(game);
    expect(
      actions.where((action) => action.kind == ActionKind.repatriate).length,
      1,
    );
    expect(
      actions.any((action) => action.kind == ActionKind.reviveAmbassador),
      true,
    );
    for (final action in actions) {
      final branch = game.fork();
      action.apply(branch);
    }
  });

  test('all heuristic personalities take an immediate information win', () {
    for (final profile in BotProfile.builtIns.where(
      (profile) => !profile.randomPlay,
    )) {
      final game = CheDukGame.fromState(
        fixture(
          intel: {Team.red: 4, Team.blue: 0},
          extras: [
            Piece(
              id: 'spy',
              team: Team.red,
              type: PieceType.spy,
              position: Hex.at(6, 3),
            ),
          ],
        ),
      );
      final agent = BotAgent(
        PlayerSpec(profile),
        Random(3),
        const SearchSettings(),
      );
      final action = agent.chooseAction(game, EvaluationContext(game.state));
      action.apply(game);
      expect(game.state.result!.winner, Team.red, reason: profile.name);
      expect(game.state.result!.reason, EndReason.intel);
    }
  });

  test(
    'heuristic bot takes the chief capture regardless of material weights',
    () {
      final game = CheDukGame.fromState(
        fixture(
          extras: [
            Piece(
              id: 'attacker',
              team: Team.red,
              type: PieceType.diplomat,
              position: Hex.at(7, 3),
            ),
          ],
        ),
      );
      final profile = BotProfile.builtIns.firstWhere(
        (profile) => profile.name == 'defensive',
      );
      BotAgent(
        PlayerSpec(profile),
        Random(8),
        const SearchSettings(),
      ).chooseAction(game, EvaluationContext(game.state)).apply(game);
      expect(game.state.result!.reason, EndReason.chiefCaptured);
    },
  );

  test('every heuristic bot answers a chief threat it can only block', () {
    for (final profile in BotProfile.builtIns.where(
      (profile) => !profile.randomPlay,
    )) {
      for (final depth in [1, 2]) {
        final game = CheDukGame(random: Random(1));
        game.chooseEmbassy(parseCell('E3'));
        game.chooseEmbassy(parseCell('D6'));
        game.chooseOrder(playFirst: true);
        for (final cell in ['C6', 'F3', 'C7', 'E2', 'D7', 'D1']) {
          game.placeSpy(parseCell(cell));
        }
        // The envoy threatens the chief over the guard. Neither the chief nor a
        // capture can answer: the bot must block the row or move the guard.
        game.move('red_envoy_1', parseCell('G8'));
        final chief = game.state.piece('blue_chief_1').position!;
        expect(game.legalMoves('red_envoy_1'), contains(chief));
        expect(game.legalMoves('blue_chief_1'), isEmpty);
        BotAgent(
          PlayerSpec(profile),
          Random(5),
          SearchSettings(depth: depth),
        ).chooseAction(game, EvaluationContext(game.state)).apply(game);
        expect(
          PositionFeatures(game).attacks[Team.red],
          isNot(contains(game.state.piece('blue_chief_1').position)),
          reason: '${profile.name}, depth $depth',
        );
      }
    }
  });

  test(
    'suite schedules 529 ambassador combinations and color-swapped legs',
    () {
      const config = ExperimentConfig(mode: ExperimentMode.suite, repeats: 1);
      final jobs = planExperiment(config);
      expect(jobs.length, 1120);
      expect(jobs.where((job) => job.experiment == 'embassy').length, 1058);
      expect(jobs.where((job) => job.experiment == 'spies').length, 20);
      for (var i = 0; i < jobs.length; i += 2) {
        expect(jobs[i].seed, jobs[i + 1].seed);
        expect(jobs[i].pairId, jobs[i + 1].pairId);
        expect(jobs[i].swapped, false);
        expect(jobs[i + 1].swapped, true);
      }
    },
  );

  test(
    'same seed reproduces records and mirror preserves logical outcomes',
    () {
      const config = ExperimentConfig(
        mode: ExperimentMode.duel,
        repeats: 1,
        profiles: [BotProfile('balanced', '균형형')],
        maxTurns: 30,
        search: SearchSettings(beam: 4),
        traceGames: 0,
      );
      final jobs = planExperiment(config);
      final a = runGame(jobs[0], config, trace: true);
      expect(jsonEncode(runGame(jobs[0], config, trace: true)), jsonEncode(a));
      final b = runGame(jobs[1], config);
      expect(a['endReason'], b['endReason']);
      expect(a['turns'], b['turns']);
      expect(a['redIntel'], b['blueIntel']);
      expect(a['blueIntel'], b['redIntel']);
      expect(
        a['redOpening']['canonicalEmbassy'],
        b['blueOpening']['canonicalEmbassy'],
      );
      if (a['winner'] != null) {
        expect(b['winner'], a['winner'] == 'red' ? 'blue' : 'red');
      }
      expect(a['trace'], isNotEmpty);
      expect(a['initialBoard'].length, greaterThanOrEqualTo(14));
    },
  );

  test('derived swapped legs equal games that are actually played', () async {
    for (final config in [
      // Random play and coin tosses across every personality; odd trace count
      // leaves a traced first leg whose partner is derived.
      const ExperimentConfig(
        repeats: 2,
        maxTurns: 40,
        search: SearchSettings(beam: 3),
        tieOrder: TieOrder.random,
        traceGames: 3,
      ),
      // Different fixed openings and spy counts for the two players.
      ExperimentConfig(
        mode: ExperimentMode.duel,
        repeats: 2,
        profiles: const [
          BotProfile('balanced', '균형형'),
          BotProfile('hunter', '압박형', pressure: 12),
        ],
        maxTurns: 40,
        search: const SearchSettings(depth: 2, beam: 3, replyBeam: 2),
        fixedRedEmbassy: parseCell('F4'),
        fixedBlueEmbassy: parseCell('D6'),
        fixedRedSpies: ['G4', 'F3', 'D1', 'E2'].map(parseCell).toList(),
        traceGames: 0,
      ),
    ]) {
      final jobs = planExperiment(config);
      final played = [
        for (final job in jobs)
          runGame(job, config, trace: job.id < config.traceGames),
      ];
      expect(jsonEncode(await runExperiment(jobs, config)), jsonEncode(played));
    }
  });

  test('worker count does not change results', () async {
    const config = ExperimentConfig(
      mode: ExperimentMode.duel,
      repeats: 2,
      profiles: [BotProfile('balanced', '균형형')],
      maxTurns: 8,
      search: SearchSettings(beam: 3),
      traceGames: 0,
    );
    final jobs = planExperiment(config);
    final sequential = await runExperiment(jobs, config);
    final parallel = await runExperiment(jobs, config, workers: 2);
    expect(jsonEncode(parallel), jsonEncode(sequential));
  });

  test('turn cap censors games without declaring a draw', () {
    const config = ExperimentConfig(
      mode: ExperimentMode.duel,
      repeats: 1,
      profiles: [BotProfile('balanced', '균형형')],
      maxTurns: 1,
      search: SearchSettings(beam: 2),
    );
    final records = [
      for (final job in planExperiment(config)) runGame(job, config),
    ];
    expect(
      records.every(
        (game) =>
            game['status'] == 'censored' && game['endReason'] == 'turnLimit',
      ),
      true,
    );
    final stats = summarizeObservations(playerObservations(records));
    expect(stats['draws'], 0);
    expect(stats['score'], isNull);
    expect(stats['allGameScoreLow'], 0);
    expect(stats['allGameScoreHigh'], 1);
  });

  test('controlled exact spy layouts rotate with their logical players', () {
    final config = ExperimentConfig(
      mode: ExperimentMode.duel,
      repeats: 1,
      profiles: const [BotProfile('balanced', '균형형')],
      maxTurns: 1,
      fixedRedEmbassy: parseCell('F4'),
      fixedBlueEmbassy: parseCell('D5'),
      fixedRedSpies: ['G4', 'F3', 'D1', 'E2'].map(parseCell).toList(),
      fixedBlueSpies: ['C5', 'D6', 'E8', 'E7'].map(parseCell).toList(),
    );
    final jobs = planExperiment(config);
    final a = runGame(jobs[0], config), b = runGame(jobs[1], config);
    expect(a['redOpening']['spies'], ['G4', 'F3', 'D1', 'E2']);
    expect(
      a['redOpening']['canonicalSpies'],
      b['blueOpening']['canonicalSpies'],
    );
    expect(
      a['blueOpening']['canonicalSpies'],
      b['redOpening']['canonicalSpies'],
    );
  });

  test(
    'profile schema rejects typos, negative weights and invalid exploration',
    () {
      expect(
        () => BotProfile.fromJson({'name': 'custom', 'saftey': 2}),
        throwsFormatException,
      );
      expect(
        () => BotProfile.fromJson({'name': 'custom', 'material': -1}),
        throwsFormatException,
      );
      expect(
        () => BotProfile.fromJson({'name': 'custom', 'exploration': 2}),
        throwsFormatException,
      );
      final profile = BotProfile.fromJson({'name': 'custom', 'intel': 25.0});
      expect(profile.intel, 25);
      expect(BotProfile.fromJson(profile.toJson()).toJson(), profile.toJson());
    },
  );

  test('config round trip preserves exact openings and seeds', () {
    final config = ExperimentConfig(
      mode: ExperimentMode.duel,
      profiles: const [BotProfile('balanced', '균형型')],
      fixedRedEmbassy: parseCell('F4'),
      fixedBlueEmbassy: parseCell('D5'),
    );
    final restored = ExperimentConfig.fromJson(
      jsonDecode(jsonEncode(config.toJson())) as Map<String, dynamic>,
    );
    expect(restored.toJson(), config.toJson());
    expect(
      planExperiment(restored).map((job) => job.toJson()).toList(),
      planExperiment(config).map((job) => job.toJson()).toList(),
    );
  });

  test('CSV quotes JSON, commas, quotes and real newlines', () {
    final data = csv([
      {
        'name': 'a,"b"\nc',
        'cells': ['A1', 'B2'],
      },
    ]);
    expect(data, contains('"a,""b""\nc"'));
    expect(data, contains('[""A1"",""B2""]'));
  });
}
