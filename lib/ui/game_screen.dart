import 'package:flutter/material.dart';

import '../game/engine.dart';
import '../game/hex.dart';
import '../game/model.dart';
import 'hex_board.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  CheDukGame _game = CheDukGame();
  String? _selectedId;
  Hex? _embassyDraft;
  bool _returnMode = false;
  bool _showTerritories = true;
  bool _showCoordinates = false;
  Team? _handoffTeam;

  GameState get _state => _game.state;
  Piece? get _selected =>
      _selectedId == null ? null : _state.piece(_selectedId!);

  Set<Hex> get _targets => switch (_state.phase) {
    GamePhase.choosingEmbassy => CheDukGame.embassyCandidates(_state.turn),
    GamePhase.placingSpies => _state.emptyTerritory(_state.turn),
    GamePhase.choosingRepatriation => _game.repatriationDestinations(
      _state.pendingSpyId!,
    ),
    GamePhase.playing =>
      _selectedId == null
          ? <Hex>{}
          : _returnMode
          ? _game.returnDestinations(_selectedId!)
          : _game.legalMoves(_selectedId!),
    _ => <Hex>{},
  };

  void _act(VoidCallback action) {
    try {
      setState(() {
        action();
        _selectedId = null;
        _embassyDraft = null;
        _returnMode = false;
      });
    } on RuleViolation catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  void _tapCell(Hex cell) {
    if (_handoffTeam != null) return;
    switch (_state.phase) {
      case GamePhase.choosingEmbassy:
        if (_targets.contains(cell)) setState(() => _embassyDraft = cell);
      case GamePhase.placingSpies:
        if (_targets.contains(cell)) _act(() => _game.placeSpy(cell));
      case GamePhase.choosingRepatriation:
        if (_targets.contains(cell)) {
          _act(() => _game.chooseRepatriationDestination(cell));
        }
      case GamePhase.playing:
        if (_selectedId != null && _targets.contains(cell)) {
          final id = _selectedId!;
          _act(
            () =>
                _returnMode ? _game.returnSpy(id, cell) : _game.move(id, cell),
          );
          return;
        }
        final piece = _state.pieceAt(cell);
        setState(() {
          _selectedId = piece?.team == _state.turn ? piece!.id : null;
          _returnMode = false;
        });
      case GamePhase.choosingOrder:
      case GamePhase.finished:
        break;
    }
  }

  void _confirmEmbassy() {
    final cell = _embassyDraft;
    if (cell == null) return;
    _act(() => _game.chooseEmbassy(cell));
    if (_state.phase == GamePhase.choosingEmbassy) {
      setState(() => _handoffTeam = _state.turn);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(child: _playerCard(Team.blue)),
                      const SizedBox(width: 12),
                      Expanded(child: _playerCard(Team.red)),
                    ],
                  ),
                  const SizedBox(height: 20),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final board = _boardPanel();
                      final controls = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _actionPanel(),
                          const SizedBox(height: 14),
                          _capturedPanel(),
                          const SizedBox(height: 14),
                          _historyPanel(),
                        ],
                      );
                      if (constraints.maxWidth >= 920) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: board),
                            const SizedBox(width: 20),
                            SizedBox(width: 300, child: controls),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [board, const SizedBox(height: 16), controls],
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    '로컬 2인 플레이  ·  정보 5회 또는 상대 수반 포획 시 승리',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0xFF64746E)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _header() => Row(
    children: [
      Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: accentColor,
          borderRadius: BorderRadius.circular(15),
        ),
        child: const Icon(
          Icons.hexagon_outlined,
          color: Colors.white,
          size: 31,
        ),
      ),
      const SizedBox(width: 12),
      const Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'CheDuk',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                color: inkColor,
                height: 1.2,
              ),
            ),
            Text(
              '체둑 · 육각 전략 보드게임',
              style: TextStyle(fontSize: 12, color: Color(0xFF64746E)),
            ),
          ],
        ),
      ),
      IconButton(
        tooltip: '게임 방법',
        onPressed: _showHelp,
        icon: const Icon(Icons.help_outline),
      ),
      IconButton(
        key: const ValueKey('new-game'),
        tooltip: '새 게임',
        onPressed: _confirmRestart,
        icon: const Icon(Icons.refresh),
      ),
    ],
  );

  Widget _playerCard(Team team) {
    final embassy = _state.embassies[team];
    final active =
        _state.phase != GamePhase.finished && _state.inputTeam == team;
    final count = _state.intel[team]!;
    final embassyLabel = embassy == null
        ? (_state.embassyChoices.containsKey(team) ? '비공개 선택 완료' : '대사관 선택 전')
        : '${embassy.position.label} · ${embassy.isOccupied ? '점령당함' : '비점령'}';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: active ? teamColor(team) : const Color(0xFFDDE3D7),
          width: active ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                team.label,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: teamColor(team),
                  fontSize: 17,
                ),
              ),
              if (active) _badge('차례', teamColor(team)),
              Text(
                '정보 $count / 5',
                key: ValueKey('${team.name}-intel'),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 125),
            child: Row(
              children: [
                for (var i = 0; i < 5; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: Container(
                        height: 5,
                        decoration: BoxDecoration(
                          color: i < count
                              ? teamColor(team)
                              : const Color(0xFFE8ECE3),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(embassyLabel, style: const TextStyle(fontSize: 12)),
          if (_state.returnRights.containsKey(team))
            Text(
              '첩자 ${_state.piece(_state.returnRights[team]!).position!.label} 귀환 권한',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: teamColor(team),
              ),
            ),
        ],
      ),
    );
  }

  Widget _boardPanel() => _panel(
    child: Column(
      children: [
        Row(
          children: [
            const Icon(Icons.grid_view_rounded, size: 18, color: accentColor),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '게임 판',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            FilterChip(
              label: const Text('영역', style: TextStyle(fontSize: 12)),
              selected: _showTerritories,
              onSelected: (value) => setState(() => _showTerritories = value),
            ),
            const SizedBox(width: 5),
            FilterChip(
              label: const Text('좌표', style: TextStyle(fontSize: 12)),
              selected: _showCoordinates,
              onSelected: (value) => setState(() => _showCoordinates = value),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Stack(
          children: [
            HexBoard(
              state: _state,
              targets: _targets,
              onCellTap: _tapCell,
              selectedCell: _embassyDraft ?? _selected?.position,
              showTerritories: _showTerritories,
              showCoordinates: _showCoordinates,
            ),
            if (_handoffTeam != null) Positioned.fill(child: _handoffOverlay()),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 18,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            _legend(const Color(0xFFDCE7F8), '블루 영역'),
            _legend(const Color(0xFFF8E0DC), '레드 영역'),
            _legend(accentColor, '선택 가능'),
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.outlined_flag, size: 15, color: Color(0xFFBA8C32)),
                SizedBox(width: 5),
                Text('대사관', style: TextStyle(fontSize: 11)),
              ],
            ),
          ],
        ),
      ],
    ),
  );

  Widget _handoffOverlay() => Container(
    decoration: BoxDecoration(
      color: const Color(0xFF263B38),
      borderRadius: BorderRadius.circular(16),
    ),
    padding: const EdgeInsets.all(20),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 260;
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact)
                const Icon(
                  Icons.visibility_off_outlined,
                  color: Colors.white70,
                  size: 34,
                ),
              if (!compact) const SizedBox(height: 14),
              Text(
                '${_handoffTeam!.label}에게 화면을 전달하세요',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: compact ? 14 : 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (!compact) const SizedBox(height: 8),
              if (!compact)
                const Text(
                  '대사관 선택은 두 진영이 확정할 때까지 비공개입니다.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              SizedBox(height: compact ? 12 : 20),
              FilledButton(
                key: const ValueKey('handoff-ready'),
                onPressed: () => setState(() => _handoffTeam = null),
                child: Text('${_handoffTeam!.label} 준비 완료'),
              ),
            ],
          ),
        );
      },
    ),
  );

  Widget _actionPanel() {
    final state = _state;
    final title = switch (state.phase) {
      GamePhase.choosingEmbassy => '${state.turn.label} 대사관 선택',
      GamePhase.choosingOrder => '${state.turn.label} 선후공 선택',
      GamePhase.placingSpies => '${state.turn.label} 첩자 배치',
      GamePhase.playing => '${state.turn.label}의 차례',
      GamePhase.choosingRepatriation => '${state.inputTeam.label}가 송환 위치 선택',
      GamePhase.finished => state.result!.title,
    };
    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _badge(
                state.phase == GamePhase.playing
                    ? '${state.turnNumber}번째 턴'
                    : _phaseLabel,
                state.phase == GamePhase.finished
                    ? accentColor
                    : teamColor(state.inputTeam),
              ),
              const Spacer(),
              if (state.phase == GamePhase.playing)
                Text(
                  '동형 ${_game.currentRepetitionCount}/3',
                  style: const TextStyle(fontSize: 11),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 20,
              color: inkColor,
            ),
          ),
          const SizedBox(height: 12),
          ...switch (state.phase) {
            GamePhase.choosingEmbassy => _embassyControls(),
            GamePhase.choosingOrder => _orderControls(),
            GamePhase.placingSpies => _spyPlacementControls(),
            GamePhase.playing => _playingControls(),
            GamePhase.choosingRepatriation => [
              Text(
                '${state.turn.label} 첩자를 송환합니다. ${state.inputTeam.label} 플레이어가 '
                '${state.turn.label} 영역의 표시된 빈 칸을 선택하세요.',
              ),
              const SizedBox(height: 12),
              const Text(
                '위치 선택은 상대 팀의 행동을 소모하지 않습니다.',
                style: TextStyle(fontSize: 12),
              ),
            ],
            GamePhase.finished => [
              Text(state.result!.description),
              const SizedBox(height: 16),
              FilledButton(onPressed: _restart, child: const Text('새 게임 시작')),
            ],
          },
        ],
      ),
    );
  }

  String get _phaseLabel => switch (_state.phase) {
    GamePhase.choosingEmbassy => '대사 배치',
    GamePhase.choosingOrder => _isDistanceTied ? '거리 동률' : '선후공 선택권',
    GamePhase.placingSpies => '첩자 배치',
    GamePhase.choosingRepatriation => '상대의 선택',
    GamePhase.finished => '게임 종료',
    GamePhase.playing => '본 게임',
  };

  List<Widget> _embassyControls() => [
    const Text(
      '자기 색 숫자가 표시된 칸을 선택하세요. 더 작은 숫자를 선택한 진영이 선후공을 고르며, 영역 크기에 따라 첩자 수가 달라집니다.',
    ),
    const SizedBox(height: 12),
    if (_embassyDraft != null) ...[
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFEEF4EC),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          '${_embassyDraft!.label} 선택 · 거리 ${CheDukGame.embassyDistance(_state.turn, _embassyDraft!)}'
          ' · 영역 ${CheDukGame.territorySize(_state.turn, _embassyDraft!)}칸'
          ' · 첩자 ${CheDukGame.spyAllowance(_state.turn, _embassyDraft!)}개',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      const SizedBox(height: 12),
    ],
    FilledButton(
      key: const ValueKey('confirm-embassy'),
      onPressed: _embassyDraft == null || _handoffTeam != null
          ? null
          : _confirmEmbassy,
      child: const Text('대사관 확정'),
    ),
    const SizedBox(height: 10),
    const Text(
      '선택 위치가 자기 영역을 결정합니다. 상대 선택은 확정 전까지 공개되지 않습니다.',
      style: TextStyle(fontSize: 12),
    ),
  ];

  bool get _isDistanceTied =>
      CheDukGame.embassyDistance(
        Team.red,
        _state.embassies[Team.red]!.position,
      ) ==
      CheDukGame.embassyDistance(
        Team.blue,
        _state.embassies[Team.blue]!.position,
      );

  List<Widget> _orderControls() => [
    Text(
      _isDistanceTied
          ? '대사관의 거리가 같습니다. 무작위로 선택권을 얻은 진영이 선후공을 결정합니다.'
          : '${_state.turn.label} 대사관이 기준점에 더 가까워 선후공을 결정합니다.',
    ),
    const SizedBox(height: 14),
    FilledButton(
      key: const ValueKey('choose-first'),
      onPressed: () => _act(() => _game.chooseOrder(playFirst: true)),
      child: const Text('본 게임 선공 · 첩자 나중 배치'),
    ),
    const SizedBox(height: 8),
    OutlinedButton(
      key: const ValueKey('choose-second'),
      onPressed: () => _act(() => _game.chooseOrder(playFirst: false)),
      child: const Text('본 게임 후공 · 첩자 먼저 배치'),
    ),
  ];

  List<Widget> _spyPlacementControls() => [
    const Text('표시된 자기 영역의 빈 칸에 첩자를 배치하세요. 후공부터 한 개씩 번갈아 배치합니다.'),
    const SizedBox(height: 12),
    for (final team in Team.values)
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          '${team.label} ${_game.spiesPlaced(team)} / ${_state.spyQuotas[team]}개 배치',
          style: TextStyle(fontWeight: FontWeight.w700, color: teamColor(team)),
        ),
      ),
  ];

  List<Widget> _playingControls() {
    final piece = _selected;
    return [
      if (piece == null)
        const Text('자기 기물을 선택한 뒤 표시된 목적지를 누르세요. 한 턴에 이동 또는 특수 행동 하나를 수행합니다.')
      else ...[
        Row(
          children: [
            Image.asset(piece.asset, width: 44, height: 44),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    piece.type.label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                  Text(
                    piece.position?.label ?? '포획된 기물',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '선택 취소',
              onPressed: () => setState(() {
                _selectedId = null;
                _returnMode = false;
              }),
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(piece.type.description, style: const TextStyle(fontSize: 13)),
        if (piece.type == PieceType.spy && piece.position != null) ...[
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('collect-intel'),
            onPressed: _game.canCollectIntel(piece.id)
                ? () => _act(() => _game.collectIntel(piece.id))
                : null,
            icon: const Icon(Icons.search, size: 18),
            label: const Text('정보 취득 · 1턴'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('return-spy'),
            onPressed: _game.returnDestinations(piece.id).isEmpty
                ? null
                : () => setState(() => _returnMode = !_returnMode),
            icon: Icon(
              _returnMode ? Icons.close : Icons.home_outlined,
              size: 18,
            ),
            label: Text(_returnMode ? '귀환 선택 취소' : '귀환 · 1턴'),
          ),
          const SizedBox(height: 8),
          Text(
            _returnMode
                ? '표시된 자기 영역의 빈 칸을 선택하세요.'
                : _game.isSpyBlocked(piece)
                ? '상대 경호원이 인접해 일반 정보 취득이 막혔습니다.'
                : _game.canCollectIntel(piece.id)
                ? '정보 취득 후 팀의 바로 다음 턴에 귀환할 수 있습니다.'
                : '일반 정보는 상대 영역에서 취득할 수 있습니다.',
            style: const TextStyle(fontSize: 12, color: accentColor),
          ),
        ],
        if (piece.status == PieceStatus.captured &&
            piece.type == PieceType.spy) ...[
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _game.repatriationDestinations(piece.id).isEmpty
                ? null
                : () => _act(() => _game.requestRepatriation(piece.id)),
            child: const Text('첩자 송환 요청 · 1턴'),
          ),
          const SizedBox(height: 8),
          const Text(
            '상대가 자기 영역 내 복귀 위치를 지정합니다.',
            style: TextStyle(fontSize: 12),
          ),
        ],
        if (piece.status == PieceStatus.captured &&
            piece.type == PieceType.ambassador) ...[
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _game.canReviveAmbassador(piece.id)
                ? () => _act(() => _game.reviveAmbassador(piece.id))
                : null,
            child: const Text('대사 부활 · 1턴'),
          ),
          const SizedBox(height: 8),
          const Text(
            '자기 대사관이 비점령 상태이고 비어 있어야 합니다.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ],
      const SizedBox(height: 14),
      const Divider(),
      TextButton.icon(
        onPressed: _confirmDraw,
        icon: const Icon(Icons.handshake_outlined, size: 17),
        label: const Text('무승부 제안'),
      ),
    ];
  }

  Widget _capturedPanel() => _panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('포획된 기물', style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        for (final team in Team.values) ...[
          Text(
            team.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: teamColor(team),
            ),
          ),
          const SizedBox(height: 4),
          if (!_state.pieces.any(
            (piece) =>
                piece.team == team && piece.status == PieceStatus.captured,
          ))
            const Text(
              '없음',
              style: TextStyle(fontSize: 12, color: Color(0xFF64746E)),
            )
          else
            Wrap(
              spacing: 5,
              runSpacing: 3,
              children: [
                for (final piece in _state.pieces.where(
                  (piece) =>
                      piece.team == team &&
                      piece.status == PieceStatus.captured,
                ))
                  ActionChip(
                    label: Text(
                      piece.type.label,
                      style: const TextStyle(fontSize: 12),
                    ),
                    avatar: Image.asset(piece.asset),
                    onPressed:
                        _state.phase == GamePhase.playing &&
                            team == _state.turn &&
                            (piece.type == PieceType.spy ||
                                piece.type == PieceType.ambassador)
                        ? () => setState(() {
                            _selectedId = piece.id;
                            _returnMode = false;
                          })
                        : null,
                  ),
              ],
            ),
          const SizedBox(height: 8),
        ],
        const Text(
          '포획된 자기 첩자·대사를 선택하면 복귀 행동을 확인할 수 있습니다.',
          style: TextStyle(fontSize: 11),
        ),
      ],
    ),
  );

  Widget _historyPanel() {
    final recent = _game.history.reversed.take(5).toList();
    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '최근 기록',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: '전체 기록',
                onPressed: _showHistory,
                icon: const Icon(Icons.history, size: 19),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          if (recent.isEmpty)
            const Text('대사관을 정하면 기록이 시작됩니다.', style: TextStyle(fontSize: 12)),
          for (final event in recent)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(
                '${event.turnNumber == null ? '' : '${event.turnNumber}. '}'
                '${event.team == null ? '' : '${event.team!.label} · '}${event.text}',
                style: TextStyle(
                  fontSize: 12,
                  color: event.team == null ? inkColor : teamColor(event.team!),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _panel({required Widget child}) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFDDE3D7)),
    ),
    child: child,
  );

  Widget _badge(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(7),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
    ),
  );

  Widget _legend(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(fontSize: 11)),
    ],
  );

  void _restart() => setState(() {
    _game = CheDukGame();
    _selectedId = null;
    _embassyDraft = null;
    _returnMode = false;
    _handoffTeam = null;
  });

  Future<void> _confirmRestart() async {
    final restart = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('새 게임을 시작할까요?'),
        content: const Text('두 플레이어가 합의했다면 현재 판을 종료하고 대사관 선택부터 다시 시작합니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('계속 플레이'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('새 게임'),
          ),
        ],
      ),
    );
    if (restart == true && mounted) _restart();
  }

  Future<void> _confirmDraw() async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${_state.turn.opponent.label} 플레이어에게 무승부 제안'),
        content: const Text('상대 플레이어가 동의하면 이 게임은 무승부로 종료됩니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('거절 · 계속 플레이'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('동의 · 무승부'),
          ),
        ],
      ),
    );
    if (agreed == true && mounted) _act(_game.agreeDraw);
  }

  void _showHistory() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('게임 기록'),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_game.history.isEmpty) const Text('아직 기록이 없습니다.'),
              for (final event in _game.history)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text(
                    '${event.turnNumber == null ? '' : '${event.turnNumber}. '}'
                    '${event.team == null ? '' : '${event.team!.label} · '}${event.text}',
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('닫기'),
        ),
      ],
    ),
  );

  void _showHelp() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .75,
      minChildSize: .3,
      maxChildSize: .95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        children: [
          const Text(
            'CheDuk 게임 방법',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          const Text('정보 5회를 취득하거나 상대 수반을 포획하면 즉시 승리합니다. 체크·체크메이트는 없습니다.'),
          const SizedBox(height: 16),
          const Text(
            '준비',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
          ),
          const Text(
            '대사관을 비공개로 고릅니다. 거리 숫자가 더 작은 진영이 선후공을 선택하며, 동률이면 무작위로 뽑힌 진영이 선택합니다. 첩자 수는 자기 영역이 10칸 이하면 2개, 11~19칸이면 3개, 20칸 이상이면 4개이고, 빈칸이 모자라면 빈칸 수만큼 줄어듭니다. 첩자는 후공부터 번갈아 자기 영역에 배치합니다.',
          ),
          const SizedBox(height: 16),
          for (final type in PieceType.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('${type.label} · ${type.description}'),
            ),
          const Text(
            '첩자 방향: 레드는 왼쪽 위·왼쪽·왼쪽 아래·오른쪽 아래, 블루는 오른쪽·오른쪽 위·왼쪽 위·오른쪽 아래입니다.',
          ),
          const SizedBox(height: 16),
          const Text(
            '특수 행동',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
          ),
          const Text(
            '정보 취득은 상대 영역에서 1턴을 소모하며 그 자리에 머무릅니다. 상대 경호원이 인접하면 불가능합니다. 정보를 얻은 첩자는 팀의 바로 다음 턴에 귀환할 수 있고, 다른 행동을 하면 기존 권한은 사라집니다.',
          ),
          const SizedBox(height: 10),
          const Text(
            '상대 대사관에 첩자로 들어가면 점령합니다. 최초 점령에만 정보 +1을 받으며 경호원 방해를 무시합니다. 점령 대사관의 첩자는 귀환할 수 있습니다. 첩자가 떠나도 점령은 유지되고, 주인의 기물이 들어오면 해제됩니다.',
          ),
          const SizedBox(height: 10),
          const Text(
            '포획 첩자는 1턴을 소모해 송환할 수 있으며 상대가 자기 영역의 빈 칸을 지정합니다. 대사는 자기 대사관이 비점령이고 비어 있으면 1턴을 소모해 부활합니다. 대사관과 영역은 게임 중 바뀌지 않습니다.',
          ),
          const SizedBox(height: 16),
          const Text(
            '무승부와 자동 패스',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
          ),
          const Text(
            '합법 행동이 하나도 없으면 자동 패스합니다. 같은 상황이 3회 반복되면 강제 무승부입니다. 귀환 권한도 비교하고, 같은 진영의 같은 종류 기물 개체는 구별하지 않습니다. 양측 합의로 무승부 또는 재시작할 수 있습니다.',
          ),
        ],
      ),
    ),
  );
}
