import 'dart:convert';
import 'dart:io';

import 'analysis.dart';
import 'experiment.dart';

String csv(List<Map<String, dynamic>> rows) {
  if (rows.isEmpty) return '';
  final keys = rows.expand((row) => row.keys).toSet().toList();
  String escape(Object? value) {
    final text = value == null
        ? ''
        : value is Map || value is List
        ? jsonEncode(value)
        : '$value';
    return '"${text.replaceAll('"', '""')}"';
  }

  return [
    keys.map(escape).join(','),
    for (final row in rows) keys.map((key) => escape(row[key])).join(','),
  ].join('\r\n');
}

Future<void> writeReport(
  Directory output,
  ExperimentConfig config,
  List<Map<String, dynamic>> games, {
  required String htmlTemplate,
  required Map<String, dynamic> metadata,
}) async {
  await output.create(recursive: true);
  final summary = analyzeGames(games);
  final rows = playerObservations(games);
  final lightweight = [
    for (final game in games)
      {
        for (final entry in game.entries)
          if (!{'trace', 'history', 'initialBoard'}.contains(entry.key))
            entry.key: entry.value,
      },
  ];
  final traces = games.where((game) => game.containsKey('trace')).toList();
  final data = {
    'config': config.toJson(),
    'metadata': metadata,
    'games': lightweight,
    'observations': rows,
    'summary': summary,
    'traces': traces,
  };
  const pretty = JsonEncoder.withIndent('  ');
  Future<void> write(String name, String value) =>
      File('${output.path}/$name').writeAsString(value);
  await write('config.json', pretty.convert(config.toJson()));
  await write('manifest.json', pretty.convert(metadata));
  await write('summary.json', pretty.convert(summary));
  await write('games.jsonl', lightweight.map(jsonEncode).join('\n'));
  await write('players.csv', '\uFEFF${csv(rows)}');
  await write('games.csv', '\uFEFF${csv(lightweight)}');
  for (final entry in summary.entries) {
    await write(
      '${entry.key}.csv',
      '\uFEFF${csv((entry.value as List).cast<Map<String, dynamic>>())}',
    );
  }
  final traceDirectory = Directory('${output.path}/traces');
  await traceDirectory.create(recursive: true);
  for (final trace in traces) {
    await File('${traceDirectory.path}/game-${trace['id']}.json')
        .writeAsString(pretty.convert(trace));
  }
  final inline = jsonEncode(data)
      .replaceAll('<', r'\u003c')
      .replaceAll('\u2028', r'\u2028')
      .replaceAll('\u2029', r'\u2029');
  await write(
    'report.html',
    htmlTemplate.replaceFirst('__REPORT_DATA__', inline),
  );
  await write('summary.md', markdownSummary(summary, config, metadata));
}

String markdownSummary(
  Map<String, dynamic> summary,
  ExperimentConfig config,
  Map<String, dynamic> metadata,
) {
  String pct(Object? value) =>
      value == null ? '—' : '${((value as num) * 100).toStringAsFixed(1)}%';
  final output = StringBuffer('# CheDuk 자동 대국 결과\n\n');
  output.writeln(
    '시드 `${config.seed}`, 탐색 깊이 `${config.search.depth}`, 후보 `${config.search.beam}`, 턴 상한 `${config.maxTurns}`.',
  );
  output.writeln('엔진/정책 소스 지문: `${metadata['sourceFingerprint']}`.\n');
  output.writeln(
    '봇 성향과 제한된 탐색을 사용한 실험이다. 실제 사람의 승률이나 최적 전략의 증명으로 해석하지 않는다. 색상 교환 대국 두 판은 한 쌍으로 집계하며, 턴 상한은 규칙상 무승부와 구분한다.',
  );
  output.writeln(
    '\n| 실험 | 대국 / 쌍 | 정보 승리 | 수반 포획 | 무승부 | 상한 미종료 | 종료 대국 평균 턴 |\n|---|---:|---:|---:|---:|---:|---:|',
  );
  for (final row
      in (summary['experiments'] as List).cast<Map<String, dynamic>>()) {
    output.writeln(
      '| ${row['experiment']} | ${row['games']} / ${row['pairs']} | ${row['intelWins']} | ${row['chiefWins']} | ${row['draws']} | ${row['censored']} | ${row['completedMeanTurns'] == null ? '—' : (row['completedMeanTurns'] as num).toStringAsFixed(1)} |',
    );
  }
  output.writeln(
    '\n## 성향별 결과\n\n점수율은 승리 1, 무승부 0.5이며 미종료 대국은 제외한다. 전 대국 범위는 미종료 대국의 결과를 모두 패배 또는 모두 승리로 놓은 범위다.\n',
  );
  output.writeln(
    '| 실험 | 성향 | 승 / 패 / 무 / 미종료 | 종료 점수율 | 전 대국 점수 범위 | 쌍 수 |\n|---|---|---:|---:|---:|---:|',
  );
  for (final row
      in (summary['profiles'] as List).cast<Map<String, dynamic>>()) {
    output.writeln(
      '| ${row['experiment']} | ${row['profile']} | ${row['wins']} / ${row['losses']} / ${row['draws']} / ${row['censored']} | ${pct(row['score'])} | ${pct(row['allGameScoreLow'])}–${pct(row['allGameScoreHigh'])} | ${row['independentPairs']} |',
    );
  }
  output.writeln(
    '\n## 선후공\n\n| 실험 | 선후공 | 표본 | 종료 점수율 | 색상 교환 쌍 단위 95% 범위 |\n|---|---|---:|---:|---:|',
  );
  for (final row
      in (summary['firstPlayer'] as List).cast<Map<String, dynamic>>()) {
    output.writeln(
      '| ${row['experiment']} | ${row['first'] == true ? '선공' : '후공'} | ${row['games']} | ${pct(row['score'])} | ${pct(row['pairScoreLow95'])}–${pct(row['pairScoreHigh95'])} |',
    );
  }
  output.writeln(
    '\n## 해석 기준\n\n- 서로 다른 실험 모드는 합쳐서 순위를 매기지 않는다. 대사관 전수 실험은 같은 기준 성향과 첩자 전략을 사용하고, 첩자 전략 실험은 대사관을 고정한다.\n- 배치별 표는 관찰된 조건부 결과다. 성향·상대·선후공·영역 크기·첩자 수의 교란을 필터와 세부 CSV로 확인한다.\n- 첩자 칸별 표본은 같은 대국의 다른 첩자 칸과 겹친다. 각 칸의 결과를 독립 표본처럼 합산하지 않는다.\n- 95% 범위는 완료 표본의 쌍 단위 평균 점수에 Hoeffding 경계를 적용한 보수적 범위다. 상한 미종료로 생기는 선택 편향은 해결하지 않으며, 전 대국 점수 범위와 미종료율을 함께 본다.\n- 얕은 탐색의 약점이 특정 배치나 성향에 유리할 수 있다. 반복 수, 턴 상한, 탐색 깊이를 늘린 재실험과 사람의 대국으로 확인한다.\n\n대사관·첩자 히트맵, 조건 필터, 분포와 대국 재생은 `report.html`에서 확인한다.',
  );
  return output.toString();
}
