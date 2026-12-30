/// Product targets for one conversation. The measured or calculated ceiling
/// always wins. A sustained run also leaves extra memory for other programs.
const tuningGoals = ['balanced', 'fast', 'sustained', 'long_context'];
const guidedMinimum = 16384;
int? goalLimit(String? goal) => switch (goal) {
  'fast' => guidedMinimum,
  'balanced' => 32768,
  'sustained' => 65536,
  _ => null,
};
int extraHeadroom(String? goal) => goal == 'sustained' ? 1 << 30 : 0;
