import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cheduk/game/engine.dart';
import 'package:cheduk/game/model.dart';
import 'package:cheduk/simulation/actions.dart';
import 'package:cheduk/simulation/analysis.dart';
import 'package:cheduk/simulation/experiment.dart';
import 'package:cheduk/simulation/profiles.dart';
import 'package:cheduk/simulation/report.dart';
import 'package:cheduk/simulation/runner.dart';

const usage = '''CheDuk balance simulator (pure Dart, no Flutter UI required)

dart run tool/simulate.dart [options]
  --mode matchup|embassy|spies|suite|duel   default: matchup
  --profiles random,balanced,aggressive,intel,defensive,opportunistic
  --baseline balanced                     embassy/spy experiments
  --repeats 3                             seeds per condition; two color-swapped legs each
  --seed 20261012 --max-turns 180
  --depth 1|2 --beam 12 --reply-beam 6      bounded search (random bot is uniform)
  --embassy random|near|wide|safe           used in matchup/duel
  --spies random|frontline|spread|defensive used in matchup/embassy/duel
  --tie-order first|second|random           turn order picked by the closer (or drawn) player
  --red-embassy F4 --blue-embassy D5        fixed logical A/B openings in leg 1
  --red-spies G4,F3,D1,E2 --blue-spies C5,D6,E8,E7 exact ordered spy cells (duel only)
  --weights path.json                     custom profiles / built-in overrides
  --workers 4 --trace-games 4
  --out build/simulation/latest
  --replay result-directory --game ID      reproduce one game with a full trace
  --analyze result-directory               rebuild reports from saved games
  --help

suite = style round robin + 23x23 embassy sweep + four spy strategy round robin.
Each swapped leg mirrors the complete logical player condition, including fixed cells.
The rules are symmetric, so that leg is derived from the first one, not searched again;
red and blue totals are therefore equal by construction.
Turn-limit games are censored, NOT forced draws. report.html works offline.
''';

Map<String, String> arguments(List<String> args) {
  const allowed = {
    'mode',
    'profiles',
    'baseline',
    'repeats',
    'seed',
    'max-turns',
    'depth',
    'beam',
    'reply-beam',
    'embassy',
    'spies',
    'tie-order',
    'red-embassy',
    'blue-embassy',
    'red-spies',
    'blue-spies',
    'weights',
    'workers',
    'trace-games',
    'out',
    'replay',
    'analyze',
    'game',
  };
  final result = <String, String>{};
  for (var index = 0; index < args.length; index++) {
    final arg = args[index];
    if (!arg.startsWith('--')) {
      throw FormatException('Expected --option, got $arg');
    }
    final split = arg.substring(2).split('=');
    final key = split.first;
    if (!allowed.contains(key)) throw FormatException('Unknown option --$key');
    if (result.containsKey(key)) {
      throw FormatException('Duplicate option --$key');
    }
    String value;
    if (split.length > 1) {
      value = split.skip(1).join('=');
    } else {
      if (index + 1 >= args.length || args[index + 1].startsWith('--')) {
        throw FormatException('Missing value for --$key');
      }
      value = args[++index];
    }
    if (value.isEmpty) throw FormatException('Empty value for --$key');
    result[key] = value;
  }
  return result;
}

Future<String> sourceFingerprint() async {
  var hash = 0x811c9dc5;
  final root = Directory.fromUri(Platform.script.resolve('../lib/'));
  final files =
      root
          .listSync(recursive: true)
          .whereType<File>()
          .where(
            (file) =>
                file.path.endsWith('.dart') &&
                (file.path.contains(
                      '${Platform.pathSeparator}game${Platform.pathSeparator}',
                    ) ||
                    file.path.contains(
                      '${Platform.pathSeparator}simulation${Platform.pathSeparator}',
                    )),
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    for (final byte in await file.readAsBytes()) {
      hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
    }
  }
  return 'fnv1a32:${hash.toRadixString(16).padLeft(8, '0')}';
}

Future<void> main(List<String> args) async {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.write(usage);
    return;
  }
  try {
    final options = arguments(args);
    int number(String key, int fallback) {
      final value = int.tryParse(options[key] ?? '$fallback');
      if (value == null || value < 0) {
        throw FormatException('--$key must be a nonnegative integer');
      }
      return value;
    }

    if (options.containsKey('analyze')) {
      if (options.containsKey('replay')) {
        throw const FormatException('Choose --analyze or --replay.');
      }
      final directory = Directory(options['analyze']!);
      final config = ExperimentConfig.fromJson(
        jsonDecode(await File('${directory.path}/config.json').readAsString())
            as Map<String, dynamic>,
      );
      final metadata = jsonDecode(
        await File('${directory.path}/manifest.json').readAsString(),
      ) as Map<String, dynamic>;
      final lines = await File('${directory.path}/games.jsonl').readAsLines();
      final games = [
        for (final line in lines)
          if (line.trim().isNotEmpty) jsonDecode(line) as Map<String, dynamic>,
      ];
      for (var index = 0; index < games.length; index++) {
        final file = File(
          '${directory.path}/traces/game-${games[index]['id']}.json',
        );
        if (await file.exists()) {
          games[index] =
              jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        }
      }
      final template = await File.fromUri(
        Platform.script.resolve('simulation_report.html'),
      ).readAsString();
      await writeReport(
        directory,
        config,
        games,
        htmlTemplate: template,
        metadata: {
          ...metadata,
          'reportSourceFingerprint': await sourceFingerprint(),
        },
      );
      stdout.writeln(
        'Rebuilt ${games.length} games: ${directory.absolute.path}/report.html',
      );
      return;
    }
    if (options.containsKey('replay')) {
      if (!options.containsKey('game')) {
        throw const FormatException('--replay requires --game');
      }
      final directory = Directory(options['replay']!);
      final config = ExperimentConfig.fromJson(
        jsonDecode(await File('${directory.path}/config.json').readAsString())
            as Map<String, dynamic>,
      );
      final id = number('game', 0);
      final jobs = planExperiment(config).where((job) => job.id == id);
      if (jobs.isEmpty) {
        throw FormatException('Game ID $id is not in this experiment.');
      }
      final manifest = jsonDecode(
        await File('${directory.path}/manifest.json').readAsString(),
      ) as Map;
      final fingerprint = await sourceFingerprint();
      if (manifest['sourceFingerprint'] != fingerprint) {
        stderr.writeln(
          'Source fingerprint changed; replay may differ from the original run.',
        );
      }
      final game = runGame(jobs.single, config, trace: true);
      final target = File('${directory.path}/replay-$id.json');
      await target.writeAsString(
        const JsonEncoder.withIndent('  ').convert(game),
      );
      stdout.writeln(
        'Game $id: ${game['endReason']} / winner=${game['winner']} / ${game['turns']} turns',
      );
      stdout.writeln(
        'Replay: ${target.absolute.path} (load this JSON in the report replay panel)',
      );
      return;
    }
    if (options.containsKey('game')) {
      throw const FormatException('--game requires --replay');
    }
    final registry = {
      for (final profile in BotProfile.builtIns) profile.name: profile,
    };
    if (options.containsKey('weights')) {
      final parsed = jsonDecode(await File(options['weights']!).readAsString());
      if (parsed is! Map || parsed['profiles'] is! List) {
        throw const FormatException('Weights file needs a profiles array.');
      }
      final seen = <String>{};
      for (final value in parsed['profiles'] as List) {
        final profile = BotProfile.fromJson(
          Map<String, dynamic>.from(value as Map),
        );
        if (!seen.add(profile.name)) {
          throw FormatException('Duplicate custom profile ${profile.name}');
        }
        registry[profile.name] = profile;
      }
    }
    BotProfile profile(String name) =>
        registry[name] ?? (throw FormatException('Unknown profile $name'));
    final mode = ExperimentMode.values.byName(options['mode'] ?? 'matchup');
    final names =
        (options['profiles'] ??
                (mode == ExperimentMode.duel
                    ? 'balanced'
                    : BotProfile.builtIns
                          .map((profile) => profile.name)
                          .join(',')))
            .split(',');
    if (names.toSet().length != names.length) {
      throw const FormatException('Profiles must be distinct.');
    }
    final config = ExperimentConfig(
      mode: mode,
      repeats: number('repeats', 3),
      seed: number('seed', 20261012),
      maxTurns: number('max-turns', 180),
      profiles: names.map(profile).toList(),
      baseline: profile(options['baseline'] ?? 'balanced'),
      embassy: EmbassyStrategy.values.byName(options['embassy'] ?? 'random'),
      spies: SpyStrategy.values.byName(options['spies'] ?? 'spread'),
      tieOrder: TieOrder.values.byName(options['tie-order'] ?? 'first'),
      search: SearchSettings(
        depth: number('depth', 1),
        beam: number('beam', 12),
        replyBeam: number('reply-beam', 6),
      ),
      fixedRedEmbassy: options['red-embassy'] == null
          ? null
          : parseCell(options['red-embassy']!),
      fixedBlueEmbassy: options['blue-embassy'] == null
          ? null
          : parseCell(options['blue-embassy']!),
      fixedRedSpies: options['red-spies']?.split(',').map(parseCell).toList(),
      fixedBlueSpies: options['blue-spies']?.split(',').map(parseCell).toList(),
      traceGames: number('trace-games', 4),
    );
    final workers = number('workers', min(4, Platform.numberOfProcessors));
    if (workers < 1) throw const FormatException('workers must be positive.');
    config.validate();
    if (config.fixedRedEmbassy != null &&
        !CheDukGame.embassyCandidates(Team.red)
            .contains(config.fixedRedEmbassy)) {
      throw const FormatException('Invalid fixed red embassy.');
    }
    if (config.fixedBlueEmbassy != null &&
        !CheDukGame.embassyCandidates(Team.blue)
            .contains(config.fixedBlueEmbassy)) {
      throw const FormatException('Invalid fixed blue embassy.');
    }
    if ((config.fixedRedSpies != null || config.fixedBlueSpies != null) &&
        config.mode != ExperimentMode.duel) {
      throw const FormatException(
        'Exact spy cells are supported in duel mode.',
      );
    }
    final jobs = planExperiment(config);
    final output = Directory(options['out'] ?? 'build/simulation/latest');
    final watch = Stopwatch()..start();
    stdout.writeln(
      '${jobs.length} games / ${jobs.length ~/ 2} color-swapped pairs; seed=${config.seed}, workers=$workers',
    );
    stdout.writeln(
      'depth=${config.search.depth}, beam=${config.search.beam}, turn cap=${config.maxTurns}',
    );
    var lastProgress = -1;
    final games = await runExperiment(
      jobs,
      config,
      workers: workers,
      onProgress: (done, total) {
        final percent = done * 100 ~/ total;
        if (percent >= lastProgress + 5 || done == total) {
          stdout.writeln(
            '$done/$total ($percent%) · ${watch.elapsed.inSeconds}s',
          );
          lastProgress = percent;
        }
      },
    );
    final metadata = {
      'schemaVersion': 1,
      'agentVersion': 2,
      'sourceFingerprint': await sourceFingerprint(),
      'dartVersion': Platform.version,
      'workers': workers,
      'elapsedSeconds': watch.elapsedMilliseconds / 1000,
      'arguments': args,
      'games': games.length,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'samplingUnit': 'color-swapped seed pair',
      'turnLimitIsDraw': false,
    };
    final template = await File.fromUri(
      Platform.script.resolve('simulation_report.html'),
    ).readAsString();
    await writeReport(
      output,
      config,
      games,
      htmlTemplate: template,
      metadata: metadata,
    );
    for (final row in analyzeGames(games)['experiments'] as List) {
      stdout.writeln(
        '${row['experiment']}: intel=${row['intelWins']}, chief=${row['chiefWins']}, draws=${row['draws']}, censored=${row['censored']}',
      );
    }
    stdout.writeln(
      'Report: ${File('${output.path}/report.html').absolute.path}',
    );
  } on Object catch (error, stack) {
    stderr.writeln('Simulation failed: $error');
    if (error is! FormatException &&
        error is! ArgumentError &&
        error is! FileSystemException) {
      stderr.writeln(stack);
    }
    exitCode = 64;
  }
}
