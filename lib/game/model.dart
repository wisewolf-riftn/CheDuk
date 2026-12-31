import 'hex.dart';

enum Team {
  red,
  blue;

  Team get opponent => this == red ? blue : red;
  String get label => this == red ? '레드' : '블루';
  String get assetDirectory => this == red ? 'Red' : 'Blue';
}

enum PieceType {
  chief('수반', 'Chief'),
  diplomat('외교관', 'Diplomat'),
  envoy('특사', 'Envoy'),
  ambassador('대사', 'Ambassador'),
  spy('첩자', 'Spy'),
  guard('경호원', 'Guard');

  const PieceType(this.label, this.assetName);
  final String label;
  final String assetName;

  String get description => switch (this) {
    chief => '자기 영역 안에서 인접한 6방향으로 1칸. 포획되면 패배합니다.',
    diplomat => '6방향 직선으로 이동합니다. 기물을 통과할 수 없습니다.',
    envoy => '특사가 아닌 기물 하나를 반드시 넘습니다. 특사를 잡을 수 없습니다.',
    ambassador => '1칸 이동 후 60° 꺾어 1칸 더 이동합니다. 중간 기물을 넘습니다.',
    spy => '진영별 4방향으로 1칸. 상대 영역에서 정보를 얻습니다.',
    guard => '직선 1~2칸. 인접한 상대 첩자의 일반 정보 취득을 막습니다.',
  };
}

enum PieceStatus { reserve, onBoard, captured, excluded }

enum GamePhase {
  choosingEmbassy,
  choosingOrder,
  placingSpies,
  playing,
  choosingRepatriation,
  finished,
}

enum EndReason { intel, chiefCaptured, repetition, agreement }

class Piece {
  const Piece({
    required this.id,
    required this.team,
    required this.type,
    this.position,
    this.status = PieceStatus.onBoard,
  }) : assert((status == PieceStatus.onBoard) == (position != null));

  final String id;
  final Team team;
  final PieceType type;
  final Hex? position;
  final PieceStatus status;

  String get asset => 'imgs/${team.assetDirectory}/${type.assetName}.png';
  Piece at(Hex cell) => Piece(id: id, team: team, type: type, position: cell);
  Piece offBoard(PieceStatus status) =>
      Piece(id: id, team: team, type: type, status: status);
}

class Embassy {
  const Embassy(
    this.position, {
    this.isOccupied = false,
    this.hasEverBeenOccupied = false,
  });

  final Hex position;
  final bool isOccupied;
  final bool hasEverBeenOccupied;

  Embassy occupied() =>
      Embassy(position, isOccupied: true, hasEverBeenOccupied: true);
  Embassy liberated() =>
      Embassy(position, hasEverBeenOccupied: hasEverBeenOccupied);
}

class GameResult {
  const GameResult(this.reason, [this.winner]);
  final EndReason reason;
  final Team? winner;

  String get title => winner == null ? '무승부' : '${winner!.label} 승리';
  String get description => switch (reason) {
    EndReason.intel => '정보 5회를 취득했습니다.',
    EndReason.chiefCaptured => '상대 수반을 포획했습니다.',
    EndReason.repetition => '동일한 게임 상황이 3회 반복되었습니다.',
    EndReason.agreement => '두 플레이어가 무승부에 합의했습니다.',
  };
}

/// Immutable snapshots keep rules separate from Flutter and prevent UI mutation.
class GameState {
  GameState({
    required this.phase,
    required this.turn,
    required List<Piece> pieces,
    Map<Team, Hex> embassyChoices = const {},
    Map<Team, Embassy> embassies = const {},
    Map<Team, int> intel = const {Team.red: 0, Team.blue: 0},
    Map<Team, String> returnRights = const {},
    Map<Team, int> spyQuotas = const {},
    this.firstPlayer,
    this.orderChooser,
    this.pendingSpyId,
    this.result,
    this.turnNumber = 1,
  }) : pieces = List.unmodifiable(pieces),
       embassyChoices = Map.unmodifiable(embassyChoices),
       embassies = Map.unmodifiable(embassies),
       intel = Map.unmodifiable(intel),
       returnRights = Map.unmodifiable(returnRights),
       spyQuotas = Map.unmodifiable(spyQuotas);

  final GamePhase phase;
  final Team turn;
  final List<Piece> pieces;
  final Map<Team, Hex> embassyChoices;
  final Map<Team, Embassy> embassies;
  final Map<Team, int> intel;
  // An entry survives the opponent's turn, and expires when its team acts.
  final Map<Team, String> returnRights;
  final Map<Team, int> spyQuotas;
  final Team? firstPlayer;

  /// Team with the closer embassy, or the drawn team when distances are equal.
  final Team? orderChooser;
  final String? pendingSpyId;
  final GameResult? result;
  final int turnNumber;

  Team get inputTeam =>
      phase == GamePhase.choosingRepatriation ? turn.opponent : turn;

  Piece piece(String id) => pieces.firstWhere((piece) => piece.id == id);

  Piece? pieceAt(Hex cell) {
    for (final piece in pieces) {
      if (piece.position == cell) return piece;
    }
    return null;
  }

  bool isInTerritory(Team team, Hex cell) {
    final embassy = embassies[team];
    return embassy != null && territoryContains(team, embassy.position, cell);
  }

  /// Territory geometry for any embassy cell, also before it is committed.
  static bool territoryContains(Team team, Hex embassy, Hex cell) =>
      cell.isOnBoard &&
      (team == Team.red
          ? cell.q >= embassy.q && cell.r <= embassy.r
          : cell.q <= embassy.q && cell.r >= embassy.r);

  Set<Hex> emptyTerritory(Team team) => {
    for (final cell in Hex.cells)
      if (isInTerritory(team, cell) && pieceAt(cell) == null) cell,
  };

  GameState copyWith({
    GamePhase? phase,
    Team? turn,
    List<Piece>? pieces,
    Map<Team, Hex>? embassyChoices,
    Map<Team, Embassy>? embassies,
    Map<Team, int>? intel,
    Map<Team, String>? returnRights,
    Map<Team, int>? spyQuotas,
    Team? firstPlayer,
    Team? orderChooser,
    String? pendingSpyId,
    bool clearPendingSpy = false,
    GameResult? result,
    int? turnNumber,
  }) => GameState(
    phase: phase ?? this.phase,
    turn: turn ?? this.turn,
    pieces: pieces ?? this.pieces,
    embassyChoices: embassyChoices ?? this.embassyChoices,
    embassies: embassies ?? this.embassies,
    intel: intel ?? this.intel,
    returnRights: returnRights ?? this.returnRights,
    spyQuotas: spyQuotas ?? this.spyQuotas,
    firstPlayer: firstPlayer ?? this.firstPlayer,
    orderChooser: orderChooser ?? this.orderChooser,
    pendingSpyId: clearPendingSpy ? null : pendingSpyId ?? this.pendingSpyId,
    result: result ?? this.result,
    turnNumber: turnNumber ?? this.turnNumber,
  );
}

class GameEvent {
  const GameEvent(this.text, {this.team, this.turnNumber});
  final String text;
  final Team? team;
  final int? turnNumber;
}

class RuleViolation implements Exception {
  const RuleViolation(this.message);
  final String message;
  @override
  String toString() => message;
}
