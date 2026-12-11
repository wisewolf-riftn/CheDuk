/// Pointy-top axial coordinates. Positive r goes down the board.
class Hex {
  const Hex(this.q, this.r);

  factory Hex.at(int row, int column) => Hex(column - (row + 1) ~/ 2, row);

  final int q;
  final int r;

  int get row => r;
  int get column => q + (r + 1) ~/ 2;
  bool get isOnBoard => row >= 0 && row < 8 && column >= 0 && column < 9;
  String get label => '${String.fromCharCode(65 + column)}${row + 1}';

  // 0°, 60°, 120°, 180°, 240°, 300°, counterclockwise.
  static const directions = [
    Hex(1, 0),
    Hex(1, -1),
    Hex(0, -1),
    Hex(-1, 0),
    Hex(-1, 1),
    Hex(0, 1),
  ];

  static final List<Hex> cells = List.unmodifiable([
    for (var row = 0; row < 8; row++)
      for (var column = 0; column < 9; column++) Hex.at(row, column),
  ]);

  Hex operator +(Hex other) => Hex(q + other.q, r + other.r);

  int distanceTo(Hex other) {
    final dq = (q - other.q).abs();
    final dr = (r - other.r).abs();
    final ds = (q + r - other.q - other.r).abs();
    return [dq, dr, ds].reduce((a, b) => a > b ? a : b);
  }

  @override
  bool operator ==(Object other) =>
      other is Hex && q == other.q && r == other.r;

  @override
  int get hashCode => Object.hash(q, r);

  @override
  String toString() => '$q,$r';
}
