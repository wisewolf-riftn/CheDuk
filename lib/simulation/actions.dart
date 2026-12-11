import '../game/engine.dart';
import '../game/hex.dart';
import '../game/model.dart';

enum ActionKind { move, collectIntel, returnSpy, repatriate, reviveAmbassador }

Hex mirrored(Hex cell) => Hex.at(7 - cell.row, 8 - cell.column);
Hex canonical(Team team, Hex cell) => team == Team.red ? cell : mirrored(cell);

Hex parseCell(String value) {
  final match = RegExp(r'^([A-Ia-i])([1-8])$').firstMatch(value.trim());
  if (match == null) throw FormatException('Invalid cell "$value"; use A1–I8.');
  return Hex.at(
    int.parse(match[2]!) - 1,
    match[1]!.toUpperCase().codeUnitAt(0) - 65,
  );
}

class SimAction {
  const SimAction(this.kind, this.pieceId, [this.destination]);
  final ActionKind kind;
  final String pieceId;
  final Hex? destination;

  void apply(CheDukGame game) {
    switch (kind) {
      case ActionKind.move:
        game.move(pieceId, destination!);
      case ActionKind.collectIntel:
        game.collectIntel(pieceId);
      case ActionKind.returnSpy:
        game.returnSpy(pieceId, destination!);
      case ActionKind.repatriate:
        game.requestRepatriation(pieceId);
      case ActionKind.reviveAmbassador:
        game.reviveAmbassador(pieceId);
    }
  }

  String sortKey(GameState state) {
    final piece = state.piece(pieceId);
    final from = piece.position == null
        ? '-'
        : canonical(piece.team, piece.position!).label;
    final to = destination == null
        ? '-'
        : canonical(piece.team, destination!).label;
    return '${kind.index}:${piece.type.index}:$from:$to';
  }

  Map<String, dynamic> toJson(GameState before) => {
    'kind': kind.name,
    'pieceId': pieceId,
    'pieceType': before.piece(pieceId).type.name,
    'from': before.piece(pieceId).position?.label,
    'to': destination?.label,
  };
}

List<SimAction> legalActions(CheDukGame game) {
  if (game.state.phase != GamePhase.playing) return [];
  final actions = <SimAction>[];
  var capturedSpyAdded = false;
  for (final piece in game.state.pieces.where(
    (piece) => piece.team == game.state.turn,
  )) {
    for (final cell in game.legalMoves(piece.id)) {
      actions.add(SimAction(ActionKind.move, piece.id, cell));
    }
    if (game.canCollectIntel(piece.id)) {
      actions.add(SimAction(ActionKind.collectIntel, piece.id));
    }
    for (final cell in game.returnDestinations(piece.id)) {
      actions.add(SimAction(ActionKind.returnSpy, piece.id, cell));
    }
    // Captured spies are interchangeable. Do not give their count extra random weight.
    if (!capturedSpyAdded &&
        game.repatriationDestinations(piece.id).isNotEmpty) {
      actions.add(SimAction(ActionKind.repatriate, piece.id));
      capturedSpyAdded = true;
    }
    if (game.canReviveAmbassador(piece.id)) {
      actions.add(SimAction(ActionKind.reviveAmbassador, piece.id));
    }
  }
  actions.sort(
    (a, b) => a.sortKey(game.state).compareTo(b.sortKey(game.state)),
  );
  return actions;
}
