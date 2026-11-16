import 'package:eduai/features/studies/studies_models.dart';
import 'package:flutter_test/flutter_test.dart';

StudiesCatalog catalog() => StudiesCatalog.fromRows(
  curriculums: [
    {'id': 1, 'name': 'CBC'},
    {'id': 2, 'name': 'KCSE'},
    {'id': 3, 'name': '  '}, // unusable row is skipped
  ],
  grades: [
    {'id': 12, 'curriculum_id': 1, 'name': 'Grade 10', 'sequence_order': 12},
    {'id': 11, 'curriculum_id': 1, 'name': 'Grade 9', 'sequence_order': 11},
    {'id': 18, 'curriculum_id': 2, 'name': 'Form 4', 'sequence_order': 18},
  ],
  subjects: [
    {'id': 4, 'curriculum_id': 1, 'name': 'Integrated Science'},
    {'id': 1, 'curriculum_id': 1, 'name': 'Mathematics'},
    {'id': 15, 'curriculum_id': 2, 'name': 'Physics'},
  ],
);

void main() {
  group('catalog', () {
    test('skips unusable rows and sorts grades by order, subjects by name', () {
      final c = catalog();
      expect(c.curriculums.length, 2);
      expect(c.gradesFor(1).map((g) => g.name).join(','), 'Grade 9,Grade 10');
      expect(
        c.subjectsFor(1).map((s) => s.name).join(','),
        'Integrated Science,Mathematics',
      );
      expect(c.gradesFor(2).length, 1);
      expect(c.isEmpty, isFalse);
      expect(const StudiesCatalog().isEmpty, isTrue);
    });

    test('friendly labels for known curricula, plain name otherwise', () {
      expect(
        const CurriculumOption(id: 1, name: 'CBC').label,
        'CBC (Competency Based Curriculum)',
      );
      expect(const CurriculumOption(id: 2, name: 'KCSE').label, 'KCSE (8-4-4)');
      expect(const CurriculumOption(id: 9, name: 'IGCSE').label, 'IGCSE');
    });

    test('tolerates numbers sent as strings', () {
      final c = StudiesCatalog.fromRows(
        curriculums: [
          {'id': '5', 'name': 'X'},
        ],
        grades: const [],
        subjects: const [],
      );
      expect(c.curriculums.first.id, 5);
    });
  });

  group('selection', () {
    test('needs a curriculum and a grade to be complete', () {
      expect(const StudiesSelection().isComplete, isFalse);
      expect(const StudiesSelection(curriculumId: 1).isComplete, isFalse);
      expect(
        const StudiesSelection(curriculumId: 1, gradeLevelId: 11).isComplete,
        isTrue,
      );
    });

    test(
      'changing the curriculum clears grade and subjects, same one keeps them',
      () {
        const s = StudiesSelection(
          curriculumId: 1,
          gradeLevelId: 11,
          subjectIds: {1, 4},
        );
        final changed = s.withCurriculum(2);
        expect(changed.curriculumId, 2);
        expect(changed.gradeLevelId, isNull);
        expect(changed.subjectIds.isEmpty, isTrue);
        expect(identical(s.withCurriculum(1), s), isTrue);
      },
    );

    test('toggling subjects adds, removes and stops at the maximum', () {
      var s = const StudiesSelection(curriculumId: 1);
      s = s.toggleSubject(1).toggleSubject(4);
      expect(s.subjectIds.length, 2);
      s = s.toggleSubject(1);
      expect(s.subjectIds.contains(1), isFalse);
      var full = const StudiesSelection(curriculumId: 1);
      for (var i = 1; i <= maxSubjects + 3; i++) {
        full = full.toggleSubject(i);
      }
      expect(full.subjectIds.length, maxSubjects);
    });

    test('sanitized drops a grade or subjects from another curriculum', () {
      final s = const StudiesSelection(
        curriculumId: 1,
        gradeLevelId: 18, // a KCSE grade
        subjectIds: {1, 15}, // 15 is a KCSE subject
      ).sanitized(catalog());
      expect(s.curriculumId, 1);
      expect(s.gradeLevelId, isNull);
      expect(s.subjectIds.length, 1);
      expect(s.subjectIds.contains(1), isTrue);
      // an unknown curriculum clears everything
      expect(
        const StudiesSelection(
          curriculumId: 99,
          gradeLevelId: 11,
        ).sanitized(catalog()).curriculumId,
        isNull,
      );
    });

    test('metadata for sign-up and the profile update', () {
      const s = StudiesSelection(
        curriculumId: 2,
        gradeLevelId: 18,
        subjectIds: {15, 12},
      );
      expect(s.toMetadata(), {
        'curriculum_id': 2,
        'grade_level_id': 18,
        'subject_ids': [12, 15],
      });
      expect(s.toProfileUpdate(), {
        'curriculum_id': 2,
        'grade_level_id': 18,
        'subject_ids': [12, 15],
      });
      // nothing chosen: the keys with no value are left out of the sign-up data
      expect(const StudiesSelection().toMetadata(), {'subject_ids': <int>[]});
      expect(
        const StudiesSelection().toProfileUpdate()['curriculum_id'],
        isNull,
      );
    });
  });
}
