import 'dart:math';

import 'hex.dart';
import 'model.dart';

/// All game decisions live here. No dependency on Flutter or screen state.
class CheDukGame {
  CheDukGame({Random? random, this._recordHistory = true})
    : _random = random ?? Random(),
      _state = _initialState();

  /// Start from a position, useful for rule scenarios and future saved games.
  CheDukGame.fromState(
    GameState state, {
    Random? random,
    this._recordHistory = true,
  }) : _random = random ?? Random(),
       _state = state {
    if (state.phase == GamePhase.playing) _settleTurn();
  }

  final Random _random;
  final bool _recordHistory;
  GameState _state;
  final List<GameEvent> _history = [];
  final Map<String, int> _repetitions = {};

  GameState get state => _state;
  List<GameEvent> get history => List.unmodifiable(_history);
  int get currentRepetitionCount => _repetitions[repetitionKey()] ?? 0;

  CheDukGame._branch(CheDukGame original, bool recordHistory)
    : _random = Random(0),
      _recordHistory = recordHistory,
      _state = original._state {
    _repetitions.addAll(original._repetitions);
    if (recordHistory) _history.addAll(original._history);
  }

  /// Search branch: retain repetition counts without registering the current
  /// position a second time. Setup randomness is intentionally not branched.
  CheDukGame fork({bool recordHistory = false}) {
    if (_state.phase == GamePhase.choosingEmbassy) {
      throw StateError(
        'Search branches are available after embassy selection.',
      );
    }
    return CheDukGame._branch(this, recordHistory);
  }

  /// Spies prepared per team; the embassy decides how many enter the game.
  static const maxSpies = 4;

  /// Pieces with a fixed start, as red rows and columns; blue is a half turn.
  static const _fixedPieces = [
    (PieceType.chief, 0, 8),
    (PieceType.guard, 0, 7),
    (PieceType.guard, 1, 8),
    (PieceType.envoy, 2, 8),
    (PieceType.diplomat, 3, 8),
    (PieceType.diplomat, 2, 7),
  ];

  static Hex _fixedCell(Team team, int row, int column) =>
      team == Team.red ? Hex.at(row, column) : Hex.at(7 - row, 8 - column);

  static GameState _initialState() {
    final pieces = <Piece>[];
    for (final team in Team.values) {
      final counts = <PieceType, int>{};
      for (final (type, row, column) in _fixedPieces) {
        final number = (counts[type] ?? 0) + 1;
        counts[type] = number;
        pieces.add(
          Piece(
            id: '${team.name}_${type.name}_$number',
            team: team,
            type: type,
            position: _fixedCell(team, row, column),
          ),
        );
      }
      pieces.add(
        Piece(
          id: '${team.name}_ambassador_1',
          team: team,
          type: PieceType.ambassador,
          status: PieceStatus.reserve,
        ),
      );
      for (var number = 1; number <= maxSpies; number++) {
        pieces.add(
          Piece(
            id: '${team.name}_spy_$number',
            team: team,
            type: PieceType.spy,
            status: PieceStatus.reserve,
          ),
        );
      }
    }
    return GameState(
      phase: GamePhase.choosingEmbassy,
      turn: Team.red,
      pieces: pieces,
    );
  }

  static Set<Hex> embassyCandidates(Team team) {
    const red = <List<int>>[
      [3, 4, 5],
      [4, 5, 6],
      [4, 5, 6],
      [5, 6, 7],
      [5, 6, 7],
      [6, 7, 8],
      [6, 7, 8],
      [7, 8],
    ];
    const blue = <List<int>>[
      [0, 1],
      [0, 1, 2],
      [0, 1, 2],
      [1, 2, 3],
      [1, 2, 3],
      [2, 3, 4],
      [2, 3, 4],
      [3, 4, 5],
    ];
    final rows = team == Team.red ? red : blue;
    return {
      for (var row = 0; row < rows.length; row++)
        for (final column in rows[row]) Hex.at(row, column),
    };
  }

  static int embassyDistance(Team team, Hex cell) =>
      cell.distanceTo(team == Team.red ? Hex.at(3, 4) : Hex.at(4, 4));

  /// Number of cells, including the embassy, in the territory it would create.
  static int territorySize(Team team, Hex embassy) => Hex.cells
      .where((cell) => GameState.territoryContains(team, embassy, cell))
      .length;

  /// A small territory is easier to defend, so it receives fewer spies, and
  /// never more than fit beside the ambassador and the pieces already in place.
  static int spyAllowance(Team team, Hex embassy) {
    final size = territorySize(team, embassy);
    final fixedInside = _fixedPieces
        .where(
          (piece) => GameState.territoryContains(
            team,
            embassy,
            _fixedCell(team, piece.$2, piece.$3),
          ),
        )
        .length;
    final bySize = switch (size) {
      <= 10 => 2,
      <= 19 => 3,
      _ => maxSpies,
    };
    return min(bySize, size - fixedInside - 1);
  }

  void chooseEmbassy(Hex cell) {
    _require(_state.phase == GamePhase.choosingEmbassy, '지금은 대사 배치 단계가 아닙니다.');
    final team = _state.turn;
    _require(
      embassyCandidates(team).contains(cell),
      '숫자가 표시된 자기 진영의 칸을 선택하세요.',
    );
    final choices = {..._state.embassyChoices, team: cell};
    _state = _state.copyWith(embassyChoices: choices);
    if (choices.length < 2) {
      // Do not put the first ambassador on the board before both commit.
      _state = _state.copyWith(turn: team.opponent);
      return;
    }
    final embassies = {
      for (final team in Team.values) team: Embassy(choices[team]!),
    };
    _state = _state.copyWith(
      embassies: embassies,
      pieces: [
        for (final piece in _state.pieces)
          if (piece.type == PieceType.ambassador)
            piece.at(choices[piece.team]!)
          else
            piece,
      ],
    );
    for (final team in Team.values) {
      _log(
        '${team.label} 대사관 ${choices[team]!.label} · 거리 ${embassyDistance(team, choices[team]!)} · 첩자 ${spyAllowance(team, choices[team]!)}개',
        team: team,
      );
    }
    final redDistance = embassyDistance(Team.red, choices[Team.red]!);
    final blueDistance = embassyDistance(Team.blue, choices[Team.blue]!);
    final isTied = redDistance == blueDistance;
    // The closer embassy earns the choice of turn order, not the first move.
    final chooser = isTied
        ? Team.values[_random.nextInt(2)]
        : redDistance < blueDistance
        ? Team.red
        : Team.blue;
    _state = _state.copyWith(
      phase: GamePhase.choosingOrder,
      turn: chooser,
      orderChooser: chooser,
    );
    _log(
      isTied
          ? '거리 동률 · 무작위로 ${chooser.label}의 선택권이 정해졌습니다.'
          : '${chooser.label} 대사관이 더 가까움 · ${chooser.label}가 선후공을 고릅니다.',
    );
  }

  void chooseOrder({required bool playFirst}) {
    _require(_state.phase == GamePhase.choosingOrder, '선후공 선택 단계가 아닙니다.');
    final chooser = _state.orderChooser!;
    _beginSpyPlacement(playFirst ? chooser : chooser.opponent);
  }

  void _beginSpyPlacement(Team firstPlayer) {
    final quotas = {
      for (final team in Team.values)
        team: spyAllowance(team, _state.embassies[team]!.position),
    };
    final pieces = [..._state.pieces];
    for (final team in Team.values) {
      final reserves = pieces
          .where((piece) => piece.team == team && piece.type == PieceType.spy)
          .toList();
      for (final piece in reserves.skip(quotas[team]!)) {
        pieces[pieces.indexOf(piece)] = piece.offBoard(PieceStatus.excluded);
      }
    }
    _state = _state.copyWith(
      phase: GamePhase.placingSpies,
      turn: firstPlayer.opponent,
      firstPlayer: firstPlayer,
      spyQuotas: quotas,
      pieces: pieces,
    );
    _log(
      '${firstPlayer.label} 선공 · ${firstPlayer.opponent.label}부터 첩자를 배치합니다.',
    );
  }

  int spiesPlaced(Team team) => _state.pieces
      .where(
        (piece) =>
            piece.team == team &&
            piece.type == PieceType.spy &&
            piece.status == PieceStatus.onBoard,
      )
      .length;

  void placeSpy(Hex cell) {
    _require(_state.phase == GamePhase.placingSpies, '첩자 배치 단계가 아닙니다.');
    final team = _state.turn;
    _require(_state.emptyTerritory(team).contains(cell), '자기 영역의 빈 칸을 선택하세요.');
    final reserves = _state.pieces.where(
      (piece) =>
          piece.team == team &&
          piece.type == PieceType.spy &&
          piece.status == PieceStatus.reserve,
    );
    _require(reserves.isNotEmpty, '이 진영의 첩자 배치가 끝났습니다.');
    _replace(reserves.first.at(cell));
    _log(
      '첩자 배치 ${cell.label} (${spiesPlaced(team)}/${_state.spyQuotas[team]})',
      team: team,
    );
    final otherRemaining = _hasReserveSpy(team.opponent);
    if (otherRemaining || _hasReserveSpy(team)) {
      _state = _state.copyWith(turn: otherRemaining ? team.opponent : team);
      return;
    }
    _state = _state.copyWith(
      phase: GamePhase.playing,
      turn: _state.firstPlayer,
    );
    _log('게임 시작 · ${_state.turn.label}의 차례입니다.');
    _settleTurn();
  }

  bool _hasReserveSpy(Team team) => _state.pieces.any(
    (piece) =>
        piece.team == team &&
        piece.type == PieceType.spy &&
        piece.status == PieceStatus.reserve,
  );

  /// Geometry queries can inspect either team; action methods enforce the turn.
  Set<Hex> legalMoves(String pieceId) {
    final piece = _state.piece(pieceId);
    final origin = piece.position;
    if (origin == null) return {};
    final moves = <Hex>{};
    bool canLand(Hex cell) =>
        cell.isOnBoard && _state.pieceAt(cell)?.team != piece.team;

    switch (piece.type) {
      case PieceType.chief:
        for (final direction in Hex.directions) {
          final cell = origin + direction;
          if (canLand(cell) && _state.isInTerritory(piece.team, cell)) {
            moves.add(cell);
          }
        }
      case PieceType.spy:
        final directions = piece.team == Team.red ? [2, 3, 4, 5] : [0, 1, 2, 5];
        for (final index in directions) {
          final cell = origin + Hex.directions[index];
          if (canLand(cell)) moves.add(cell);
        }
      case PieceType.ambassador:
        for (var index = 0; index < 6; index++) {
          final intermediate = origin + Hex.directions[index];
          if (!intermediate.isOnBoard) continue;
          for (final bend in [-1, 1]) {
            final cell = intermediate + Hex.directions[(index + bend + 6) % 6];
            if (canLand(cell)) moves.add(cell);
          }
        }
      case PieceType.guard:
      case PieceType.diplomat:
        final limit = piece.type == PieceType.guard ? 2 : 9;
        for (final direction in Hex.directions) {
          var cell = origin;
          for (var distance = 1; distance <= limit; distance++) {
            cell = cell + direction;
            if (!cell.isOnBoard) break;
            if (canLand(cell)) moves.add(cell);
            if (_state.pieceAt(cell) != null) break;
          }
        }
      case PieceType.envoy:
        for (final direction in Hex.directions) {
          var cell = origin + direction;
          var crossedBridge = false;
          while (cell.isOnBoard) {
            final occupant = _state.pieceAt(cell);
            if (!crossedBridge) {
              if (occupant != null) {
                if (occupant.type == PieceType.envoy) break;
                crossedBridge = true;
              }
            } else if (occupant == null) {
              moves.add(cell);
            } else {
              if (occupant.team != piece.team &&
                  occupant.type != PieceType.envoy) {
                moves.add(cell);
              }
              break;
            }
            cell = cell + direction;
          }
        }
    }
    return moves;
  }

  bool isSpyBlocked(Piece piece) =>
      piece.position != null &&
      _state.pieces.any(
        (guard) =>
            guard.team != piece.team &&
            guard.type == PieceType.guard &&
            guard.position != null &&
            guard.position!.distanceTo(piece.position!) == 1,
      );

  bool canCollectIntel(String pieceId) {
    final piece = _state.piece(pieceId);
    return _canAct(piece) &&
        piece.type == PieceType.spy &&
        piece.position != null &&
        _state.isInTerritory(piece.team.opponent, piece.position!) &&
        !isSpyBlocked(piece);
  }

  Set<Hex> returnDestinations(String pieceId) {
    final piece = _state.piece(pieceId);
    if (!_canAct(piece) ||
        piece.type != PieceType.spy ||
        piece.position == null) {
      return {};
    }
    final enemyEmbassy = _state.embassies[piece.team.opponent];
    final atOccupiedEmbassy =
        enemyEmbassy != null &&
        enemyEmbassy.isOccupied &&
        enemyEmbassy.position == piece.position;
    if (_state.returnRights[piece.team] != pieceId && !atOccupiedEmbassy) {
      return {};
    }
    return _state.emptyTerritory(piece.team);
  }

  bool canReviveAmbassador(String pieceId) {
    final piece = _state.piece(pieceId);
    final embassy = _state.embassies[piece.team];
    return _canAct(piece) &&
        piece.type == PieceType.ambassador &&
        piece.status == PieceStatus.captured &&
        embassy != null &&
        !embassy.isOccupied &&
        _state.pieceAt(embassy.position) == null;
  }

  Set<Hex> repatriationDestinations(String pieceId) {
    final piece = _state.piece(pieceId);
    final allowedPhase =
        _state.phase == GamePhase.playing ||
        (_state.phase == GamePhase.choosingRepatriation &&
            _state.pendingSpyId == pieceId);
    if (!allowedPhase ||
        piece.team != _state.turn ||
        piece.type != PieceType.spy ||
        piece.status != PieceStatus.captured) {
      return {};
    }
    return _state.emptyTerritory(piece.team);
  }

  bool _canAct(Piece piece) =>
      _state.phase == GamePhase.playing && piece.team == _state.turn;

  bool hasLegalAction() {
    if (_state.phase != GamePhase.playing) return false;
    for (final piece in _state.pieces.where(
      (piece) => piece.team == _state.turn,
    )) {
      if (legalMoves(piece.id).isNotEmpty ||
          canCollectIntel(piece.id) ||
          returnDestinations(piece.id).isNotEmpty ||
          canReviveAmbassador(piece.id) ||
          repatriationDestinations(piece.id).isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  void move(String pieceId, Hex destination) {
    final piece = _actingPiece(pieceId);
    _require(legalMoves(pieceId).contains(destination), '이 기물이 이동할 수 없는 칸입니다.');
    final from = piece.position!;
    final captured = _state.pieceAt(destination);
    _land(piece, destination);
    final captureText = captured == null ? '' : ' · ${captured.type.label} 포획';
    _completeAction(
      '${piece.type.label} ${from.label} → ${destination.label}$captureText',
    );
  }

  void collectIntel(String pieceId) {
    final piece = _actingPiece(pieceId);
    _require(canCollectIntel(pieceId), '상대 영역에 있고 상대 경호원과 인접하지 않아야 합니다.');
    final intel = {..._state.intel};
    intel[piece.team] = intel[piece.team]! + 1;
    _state = _state.copyWith(intel: intel);
    _completeAction(
      '첩자 ${piece.position!.label} 정보 취득 (${intel[piece.team]}/5)',
      newReturnRight: pieceId,
    );
  }

  void returnSpy(String pieceId, Hex destination) {
    final piece = _actingPiece(pieceId);
    _require(
      returnDestinations(pieceId).contains(destination),
      '귀환 가능한 자기 영역의 빈 칸을 선택하세요.',
    );
    final from = piece.position!;
    _land(piece, destination);
    _completeAction('첩자 귀환 ${from.label} → ${destination.label}');
  }

  void requestRepatriation(String pieceId) {
    _actingPiece(pieceId);
    _require(
      repatriationDestinations(pieceId).isNotEmpty,
      '송환할 수 있는 포획 첩자와 빈 칸이 필요합니다.',
    );
    _state = _state.copyWith(
      phase: GamePhase.choosingRepatriation,
      pendingSpyId: pieceId,
    );
  }

  void chooseRepatriationDestination(Hex destination) {
    _require(
      _state.phase == GamePhase.choosingRepatriation,
      '송환 위치 선택 단계가 아닙니다.',
    );
    final pieceId = _state.pendingSpyId!;
    _require(
      repatriationDestinations(pieceId).contains(destination),
      '송환하는 진영의 영역 내 빈 칸을 선택하세요.',
    );
    final piece = _state.piece(pieceId);
    _land(piece, destination);
    _state = _state.copyWith(phase: GamePhase.playing, clearPendingSpy: true);
    _completeAction(
      '첩자 송환 → ${destination.label} (${piece.team.opponent.label}가 위치 지정)',
    );
  }

  void reviveAmbassador(String pieceId) {
    final piece = _actingPiece(pieceId);
    _require(canReviveAmbassador(pieceId), '대사관이 비점령 상태이고 비어 있어야 부활할 수 있습니다.');
    final destination = _state.embassies[piece.team]!.position;
    _land(piece, destination);
    _completeAction('대사 부활 → ${destination.label}');
  }

  void agreeDraw() {
    _require(_state.phase == GamePhase.playing, '본 게임 중에 무승부에 합의할 수 있습니다.');
    _finish(const GameResult(EndReason.agreement));
  }

  Piece _actingPiece(String id) {
    _require(_state.phase == GamePhase.playing, '지금은 기물 행동 단계가 아닙니다.');
    final matches = _state.pieces.where((piece) => piece.id == id);
    _require(matches.isNotEmpty, '존재하지 않는 기물입니다.');
    final piece = matches.first;
    _require(piece.team == _state.turn, '자신의 진영 기물을 선택하세요.');
    return piece;
  }

  void _replace(Piece piece) => _state = _state.copyWith(
    pieces: [
      for (final original in _state.pieces)
        if (original.id == piece.id) piece else original,
    ],
  );

  void _land(Piece piece, Hex destination) {
    final occupant = _state.pieceAt(destination);
    if (occupant != null) {
      _replace(occupant.offBoard(PieceStatus.captured));
      final rights = {..._state.returnRights}
        ..removeWhere((_, id) => id == occupant.id);
      _state = _state.copyWith(returnRights: rights);
      if (occupant.type == PieceType.chief) {
        _state = _state.copyWith(
          result: GameResult(EndReason.chiefCaptured, piece.team),
        );
      }
    }
    _replace(piece.at(destination));
    final embassies = {..._state.embassies};
    final own = embassies[piece.team];
    if (own != null && own.position == destination) {
      embassies[piece.team] = own.liberated();
    }
    final enemy = embassies[piece.team.opponent];
    if (piece.type == PieceType.spy &&
        enemy != null &&
        enemy.position == destination) {
      embassies[piece.team.opponent] = enemy.occupied();
      if (!enemy.hasEverBeenOccupied) {
        final intel = {..._state.intel};
        intel[piece.team] = intel[piece.team]! + 1;
        _state = _state.copyWith(intel: intel);
        _log(
          '상대 대사관 최초 점령 · 정보 +1 (${intel[piece.team]}/5)',
          team: piece.team,
          turnNumber: _state.turnNumber,
        );
      }
    }
    _state = _state.copyWith(embassies: embassies);
  }

  void _completeAction(String description, {String? newReturnRight}) {
    final actor = _state.turn;
    final rights = {..._state.returnRights}..remove(actor);
    if (newReturnRight != null) rights[actor] = newReturnRight;
    _state = _state.copyWith(returnRights: rights);
    _log(description, team: actor, turnNumber: _state.turnNumber);
    if (_state.result != null) {
      _finish(_state.result!);
    } else if (_state.intel[actor]! >= 5) {
      _finish(GameResult(EndReason.intel, actor));
    } else {
      _state = _state.copyWith(
        turn: actor.opponent,
        turnNumber: _state.turnNumber + 1,
      );
      _settleTurn();
    }
  }

  /// Count the initial playing state and each completed turn, including passes.
  void _settleTurn() {
    while (_state.phase == GamePhase.playing) {
      final key = repetitionKey();
      final count = (_repetitions[key] ?? 0) + 1;
      _repetitions[key] = count;
      if (count >= 3) {
        _finish(const GameResult(EndReason.repetition));
        return;
      }
      if (hasLegalAction()) return;
      final actor = _state.turn;
      _log('합법 행동 없음 · 자동 패스', team: actor, turnNumber: _state.turnNumber);
      final rights = {..._state.returnRights}..remove(actor);
      _state = _state.copyWith(
        turn: actor.opponent,
        turnNumber: _state.turnNumber + 1,
        returnRights: rights,
      );
    }
  }

  /// Canonical position: interchangeable pieces never contribute their IDs.
  String repetitionKey() {
    final board = <String>[];
    final offBoardCounts = <String, int>{};
    for (final piece in _state.pieces) {
      if (piece.position != null) {
        board.add('${piece.team.name}:${piece.type.name}:${piece.position}');
      } else {
        final group =
            '${piece.team.name}:${piece.type.name}:${piece.status.name}';
        offBoardCounts[group] = (offBoardCounts[group] ?? 0) + 1;
      }
    }
    board.sort();
    final offBoard =
        offBoardCounts.entries
            .map((entry) => '${entry.key}:${entry.value}')
            .toList()
          ..sort();
    final metadata = <String>[];
    for (final team in Team.values) {
      final embassy = _state.embassies[team];
      final eligibleId = _state.returnRights[team];
      final eligible = eligibleId == null ? null : _state.piece(eligibleId);
      metadata.add(
        '${team.name}:${_state.intel[team]}:'
        '${embassy?.position}:${embassy?.isOccupied}:${embassy?.hasEverBeenOccupied}:'
        '${eligible?.position}',
      );
    }
    return '${_state.turn.name}|${board.join(';')}|${offBoard.join(';')}|${metadata.join(';')}';
  }

  void _finish(GameResult result) {
    _state = _state.copyWith(phase: GamePhase.finished, result: result);
    _log('${result.title} · ${result.description}');
  }

  void _log(String text, {Team? team, int? turnNumber}) {
    if (_recordHistory) {
      _history.add(GameEvent(text, team: team, turnNumber: turnNumber));
    }
  }

  void _require(bool condition, String message) {
    if (!condition) throw RuleViolation(message);
  }
}
