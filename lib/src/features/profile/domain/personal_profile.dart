/// About the person using FinFlow: asked once after sign-in so tips and
/// (later) AI insights fit their age and situation. Name and date of birth
/// are required; everything else can be skipped and filled in Settings.
class PersonalProfile {
  const PersonalProfile({
    this.name = '',
    this.dob,
    this.occupation,
    this.married,
    this.kids = 0,
    this.parentsDependent = false,
    this.goal,
    this.city = '',
    this.risk,
  });

  final String name;

  /// Date of birth (date only).
  final DateTime? dob;

  /// One of [occupations]' keys.
  final String? occupation;
  final bool? married;
  final int kids;

  /// Whether parents rely on this person financially.
  final bool parentsDependent;

  /// One of [goals]' keys.
  final String? goal;
  final String city;

  /// 'low', 'medium' or 'high'.
  final String? risk;

  static const occupations = {
    'salaried': 'Salaried',
    'self_employed': 'Self-employed',
    'business': 'Business owner',
    'student': 'Student',
    'homemaker': 'Homemaker',
    'retired': 'Retired',
  };

  static const goals = {
    'save_more': 'Save more each month',
    'clear_debt': 'Clear my loans',
    'emergency_fund': 'Build an emergency fund',
    'buy_home': 'Buy a home',
    'kids_education': "Kids' education",
    'retire_early': 'Retire early',
    'grow_wealth': 'Grow my investments',
  };

  static const risks = {'low': 'Low', 'medium': 'Medium', 'high': 'High'};

  /// Name and date of birth are filled: the app can be used.
  bool get isComplete => name.trim().isNotEmpty && dob != null;

  /// Age in whole years on [on] (today when omitted), or null.
  int? age([DateTime? on]) {
    final birth = dob;
    if (birth == null) return null;
    final now = on ?? DateTime.now();
    var years = now.year - birth.year;
    if (now.month < birth.month ||
        (now.month == birth.month && now.day < birth.day)) {
      years--;
    }
    return years;
  }

  /// People who depend on this person's income.
  int get dependents => (married == true ? 1 : 0) + kids +
      (parentsDependent ? 2 : 0);

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> toMap() => {
    'name': name.trim(),
    'dob': dob == null ? null : _date(dob!),
    'occupation': occupation,
    'married': married,
    'kids': kids,
    'parents_dependent': parentsDependent,
    'goal': goal,
    'city': city.trim(),
    'risk': risk,
  };

  factory PersonalProfile.fromMap(Map<String, dynamic> map) {
    return PersonalProfile(
      name: (map['name'] as String?) ?? '',
      dob: DateTime.tryParse((map['dob'] as String?) ?? ''),
      occupation: map['occupation'] as String?,
      married: map['married'] as bool?,
      kids: (map['kids'] as num?)?.toInt() ?? 0,
      parentsDependent: (map['parents_dependent'] as bool?) ?? false,
      goal: map['goal'] as String?,
      city: (map['city'] as String?) ?? '',
      risk: map['risk'] as String?,
    );
  }
}
