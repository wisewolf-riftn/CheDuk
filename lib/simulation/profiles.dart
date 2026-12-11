enum EmbassyStrategy { random, near, wide, safe }

enum SpyStrategy { random, frontline, spread, defensive }

class BotProfile {
  const BotProfile(
    this.name,
    this.label, {
    this.material = 5,
    this.intel = 12,
    this.spyProgress = 5,
    this.pressure = 3,
    this.safety = 5,
    this.denial = 5,
    this.embassy = 4,
    this.mobility = .15,
    this.exploration = .05,
    this.randomPlay = false,
  });

  final String name;
  final String label;
  final double material,
      intel,
      spyProgress,
      pressure,
      safety,
      denial,
      embassy,
      mobility,
      exploration;
  final bool randomPlay;

  static const builtIns = [
    BotProfile('random', '무작위', randomPlay: true),
    BotProfile('balanced', '균형형'),
    BotProfile(
      'aggressive',
      '포획·수반 압박형',
      material: 9,
      intel: 7,
      spyProgress: 3,
      pressure: 12,
      safety: 2,
      denial: 3,
    ),
    BotProfile(
      'intel',
      '첩보 집중형',
      material: 3,
      intel: 23,
      spyProgress: 13,
      pressure: 1,
      safety: 4,
      denial: 4,
      embassy: 8,
    ),
    BotProfile(
      'defensive',
      '방어·첩보 차단형',
      material: 6,
      intel: 10,
      spyProgress: 3,
      pressure: 2,
      safety: 12,
      denial: 15,
    ),
    BotProfile(
      'opportunistic',
      '기회주의형',
      material: 8,
      intel: 17,
      spyProgress: 7,
      pressure: 7,
      safety: 6,
      embassy: 10,
      exploration: .12,
    ),
  ];

  factory BotProfile.fromJson(Map<String, dynamic> json) {
    const allowed = {
      'name',
      'label',
      'material',
      'intel',
      'spyProgress',
      'pressure',
      'safety',
      'denial',
      'embassy',
      'mobility',
      'exploration',
      'randomPlay',
    };
    for (final key in json.keys) {
      if (!allowed.contains(key)) {
        throw FormatException('Unknown profile field: $key');
      }
    }
    final name = json['name'];
    if (name is! String || !RegExp(r'^[a-z][a-z0-9_-]*$').hasMatch(name)) {
      throw const FormatException(
        'Profile name must be a lowercase identifier.',
      );
    }
    double weight(String key, double fallback) {
      final value = json[key] ?? fallback;
      if (value is! num ||
          !value.isFinite ||
          value < 0 ||
          (key == 'exploration' && value > 1)) {
        throw FormatException('Invalid profile weight: $key');
      }
      return value.toDouble();
    }

    if (json['randomPlay'] != null && json['randomPlay'] is! bool) {
      throw const FormatException('randomPlay must be boolean.');
    }
    return BotProfile(
      name,
      json['label'] as String? ?? name,
      material: weight('material', 5),
      intel: weight('intel', 12),
      spyProgress: weight('spyProgress', 5),
      pressure: weight('pressure', 3),
      safety: weight('safety', 5),
      denial: weight('denial', 5),
      embassy: weight('embassy', 4),
      mobility: weight('mobility', .15),
      exploration: weight('exploration', .05),
      randomPlay: json['randomPlay'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'label': label,
    'material': material,
    'intel': intel,
    'spyProgress': spyProgress,
    'pressure': pressure,
    'safety': safety,
    'denial': denial,
    'embassy': embassy,
    'mobility': mobility,
    'exploration': exploration,
    'randomPlay': randomPlay,
  };
}

class PlayerSpec {
  const PlayerSpec(
    this.profile, {
    this.embassy = EmbassyStrategy.random,
    this.spies = SpyStrategy.spread,
  });
  final BotProfile profile;
  final EmbassyStrategy embassy;
  final SpyStrategy spies;
  Map<String, dynamic> toJson() => {
    'profile': profile.toJson(),
    'embassy': embassy.name,
    'spies': spies.name,
  };
}

class SearchSettings {
  const SearchSettings({this.depth = 1, this.beam = 12, this.replyBeam = 6});
  final int depth, beam, replyBeam;
  Map<String, dynamic> toJson() => {
    'depth': depth,
    'beam': beam,
    'replyBeam': replyBeam,
  };
}
