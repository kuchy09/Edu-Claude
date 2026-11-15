// What a student studies: curriculum, grade and subjects. Pure Dart (no Flutter or
// Supabase imports) so it can be unit tested anywhere.

/// The most subjects a student can pick (the database enforces the same limit).
const maxSubjects = 12;

int _int(Object? v) =>
    v is num ? v.toInt() : (v is String ? int.tryParse(v) ?? 0 : 0);

String? _name(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

class CurriculumOption {
  const CurriculumOption({required this.id, required this.name});
  final int id;
  final String name;

  /// A friendlier label for the known Kenyan curricula; unknown ones show their name.
  String get label => switch (name) {
    'CBC' => 'CBC (Competency Based Curriculum)',
    'KCSE' => 'KCSE (8-4-4)',
    _ => name,
  };
}

class GradeOption {
  const GradeOption({
    required this.id,
    required this.curriculumId,
    required this.name,
    required this.order,
  });
  final int id;
  final int curriculumId;
  final String name;
  final int order;
}

class SubjectOption {
  const SubjectOption({
    required this.id,
    required this.curriculumId,
    required this.name,
  });
  final int id;
  final int curriculumId;
  final String name;
}

/// The curricula, grades and subjects the student can choose from (read from the database).
class StudiesCatalog {
  const StudiesCatalog({
    this.curriculums = const [],
    this.grades = const [],
    this.subjects = const [],
  });

  /// Builds the catalog from database rows, skipping rows that are incomplete.
  factory StudiesCatalog.fromRows({
    required List<Map<String, dynamic>> curriculums,
    required List<Map<String, dynamic>> grades,
    required List<Map<String, dynamic>> subjects,
  }) {
    return StudiesCatalog(
      curriculums: [
        for (final r in curriculums)
          if (_name(r['name']) case final name?)
            CurriculumOption(id: _int(r['id']), name: name),
      ],
      grades: [
        for (final r in grades)
          if (_name(r['name']) case final name?)
            GradeOption(
              id: _int(r['id']),
              curriculumId: _int(r['curriculum_id']),
              name: name,
              order: _int(r['sequence_order']),
            ),
      ]..sort((a, b) => a.order.compareTo(b.order)),
      subjects: [
        for (final r in subjects)
          if (_name(r['name']) case final name?)
            SubjectOption(
              id: _int(r['id']),
              curriculumId: _int(r['curriculum_id']),
              name: name,
            ),
      ]..sort((a, b) => a.name.compareTo(b.name)),
    );
  }

  final List<CurriculumOption> curriculums;
  final List<GradeOption> grades;
  final List<SubjectOption> subjects;

  bool get isEmpty => curriculums.isEmpty;

  List<GradeOption> gradesFor(int curriculumId) => [
    for (final g in grades)
      if (g.curriculumId == curriculumId) g,
  ];

  List<SubjectOption> subjectsFor(int curriculumId) => [
    for (final s in subjects)
      if (s.curriculumId == curriculumId) s,
  ];
}

/// A student's choice. Immutable; every change returns a new value.
class StudiesSelection {
  const StudiesSelection({
    this.curriculumId,
    this.gradeLevelId,
    this.subjectIds = const {},
  });

  final int? curriculumId;
  final int? gradeLevelId;
  final Set<int> subjectIds;

  /// A curriculum and a grade are the minimum needed to recommend books.
  bool get isComplete => curriculumId != null && gradeLevelId != null;

  /// Changing the curriculum clears the grade and subjects, which belong to it.
  StudiesSelection withCurriculum(int? id) =>
      id == curriculumId ? this : StudiesSelection(curriculumId: id);

  StudiesSelection withGrade(int? id) => StudiesSelection(
    curriculumId: curriculumId,
    gradeLevelId: id,
    subjectIds: subjectIds,
  );

  /// Adds the subject, or removes it if already chosen. Ignores additions past [maxSubjects].
  StudiesSelection toggleSubject(int id) {
    final next = {...subjectIds};
    if (!next.remove(id)) {
      if (next.length >= maxSubjects) return this;
      next.add(id);
    }
    return StudiesSelection(
      curriculumId: curriculumId,
      gradeLevelId: gradeLevelId,
      subjectIds: next,
    );
  }

  /// Drops a grade or subjects that don't belong to the chosen curriculum.
  StudiesSelection sanitized(StudiesCatalog catalog) {
    final cur = curriculumId;
    if (cur == null || !catalog.curriculums.any((c) => c.id == cur)) {
      return const StudiesSelection();
    }
    final gradeOk = catalog.gradesFor(cur).any((g) => g.id == gradeLevelId);
    final validSubjects = {for (final s in catalog.subjectsFor(cur)) s.id};
    return StudiesSelection(
      curriculumId: cur,
      gradeLevelId: gradeOk ? gradeLevelId : null,
      subjectIds: {
        for (final id in subjectIds)
          if (validSubjects.contains(id)) id,
      },
    );
  }

  List<int> get _sortedSubjects => subjectIds.toList()..sort();

  /// Sent with sign-up; the database copies it onto the new profile.
  Map<String, Object> toMetadata() => {
    if (curriculumId != null) 'curriculum_id': curriculumId!,
    if (gradeLevelId != null) 'grade_level_id': gradeLevelId!,
    'subject_ids': _sortedSubjects,
  };

  /// Columns to update on the student's profile.
  Map<String, Object?> toProfileUpdate() => {
    'curriculum_id': curriculumId,
    'grade_level_id': gradeLevelId,
    'subject_ids': _sortedSubjects,
  };
}
