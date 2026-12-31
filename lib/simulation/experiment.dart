import '../game/hex.dart';
import '../game/engine.dart';
import '../game/model.dart';
import 'actions.dart';
import 'profiles.dart';

enum ExperimentMode { matchup, embassy, spies, suite, duel }

/// What the team that may choose the turn order picks, tied or not.
enum TieOrder { first, second, random }

class ExperimentConfig {
  const ExperimentConfig({
    this.mode = ExperimentMode.matchup,
    this.repeats = 3,
    this.seed = 20261012,
    this.maxTurns = 180,
    this.profiles = BotProfile.builtIns,
    this.baseline = const BotProfile('balanced', '균형형'),
    this.embassy = EmbassyStrategy.random,
    this.spies = SpyStrategy.spread,
    this.search = const SearchSettings(),
    this.tieOrder = TieOrder.first,
    this.fixedRedEmbassy,
    this.fixedBlueEmbassy,
    this.fixedRedSpies,
    this.fixedBlueSpies,
    this.traceGames = 4,
  });
  final ExperimentMode mode;
  final int repeats, seed, maxTurns, traceGames;
  final List<BotProfile> profiles;
  final BotProfile baseline;
  final EmbassyStrategy embassy;
  final SpyStrategy spies;
  final SearchSettings search;
  final TieOrder tieOrder;
  final Hex? fixedRedEmbassy, fixedBlueEmbassy;
  final List<Hex>? fixedRedSpies, fixedBlueSpies;

  void validate() {
    if (repeats < 1 ||
        maxTurns < 1 ||
        traceGames < 0 ||
        profiles.isEmpty ||
        search.depth < 1 ||
        search.depth > 2 ||
        search.beam < 1 ||
        search.replyBeam < 1) {
      throw const FormatException(
        'Invalid experiment size or search settings.',
      );
    }
    if (mode == ExperimentMode.duel && profiles.length > 2) {
      throw const FormatException('duel accepts one or two profiles.');
    }
    if ((fixedRedSpies != null && fixedRedEmbassy == null) ||
        (fixedBlueSpies != null && fixedBlueEmbassy == null)) {
      throw const FormatException(
        'Exact spy cells require a fixed embassy for that player.',
      );
    }
    if ((mode == ExperimentMode.embassy || mode == ExperimentMode.suite) &&
        (fixedRedEmbassy != null ||
            fixedBlueEmbassy != null ||
            fixedRedSpies != null ||
            fixedBlueSpies != null)) {
      throw const FormatException(
        'Embassy sweep cannot be combined with fixed openings. Use duel or spies.',
      );
    }
    for (final cells in [fixedRedSpies, fixedBlueSpies]) {
      if (cells != null &&
          (cells.isEmpty ||
              cells.length > CheDukGame.maxSpies ||
              cells.toSet().length != cells.length)) {
        throw const FormatException(
          'Spy cells must be a list of one to four distinct cells.',
        );
      }
    }
  }

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'repeats': repeats,
    'seed': seed,
    'maxTurns': maxTurns,
    'profiles': profiles.map((profile) => profile.toJson()).toList(),
    'baseline': baseline.toJson(),
    'embassy': embassy.name,
    'spies': spies.name,
    'search': search.toJson(),
    'tieOrder': tieOrder.name,
    'fixedRedEmbassy': fixedRedEmbassy?.label,
    'fixedBlueEmbassy': fixedBlueEmbassy?.label,
    'fixedRedSpies': fixedRedSpies?.map((cell) => cell.label).toList(),
    'fixedBlueSpies': fixedBlueSpies?.map((cell) => cell.label).toList(),
    'traceGames': traceGames,
  };

  factory ExperimentConfig.fromJson(Map<String, dynamic> json) {
    final search = json['search'] as Map<String, dynamic>;
    List<Hex>? cells(String key) => (json[key] as List?)
        ?.map((value) => parseCell(value as String))
        .toList();
    return ExperimentConfig(
      mode: ExperimentMode.values.byName(json['mode'] as String),
      repeats: json['repeats'] as int,
      seed: json['seed'] as int,
      maxTurns: json['maxTurns'] as int,
      profiles: (json['profiles'] as List)
          .map(
            (value) =>
                BotProfile.fromJson(Map<String, dynamic>.from(value as Map)),
          )
          .toList(),
      baseline: BotProfile.fromJson(
        Map<String, dynamic>.from(json['baseline'] as Map),
      ),
      embassy: EmbassyStrategy.values.byName(json['embassy'] as String),
      spies: SpyStrategy.values.byName(json['spies'] as String),
      search: SearchSettings(
        depth: search['depth'] as int,
        beam: search['beam'] as int,
        replyBeam: search['replyBeam'] as int,
      ),
      tieOrder: TieOrder.values.byName(json['tieOrder'] as String),
      fixedRedEmbassy: json['fixedRedEmbassy'] == null
          ? null
          : parseCell(json['fixedRedEmbassy'] as String),
      fixedBlueEmbassy: json['fixedBlueEmbassy'] == null
          ? null
          : parseCell(json['fixedBlueEmbassy'] as String),
      fixedRedSpies: cells('fixedRedSpies'),
      fixedBlueSpies: cells('fixedBlueSpies'),
      traceGames: json['traceGames'] as int,
    );
  }
}

class GameJob {
  const GameJob({
    required this.id,
    required this.pairId,
    required this.seed,
    required this.experiment,
    required this.a,
    required this.b,
    required this.swapped,
    this.embassyA,
    this.embassyB,
    this.spiesA,
    this.spiesB,
  });
  final int id, pairId, seed;
  final String experiment;
  final PlayerSpec a, b;
  final bool swapped;
  // Openings for logical players A/B, both in red-oriented coordinates.
  final Hex? embassyA, embassyB;
  final List<Hex>? spiesA, spiesB;

  Map<String, dynamic> toJson() => {
    'id': id,
    'pairId': pairId,
    'seed': seed,
    'experiment': experiment,
    'a': a.toJson(),
    'b': b.toJson(),
    'swapped': swapped,
    'embassyA': embassyA?.label,
    'embassyB': embassyB?.label,
    'spiesA': spiesA?.map((cell) => cell.label).toList(),
    'spiesB': spiesB?.map((cell) => cell.label).toList(),
  };
}

int mixedSeed(int seed, int salt) {
  var value = (seed ^ (salt * 0x45d9f3b)) & 0x7fffffff;
  value = ((value ^ (value >> 16)) * 0x45d9f3b) & 0x7fffffff;
  return (value ^ (value >> 16)) & 0x7fffffff;
}

List<GameJob> planExperiment(ExperimentConfig config) {
  config.validate();
  final jobs = <GameJob>[];
  var pairId = 0;
  void addPairs(
    String experiment,
    PlayerSpec a,
    PlayerSpec b, {
    Hex? embassyA,
    Hex? embassyB,
    List<Hex>? spiesA,
    List<Hex>? spiesB,
  }) {
    for (var repeat = 0; repeat < config.repeats; repeat++) {
      final seed = mixedSeed(config.seed, pairId + 1);
      for (final swapped in [false, true]) {
        jobs.add(
          GameJob(
            id: jobs.length,
            pairId: pairId,
            seed: seed,
            experiment: experiment,
            a: a,
            b: b,
            swapped: swapped,
            embassyA: embassyA,
            embassyB: embassyB,
            spiesA: spiesA,
            spiesB: spiesB,
          ),
        );
      }
      pairId++;
    }
  }

  PlayerSpec spec(BotProfile profile, [SpyStrategy? spies]) => PlayerSpec(
    profile,
    embassy: config.embassy,
    spies: spies ?? config.spies,
  );

  final mode = config.mode;
  if (mode == ExperimentMode.matchup ||
      mode == ExperimentMode.suite ||
      mode == ExperimentMode.duel) {
    final profiles = config.profiles;
    for (var a = 0; a < profiles.length; a++) {
      for (var b = a; b < profiles.length; b++) {
        if (mode == ExperimentMode.duel &&
            profiles.length == 2 &&
            (a != 0 || b != 1)) {
          continue;
        }
        addPairs(
          'matchup',
          spec(profiles[a]),
          spec(profiles[b]),
          embassyA: config.fixedRedEmbassy,
          embassyB: config.fixedBlueEmbassy == null
              ? null
              : mirrored(config.fixedBlueEmbassy!),
          spiesA: config.fixedRedSpies,
          spiesB: config.fixedBlueSpies?.map(mirrored).toList(),
        );
      }
    }
  }
  if (mode == ExperimentMode.embassy || mode == ExperimentMode.suite) {
    final candidates = _canonicalEmbassies();
    for (final a in candidates) {
      for (final b in candidates) {
        addPairs(
          'embassy',
          spec(config.baseline),
          spec(config.baseline),
          embassyA: a,
          embassyB: b,
        );
      }
    }
  }
  if (mode == ExperimentMode.spies || mode == ExperimentMode.suite) {
    for (var a = 0; a < SpyStrategy.values.length; a++) {
      for (var b = a; b < SpyStrategy.values.length; b++) {
        addPairs(
          'spies',
          spec(config.baseline, SpyStrategy.values[a]),
          spec(config.baseline, SpyStrategy.values[b]),
          embassyA: config.fixedRedEmbassy ?? Hex.at(3, 5),
          embassyB: config.fixedBlueEmbassy == null
              ? Hex.at(3, 5)
              : mirrored(config.fixedBlueEmbassy!),
          spiesA: config.fixedRedSpies,
          spiesB: config.fixedBlueSpies?.map(mirrored).toList(),
        );
      }
    }
  }
  return jobs;
}

List<Hex> _canonicalEmbassies() {
  return CheDukGame.embassyCandidates(Team.red).toList()..sort(
    (a, b) =>
        a.row != b.row ? a.row.compareTo(b.row) : a.column.compareTo(b.column),
  );
}
