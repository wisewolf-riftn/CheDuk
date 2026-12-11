import 'dart:math';

List<Map<String, dynamic>> playerObservations(
  List<Map<String, dynamic>> games,
) => [
  for (final game in games)
    for (final team in ['red', 'blue'])
      {
        'experiment': game['experiment'],
        'gameId': game['id'],
        'pairId': game['pairId'],
        'seed': game['seed'],
        'team': team,
        'profile': game['${team}Profile'],
        'opponent': game['${team == 'red' ? 'blue' : 'red'}Profile'],
        'first': game['firstPlayer'] == team,
        'status': game['status'],
        'endReason': game['endReason'],
        'turns': game['turns'],
        'intel': game['${team}Intel'],
        'searchNodes': game['${team}SearchNodes'],
        'outcome': game['status'] == 'censored'
            ? 'censored'
            : game['winner'] == null
            ? 'draw'
            : game['winner'] == team
            ? 'win'
            : 'loss',
        'score': game['status'] == 'censored'
            ? null
            : game['winner'] == null
            ? .5
            : game['winner'] == team
            ? 1.0
            : 0.0,
        ...Map<String, dynamic>.from(game['${team}Opening'] as Map),
        ...Map<String, dynamic>.from(game['${team}Metrics'] as Map),
      },
];

double percentile(List<num> values, double fraction) {
  if (values.isEmpty) return 0;
  final ordered = values.map((value) => value.toDouble()).toList()..sort();
  final index = (ordered.length - 1) * fraction;
  final lower = index.floor(), upper = index.ceil();
  return ordered[lower] + (ordered[upper] - ordered[lower]) * (index - lower);
}

Map<String, dynamic> summarizeObservations(List<Map<String, dynamic>> rows) {
  final wins = rows.where((row) => row['outcome'] == 'win').length;
  final losses = rows.where((row) => row['outcome'] == 'loss').length;
  final draws = rows.where((row) => row['outcome'] == 'draw').length;
  final censored = rows.length - wins - losses - draws;
  final completed = wins + losses + draws;
  final scoreSum = wins + draws * .5;
  final clusters = <int, List<double>>{};
  for (final row in rows) {
    if (row['score'] != null) {
      (clusters[row['pairId'] as int] ??= []).add(
        (row['score'] as num).toDouble(),
      );
    }
  }
  final pairScores = clusters.values
      .map((values) => values.reduce((a, b) => a + b) / values.length)
      .toList();
  final pairScore = pairScores.isEmpty
      ? null
      : pairScores.reduce((a, b) => a + b) / pairScores.length;
  // Color-swapped legs are correlated: each seed pair is one sampling unit.
  // Hoeffding's bounded-mean radius is conservative, including all-win samples.
  final radius = pairScores.isEmpty
      ? null
      : sqrt(log(40) / (2 * pairScores.length));
  double mean(String key) => rows.isEmpty
      ? 0
      : rows
                .map((row) => (row[key] as num?)?.toDouble() ?? 0)
                .reduce((a, b) => a + b) /
            rows.length;
  return {
    'games': rows.length,
    'completed': completed,
    'wins': wins,
    'losses': losses,
    'draws': draws,
    'censored': censored,
    'independentPairs': clusters.length,
    'winRate': completed == 0 ? null : wins / completed,
    'decisiveWinRate': wins + losses == 0 ? null : wins / (wins + losses),
    'score': completed == 0 ? null : scoreSum / completed,
    'pairScore': pairScore,
    'pairScoreLow95': pairScore == null ? null : max(0.0, pairScore - radius!),
    'pairScoreHigh95': pairScore == null ? null : min(1.0, pairScore + radius!),
    'allGameScoreLow': rows.isEmpty ? null : scoreSum / rows.length,
    'allGameScoreHigh': rows.isEmpty
        ? null
        : (scoreSum + censored) / rows.length,
    'censorRate': rows.isEmpty ? 0.0 : censored / rows.length,
    'meanTurns': mean('turns'),
    'medianTurns': percentile(
      rows.map((row) => row['turns'] as num).toList(),
      .5,
    ),
    'meanIntel': mean('intel'),
    'meanCaptures': mean('captures'),
    'meanGeneralIntel': mean('generalIntel'),
    'meanAutomaticIntel': mean('automaticIntel'),
    'meanReturns': mean('returns'),
    'meanRepatriations': mean('repatriations'),
    'meanRevivals': mean('revivals'),
    'meanPasses': mean('passes'),
    'meanOccupations': mean('occupations'),
    'meanSpyCount': mean('spyCount'),
    'meanTerritoryCells': mean('territoryCells'),
    'intelWins': rows
        .where((row) => row['outcome'] == 'win' && row['endReason'] == 'intel')
        .length,
    'chiefWins': rows
        .where(
          (row) =>
              row['outcome'] == 'win' && row['endReason'] == 'chiefCaptured',
        )
        .length,
  };
}

List<Map<String, dynamic>> groupObservations(
  List<Map<String, dynamic>> rows,
  List<String> keys,
) {
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final row in rows) {
    final key = keys.map((field) => '${row[field]}').join('|');
    (groups[key] ??= []).add(row);
  }
  return [
    for (final group in groups.values)
      {
        for (final key in keys) key: group.first[key],
        ...summarizeObservations(group),
      },
  ]..sort((a, b) => (b['games'] as int).compareTo(a['games'] as int));
}

Map<String, dynamic> analyzeGames(List<Map<String, dynamic>> games) {
  final rows = playerObservations(games);
  final experiments =
      games.map((game) => game['experiment'] as String).toSet().toList()
        ..sort();
  final byExperiment = <Map<String, dynamic>>[];
  for (final experiment in experiments) {
    final cohort = games
        .where((game) => game['experiment'] == experiment)
        .toList();
    final completed = cohort
        .where((game) => game['status'] == 'finished')
        .toList();
    final decisive = completed.where((game) => game['winner'] != null).toList();
    byExperiment.add({
      'experiment': experiment,
      'games': cohort.length,
      'pairs': cohort.map((game) => game['pairId']).toSet().length,
      'completed': completed.length,
      'censored': cohort.length - completed.length,
      'redWins': decisive.where((game) => game['winner'] == 'red').length,
      'blueWins': decisive.where((game) => game['winner'] == 'blue').length,
      'firstWins': decisive
          .where((game) => game['winner'] == game['firstPlayer'])
          .length,
      'secondWins': decisive
          .where((game) => game['winner'] != game['firstPlayer'])
          .length,
      'draws': completed.length - decisive.length,
      'intelWins': completed
          .where((game) => game['endReason'] == 'intel')
          .length,
      'chiefWins': completed
          .where((game) => game['endReason'] == 'chiefCaptured')
          .length,
      'meanTurns':
          cohort.map((game) => game['turns'] as int).reduce((a, b) => a + b) /
          cohort.length,
      'medianTurns': percentile(
        cohort.map((game) => game['turns'] as num).toList(),
        .5,
      ),
      'p90Turns': percentile(
        cohort.map((game) => game['turns'] as num).toList(),
        .9,
      ),
      'completedMeanTurns': completed.isEmpty
          ? null
          : completed
                    .map((game) => game['turns'] as int)
                    .reduce((a, b) => a + b) /
                completed.length,
    });
  }
  final spyRows = <Map<String, dynamic>>[
    for (final row in rows)
      for (final cell in row['canonicalSpies'] as List)
        {...row, 'spyCell': cell},
  ];
  final redRows = {
    for (final row in rows)
      if (row['team'] == 'red') row['gameId']: row,
  };
  final pairRows = [
    for (final game in games)
      {
        ...redRows[game['id']]!,
        'redEmbassy': (game['redOpening'] as Map)['embassy'],
        'blueEmbassy': (game['blueOpening'] as Map)['embassy'],
      },
  ];
  return {
    'experiments': byExperiment,
    'profiles': groupObservations(rows, ['experiment', 'profile']),
    'matchups': groupObservations(rows, ['experiment', 'profile', 'opponent']),
    'colors': groupObservations(rows, ['experiment', 'team']),
    'firstPlayer': groupObservations(rows, ['experiment', 'first']),
    'embassies': groupObservations(rows, ['experiment', 'canonicalEmbassy']),
    'embassyPairs': groupObservations(pairRows, [
      'experiment',
      'redEmbassy',
      'blueEmbassy',
    ]),
    'distances': groupObservations(rows, ['experiment', 'distance']),
    'territories': groupObservations(rows, ['experiment', 'territoryCells']),
    'spyStrategies': groupObservations(rows, ['experiment', 'spyStrategy']),
    'spyCounts': groupObservations(rows, ['experiment', 'spyCount']),
    'spyCells': groupObservations(spyRows, ['experiment', 'spyCell']),
    'spyFrontDistance': groupObservations(
      [
        for (final row in rows)
          {
            ...row,
            'frontDistanceBin': (row['spyFrontDistance'] as num).floor(),
          },
      ],
      ['experiment', 'frontDistanceBin'],
    ),
    'spySpread': groupObservations(
      [
        for (final row in rows)
          {...row, 'spreadBin': (row['spySpread'] as num).floor()},
      ],
      ['experiment', 'spreadBin'],
    ),
  };
}
