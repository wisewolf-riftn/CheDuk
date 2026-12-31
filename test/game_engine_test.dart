import 'dart:math';

import 'package:cheduk/game/engine.dart';
import 'package:cheduk/game/hex.dart';
import 'package:cheduk/game/model.dart';
import 'package:flutter_test/flutter_test.dart';

Piece piece(String id, Team team, PieceType type, int row, int column) =>
    Piece(id: id, team: team, type: type, position: Hex.at(row, column));

Piece captured(String id, Team team, PieceType type) =>
    Piece(id: id, team: team, type: type, status: PieceStatus.captured);

GameState position({
  required List<Piece> pieces,
  Team turn = Team.red,
  Map<Team, int> intel = const {Team.red: 0, Team.blue: 0},
  Map<Team, String> rights = const {},
  Map<Team, Embassy>? embassies,
  bool includeChiefs = true,
}) => GameState(
  phase: GamePhase.playing,
  turn: turn,
  pieces: [
    if (includeChiefs) ...[
      piece('redChief', Team.red, PieceType.chief, 0, 8),
      piece('blueChief', Team.blue, PieceType.chief, 7, 0),
    ],
    ...pieces,
  ],
  embassies:
      embassies ??
      {Team.red: Embassy(Hex.at(3, 5)), Team.blue: Embassy(Hex.at(5, 4))},
  intel: intel,
  returnRights: rights,
);

void main() {
  group('Board and setup', () {
    test('72 cells, six neighbors, correct screen orientation', () {
      expect(Hex.cells.length, 72);
      expect(Hex.cells.toSet().length, 72);
      final origin = Hex.at(4, 4);
      expect(origin + Hex.directions[0], Hex.at(4, 5));
      expect(origin + Hex.directions[1], Hex.at(3, 5));
      expect(origin + Hex.directions[2], Hex.at(3, 4));
      for (final direction in Hex.directions) {
        expect(origin.distanceTo(origin + direction), 1);
      }
      expect(Hex.at(-1, 0).isOnBoard, false);
      expect(Hex.at(0, 9).isOnBoard, false);
    });

    test('all 529 embassy combinations yield legal, disjoint setup', () {
      expect(CheDukGame.embassyCandidates(Team.red).length, 23);
      expect(CheDukGame.embassyCandidates(Team.blue).length, 23);
      for (final red in CheDukGame.embassyCandidates(Team.red)) {
        for (final blue in CheDukGame.embassyCandidates(Team.blue)) {
          final game = CheDukGame(random: Random(7));
          game.chooseEmbassy(red);
          expect(game.state.embassies, isEmpty);
          expect(
            game.state.pieceAt(red),
            isNull,
            reason: 'first selection stays private',
          );
          game.chooseEmbassy(blue);
          expect(game.state.phase, GamePhase.choosingOrder);
          final chooser = game.state.orderChooser!;
          final redDistance = CheDukGame.embassyDistance(Team.red, red);
          final blueDistance = CheDukGame.embassyDistance(Team.blue, blue);
          if (redDistance != blueDistance) {
            expect(chooser, redDistance < blueDistance ? Team.red : Team.blue);
          }
          game.chooseOrder(playFirst: true);
          final first = game.state.firstPlayer!;
          expect(first, chooser);
          expect(game.state.turn, first.opponent);
          for (final cell in Hex.cells) {
            expect(
              game.state.isInTerritory(Team.red, cell) &&
                  game.state.isInTerritory(Team.blue, cell),
              false,
            );
          }
          while (game.state.phase == GamePhase.placingSpies) {
            game.placeSpy(game.state.emptyTerritory(game.state.turn).first);
          }
          expect(game.state.phase, GamePhase.playing);
          for (final team in Team.values) {
            expect(game.spiesPlaced(team), game.state.spyQuotas[team]);
          }
          expect(game.state.turn, first);
          expect(
            game.state.pieces
                .map((piece) => piece.position)
                .whereType<Hex>()
                .toSet()
                .length,
            game.state.pieces
                .where((piece) => piece.status == PieceStatus.onBoard)
                .length,
          );
          expect(game.currentRepetitionCount, 1);
        }
      }
    });

    test('small territory excludes unused spies instead of capturing them', () {
      final game = CheDukGame(random: Random(1));
      game.chooseEmbassy(Hex.at(1, 6));
      game.chooseEmbassy(Hex.at(5, 3));
      game.chooseOrder(playFirst: true);
      expect(game.state.spyQuotas, {Team.red: 2, Team.blue: 3});
      while (game.state.phase == GamePhase.placingSpies) {
        game.placeSpy(game.state.emptyTerritory(game.state.turn).first);
      }
      expect(
        game.state.pieces
            .where((piece) => piece.status == PieceStatus.excluded)
            .length,
        3,
      );
      expect(
        game.state.pieces.where(
          (piece) => piece.status == PieceStatus.captured,
        ),
        isEmpty,
      );
      final excluded = game.state.pieces.firstWhere(
        (piece) => piece.status == PieceStatus.excluded,
      );
      expect(game.repatriationDestinations(excluded.id), isEmpty);
    });

    test('spies shrink to the free cells of the smallest territories', () {
      final game = CheDukGame(random: Random(1));
      game.chooseEmbassy(Hex.at(0, 5));
      game.chooseEmbassy(Hex.at(7, 3));
      game.chooseOrder(playFirst: true);
      expect(game.state.spyQuotas, {Team.red: 1, Team.blue: 1});
      for (final team in Team.values) {
        expect(game.state.emptyTerritory(team).length, 1);
      }
      game.placeSpy(game.state.emptyTerritory(game.state.turn).single);
      game.placeSpy(game.state.emptyTerritory(game.state.turn).single);
      expect(game.state.phase, GamePhase.playing);
      expect(
        game.state.pieces
            .where((piece) => piece.status == PieceStatus.excluded)
            .length,
        6,
      );
    });

    test('territory size sets the spy allowance of every embassy', () {
      const allowances = {
        1: ['F1'],
        2: ['D1', 'E1', 'F2', 'G2', 'G3'],
        3: ['E2', 'E3', 'F3', 'G4', 'G5', 'H4', 'H5', 'I6', 'I7'],
        4: ['F4', 'F5', 'G6', 'G7', 'H6', 'H7', 'H8', 'I8'],
      };
      final red = CheDukGame.embassyCandidates(Team.red);
      expect(red.map((cell) => cell.label).toSet(), {
        for (final labels in allowances.values) ...labels,
      });
      final mirrored = {
        for (final cell in red) Hex.at(7 - cell.row, 8 - cell.column),
      };
      expect(CheDukGame.embassyCandidates(Team.blue), mirrored);
      for (final cell in red) {
        final expected = allowances.entries
            .firstWhere((entry) => entry.value.contains(cell.label))
            .key;
        expect(
          CheDukGame.spyAllowance(Team.red, cell),
          expected,
          reason: cell.label,
        );
        expect(
          CheDukGame.spyAllowance(
            Team.blue,
            Hex.at(7 - cell.row, 8 - cell.column),
          ),
          expected,
          reason: 'mirror of ${cell.label}',
        );
      }
      expect(CheDukGame.territorySize(Team.red, Hex.at(1, 6)), 7);
      expect(CheDukGame.territorySize(Team.red, Hex.at(3, 5)), 20);
    });

    test('tie winner can choose either order', () {
      for (final playFirst in [true, false]) {
        final game = CheDukGame(random: Random(4));
        game.chooseEmbassy(Hex.at(3, 5));
        game.chooseEmbassy(Hex.at(4, 3));
        expect(game.state.phase, GamePhase.choosingOrder);
        final chooser = game.state.orderChooser!;
        game.chooseOrder(playFirst: playFirst);
        expect(game.state.firstPlayer, playFirst ? chooser : chooser.opponent);
        expect(game.state.turn, game.state.firstPlayer!.opponent);
      }
    });

    test('closer embassy can choose either order', () {
      for (final (red, blue, closer) in [
        (Hex.at(2, 4), Hex.at(5, 3), Team.red),
        (Hex.at(1, 5), Hex.at(4, 3), Team.blue),
      ]) {
        for (final playFirst in [true, false]) {
          final game = CheDukGame(random: Random(4));
          game.chooseEmbassy(red);
          game.chooseEmbassy(blue);
          expect(game.state.phase, GamePhase.choosingOrder);
          expect(game.state.turn, closer);
          expect(game.state.orderChooser, closer);
          expect(game.state.firstPlayer, isNull);
          game.chooseOrder(playFirst: playFirst);
          final first = playFirst ? closer : closer.opponent;
          expect(game.state.firstPlayer, first);
          expect(game.state.turn, first.opponent);
          while (game.state.phase == GamePhase.placingSpies) {
            game.placeSpy(game.state.emptyTerritory(game.state.turn).first);
          }
          expect(game.state.turn, first);
        }
      }
    });

    test('territory includes embassy and ray boundaries', () {
      final state = position(pieces: []);
      expect(state.isInTerritory(Team.red, Hex.at(3, 5)), true);
      expect(state.isInTerritory(Team.red, Hex.at(3, 8)), true);
      expect(state.isInTerritory(Team.red, Hex.at(0, 3)), true);
      expect(state.isInTerritory(Team.blue, Hex.at(7, 5)), true);
      expect(state.isInTerritory(Team.red, Hex.at(4, 5)), false);
      expect(state.isInTerritory(Team.blue, Hex.at(4, 4)), false);
    });
  });

  group('Movement and capture', () {
    test('ambassador has six unique destinations and jumps over pieces', () {
      final ambassador = piece('amb', Team.red, PieceType.ambassador, 4, 4);
      final game = CheDukGame.fromState(
        position(
          pieces: [
            ambassador,
            for (var i = 0; i < 6; i++)
              Piece(
                id: 'block$i',
                team: Team.red,
                type: PieceType.guard,
                position: ambassador.position! + Hex.directions[i],
              ),
          ],
        ),
      );
      expect(game.legalMoves('amb'), {
        Hex.at(2, 4),
        Hex.at(3, 3),
        Hex.at(3, 6),
        Hex.at(5, 3),
        Hex.at(5, 6),
        Hex.at(6, 4),
      });
    });

    test('spy directions match each team', () {
      for (final team in Team.values) {
        final spy = piece('spy', team, PieceType.spy, 4, 4);
        final game = CheDukGame.fromState(position(pieces: [spy], turn: team));
        final indexes = team == Team.red ? [2, 3, 4, 5] : [0, 1, 2, 5];
        expect(game.legalMoves('spy'), {
          for (final i in indexes) spy.position! + Hex.directions[i],
        });
      }
    });

    test('guard cannot jump and diplomat stops at the first enemy', () {
      final game = CheDukGame.fromState(
        position(
          pieces: [
            piece('guard', Team.red, PieceType.guard, 4, 2),
            piece('ally', Team.red, PieceType.spy, 4, 3),
            piece('diplomat', Team.red, PieceType.diplomat, 3, 2),
            piece('enemy', Team.blue, PieceType.spy, 3, 4),
          ],
        ),
      );
      expect(game.legalMoves('guard'), isNot(contains(Hex.at(4, 4))));
      expect(game.legalMoves('guard'), contains(Hex.at(4, 0)));
      expect(
        game.legalMoves('diplomat'),
        containsAll([Hex.at(3, 3), Hex.at(3, 4)]),
      );
      expect(game.legalMoves('diplomat'), isNot(contains(Hex.at(3, 5))));
      game.move('diplomat', Hex.at(3, 4));
      expect(game.state.piece('enemy').status, PieceStatus.captured);
    });

    test('envoy needs exactly one bridge and stops after the first target', () {
      for (final bridgeTeam in Team.values) {
        final game = CheDukGame.fromState(
          position(
            pieces: [
              piece('envoy', Team.red, PieceType.envoy, 4, 1),
              piece('bridge', bridgeTeam, PieceType.spy, 4, 3),
              piece('enemy', Team.blue, PieceType.guard, 4, 6),
            ],
          ),
        );
        final moves = game.legalMoves('envoy');
        expect(moves, containsAll([Hex.at(4, 4), Hex.at(4, 5), Hex.at(4, 6)]));
        expect(moves, isNot(contains(Hex.at(4, 2))));
        expect(moves, isNot(contains(Hex.at(4, 3))));
        expect(moves, isNot(contains(Hex.at(4, 7))));
        game.move('envoy', Hex.at(4, 6));
        expect(game.state.piece('bridge').status, PieceStatus.onBoard);
        expect(game.state.piece('enemy').status, PieceStatus.captured);
      }
    });

    test('envoy cannot use or capture another envoy', () {
      for (final bridgeType in [PieceType.envoy, PieceType.guard]) {
        final game = CheDukGame.fromState(
          position(
            pieces: [
              piece('envoy', Team.red, PieceType.envoy, 4, 1),
              piece('bridge', Team.blue, bridgeType, 4, 3),
              piece('enemyEnvoy', Team.blue, PieceType.envoy, 4, 6),
            ],
          ),
        );
        expect(game.legalMoves('envoy'), isNot(contains(Hex.at(4, 6))));
        expect(game.legalMoves('envoy'), isNot(contains(Hex.at(4, 7))));
        expect(
          game.legalMoves('envoy').contains(Hex.at(4, 4)),
          bridgeType != PieceType.envoy,
        );
      }
    });

    test(
      'chief may enter an attacked square but never leave own territory',
      () {
        final game = CheDukGame.fromState(
          position(
            includeChiefs: false,
            pieces: [
              piece('chief', Team.red, PieceType.chief, 3, 5),
              piece('enemy', Team.blue, PieceType.diplomat, 0, 6),
            ],
          ),
        );
        expect(game.legalMoves('chief'), contains(Hex.at(3, 6)));
        expect(game.legalMoves('chief'), isNot(contains(Hex.at(4, 5))));
        game.move('chief', Hex.at(3, 6));
        expect(game.state.piece('chief').position, Hex.at(3, 6));
      },
    );

    test('capturing the chief ends the game immediately', () {
      final game = CheDukGame.fromState(
        position(
          pieces: [piece('attacker', Team.red, PieceType.diplomat, 7, 3)],
        ),
      );
      game.move('attacker', Hex.at(7, 0));
      expect(game.state.result!.reason, EndReason.chiefCaptured);
      expect(game.state.result!.winner, Team.red);
      expect(game.state.phase, GamePhase.finished);
      expect(
        () => game.move('redChief', Hex.at(0, 7)),
        throwsA(isA<RuleViolation>()),
      );
    });

    test('illegal moves preserve the position and turn', () {
      final game = CheDukGame.fromState(
        position(pieces: [piece('guard', Team.red, PieceType.guard, 4, 2)]),
      );
      final before = game.state;
      expect(
        () => game.move('guard', Hex.at(4, 5)),
        throwsA(isA<RuleViolation>()),
      );
      expect(
        () => game.move('blueChief', Hex.at(7, 1)),
        throwsA(isA<RuleViolation>()),
      );
      expect(identical(before, game.state), true);
    });
  });

  group('Intel and return rights', () {
    GameState intelPosition({Map<Team, int>? intel}) => position(
      pieces: [
        piece('spy', Team.red, PieceType.spy, 6, 3),
        piece('guard', Team.red, PieceType.guard, 2, 6),
      ],
      intel: intel ?? {Team.red: 0, Team.blue: 0},
    );

    test(
      'rights survive the enemy turn, then expire after any team action',
      () {
        final game = CheDukGame.fromState(intelPosition());
        game.collectIntel('spy');
        expect(game.state.piece('spy').position, Hex.at(6, 3));
        expect(game.state.intel[Team.red], 1);
        expect(game.state.returnRights[Team.red], 'spy');
        game.move('blueChief', Hex.at(7, 1));
        expect(game.returnDestinations('spy'), isNotEmpty);
        game.move('guard', Hex.at(2, 7));
        expect(game.state.returnRights.containsKey(Team.red), false);
        game.move('blueChief', Hex.at(7, 0));
        expect(game.returnDestinations('spy'), isEmpty);
      },
    );

    test('repeat collection renews the right and return uses another turn', () {
      final game = CheDukGame.fromState(intelPosition());
      game.collectIntel('spy');
      game.move('blueChief', Hex.at(7, 1));
      game.collectIntel('spy');
      game.move('blueChief', Hex.at(7, 0));
      expect(game.state.intel[Team.red], 2);
      final target = Hex.at(1, 6);
      expect(game.returnDestinations('spy'), contains(target));
      game.returnSpy('spy', target);
      expect(game.state.turn, Team.blue);
      expect(game.state.piece('spy').position, target);
      expect(game.state.returnRights, isEmpty);
    });

    test(
      'adjacent guard blocks collection but a guard two cells away does not',
      () {
        final blocked = CheDukGame.fromState(
          position(
            pieces: [
              piece('spy', Team.red, PieceType.spy, 6, 3),
              piece('guard', Team.blue, PieceType.guard, 6, 4),
            ],
          ),
        );
        expect(blocked.canCollectIntel('spy'), false);
        expect(
          () => blocked.collectIntel('spy'),
          throwsA(isA<RuleViolation>()),
        );
        final distant = CheDukGame.fromState(
          position(
            pieces: [
              piece('spy', Team.red, PieceType.spy, 6, 3),
              piece('guard', Team.blue, PieceType.guard, 6, 5),
            ],
          ),
        );
        expect(distant.canCollectIntel('spy'), true);
      },
    );

    test('fifth general collection ends the game without return', () {
      final game = CheDukGame.fromState(
        intelPosition(intel: {Team.red: 4, Team.blue: 0}),
      );
      game.collectIntel('spy');
      expect(game.state.result!.reason, EndReason.intel);
      expect(game.state.result!.winner, Team.red);
      expect(game.state.piece('spy').position, Hex.at(6, 3));
    });

    test('capturing the eligible spy clears its return right', () {
      final game = CheDukGame.fromState(
        position(
          turn: Team.blue,
          rights: {Team.red: 'spy'},
          pieces: [
            piece('spy', Team.red, PieceType.spy, 6, 3),
            piece('attacker', Team.blue, PieceType.diplomat, 6, 5),
          ],
        ),
      );
      game.move('attacker', Hex.at(6, 3));
      expect(game.state.returnRights, isEmpty);
      expect(game.state.piece('spy').status, PieceStatus.captured);
    });
  });

  group('Embassies and revival', () {
    test(
      'occupation bonus ignores guard, persists after return, never repeats',
      () {
        final game = CheDukGame.fromState(
          position(
            pieces: [
              piece('spy', Team.red, PieceType.spy, 4, 4),
              piece('guard', Team.blue, PieceType.guard, 5, 3),
            ],
          ),
        );
        game.move('spy', Hex.at(5, 4));
        expect(game.state.intel[Team.red], 1);
        expect(game.state.embassies[Team.blue]!.isOccupied, true);
        game.move('blueChief', Hex.at(7, 1));
        expect(game.canCollectIntel('spy'), false);
        expect(game.returnDestinations('spy'), isNotEmpty);
        game.returnSpy('spy', Hex.at(2, 4));
        expect(game.state.embassies[Team.blue]!.isOccupied, true);
        game.move('guard', Hex.at(5, 4));
        expect(game.state.embassies[Team.blue]!.isOccupied, false);
        expect(game.state.embassies[Team.blue]!.hasEverBeenOccupied, true);

        final replay = CheDukGame.fromState(
          position(
            embassies: game.state.embassies,
            intel: game.state.intel,
            pieces: [piece('spy2', Team.red, PieceType.spy, 4, 4)],
          ),
        );
        replay.move('spy2', Hex.at(5, 4));
        expect(replay.state.intel[Team.red], 1);
        expect(replay.state.embassies[Team.blue]!.isOccupied, true);
      },
    );

    test('fifth intel from occupation also wins immediately', () {
      final game = CheDukGame.fromState(
        position(
          intel: {Team.red: 4, Team.blue: 0},
          pieces: [piece('spy', Team.red, PieceType.spy, 4, 4)],
        ),
      );
      game.move('spy', Hex.at(5, 4));
      expect(game.state.result!.reason, EndReason.intel);
      expect(game.state.intel[Team.red], 5);
    });

    test('ambassador revival needs both an empty and unoccupied embassy', () {
      for (final occupied in [true, false]) {
        for (final hasPiece in [true, false]) {
          final game = CheDukGame.fromState(
            position(
              pieces: [
                captured('amb', Team.red, PieceType.ambassador),
                if (hasPiece) piece('ally', Team.red, PieceType.guard, 3, 5),
              ],
              embassies: {
                Team.red: Embassy(
                  Hex.at(3, 5),
                  isOccupied: occupied,
                  hasEverBeenOccupied: occupied,
                ),
                Team.blue: Embassy(Hex.at(5, 4)),
              },
            ),
          );
          expect(game.canReviveAmbassador('amb'), !occupied && !hasPiece);
          if (!occupied && !hasPiece) {
            game.reviveAmbassador('amb');
            expect(game.state.piece('amb').position, Hex.at(3, 5));
            expect(game.state.embassies[Team.red]!.position, Hex.at(3, 5));
            expect(game.state.turn, Team.blue);
          }
        }
      }
    });

    test(
      'spy repatriation delegates location without consuming enemy action',
      () {
        final game = CheDukGame.fromState(
          position(
            pieces: [
              captured('spy', Team.red, PieceType.spy),
              piece('blueSpy', Team.blue, PieceType.spy, 2, 5),
            ],
            rights: {Team.blue: 'blueSpy'},
            embassies: {
              Team.red: Embassy(
                Hex.at(3, 5),
                isOccupied: true,
                hasEverBeenOccupied: true,
              ),
              Team.blue: Embassy(Hex.at(5, 4)),
            },
          ),
        );
        game.requestRepatriation('spy');
        expect(game.state.phase, GamePhase.choosingRepatriation);
        expect(game.state.turn, Team.red);
        expect(game.state.inputTeam, Team.blue);
        expect(game.state.turnNumber, 1);
        expect(
          () => game.chooseRepatriationDestination(Hex.at(7, 4)),
          throwsA(isA<RuleViolation>()),
        );
        game.chooseRepatriationDestination(Hex.at(3, 5));
        expect(game.state.phase, GamePhase.playing);
        expect(game.state.turn, Team.blue);
        expect(game.state.turnNumber, 2);
        expect(game.state.returnRights[Team.blue], 'blueSpy');
        expect(game.state.embassies[Team.red]!.isOccupied, false);
        expect(game.state.piece('spy').status, PieceStatus.onBoard);
        expect(game.state.pendingSpyId, isNull);
      },
    );
  });

  group('Repetition and automatic passes', () {
    test('canonical key ignores IDs but includes eligible spy position', () {
      final pieces = [
        piece('spyA', Team.red, PieceType.spy, 6, 2),
        piece('spyB', Team.red, PieceType.spy, 6, 3),
        piece('diplomatA', Team.red, PieceType.diplomat, 2, 5),
        piece('diplomatB', Team.red, PieceType.diplomat, 2, 6),
      ];
      final a = CheDukGame.fromState(
        position(pieces: pieces, rights: {Team.red: 'spyA'}),
      );
      final swapped = [
        pieces[0].at(pieces[1].position!),
        pieces[1].at(pieces[0].position!),
        pieces[2].at(pieces[3].position!),
        pieces[3].at(pieces[2].position!),
      ];
      final b = CheDukGame.fromState(
        position(pieces: swapped, rights: {Team.red: 'spyB'}),
      );
      expect(a.repetitionKey(), b.repetitionKey());
      final noRight = CheDukGame.fromState(position(pieces: pieces));
      expect(a.repetitionKey(), isNot(noRight.repetitionKey()));
      final differentSpy = CheDukGame.fromState(
        position(pieces: pieces, rights: {Team.red: 'spyB'}),
      );
      expect(a.repetitionKey(), isNot(differentSpy.repetitionKey()));
    });

    test('third occurrence is a forced draw', () {
      final game = CheDukGame.fromState(position(pieces: []));
      for (var cycle = 0; cycle < 2; cycle++) {
        game.move('redChief', Hex.at(0, 7));
        game.move('blueChief', Hex.at(7, 1));
        game.move('redChief', Hex.at(0, 8));
        game.move('blueChief', Hex.at(7, 0));
      }
      expect(game.state.phase, GamePhase.finished);
      expect(game.state.result!.reason, EndReason.repetition);
      expect(game.state.result!.winner, isNull);
    });

    test('both sides with no action automatically pass until draw', () {
      final game = CheDukGame.fromState(
        position(pieces: [], includeChiefs: false),
      );
      expect(game.state.result!.reason, EndReason.repetition);
      expect(
        game.history.where((event) => event.text.contains('자동 패스')).length,
        4,
      );
    });

    test('revival is a legal action even without a movable piece', () {
      final game = CheDukGame.fromState(
        position(
          includeChiefs: false,
          pieces: [captured('amb', Team.red, PieceType.ambassador)],
        ),
      );
      expect(game.state.phase, GamePhase.playing);
      expect(game.state.turn, Team.red);
      expect(game.hasLegalAction(), true);
    });
  });
}
