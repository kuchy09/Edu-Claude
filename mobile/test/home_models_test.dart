import 'package:eduai/features/home/home_models.dart';
import 'package:flutter_test/flutter_test.dart';

// Saturday 24 Oct 2026, morning (local time).
final now = DateTime(2026, 10, 24, 9, 30);

Map<String, dynamic> goalRow({
  String type = 'time',
  int target = 20,
  int minutes = 0,
  int pages = 0,
  int streak = 0,
  String? last,
  Map<String, dynamic>? history,
  String? updatedAt,
}) => {
  'goal_type': type,
  'target': target,
  'current_minutes': minutes,
  'current_pages': pages,
  'streak': streak,
  'last_completed_date': last,
  'history': history ?? <String, dynamic>{},
  'updated_at': updatedAt,
};

void main() {
  group('dates and greeting', () {
    test('dateKey pads and greeting follows the hour', () {
      expect(dateKey(DateTime(2026, 3, 5)), '2026-03-05');
      expect(greetingFor(DateTime(2026, 1, 1, 6)), 'Good morning');
      expect(greetingFor(DateTime(2026, 1, 1, 12)), 'Good afternoon');
      expect(greetingFor(DateTime(2026, 1, 1, 17)), 'Good evening');
    });
  });

  group('ReadingGoal parsing', () {
    test('missing row gives sensible defaults (no fake data)', () {
      final g = ReadingGoal.fromRow(null);
      expect(g.target, 20);
      expect(g.todayValue(now), 0);
      expect(g.effectiveStreak(now), 0);
      expect(g.isCompleted(now), isFalse);
    });

    test('bad values are repaired', () {
      final g = ReadingGoal.fromRow(
        goalRow(target: 0, minutes: -5, streak: -1),
      );
      expect(g.target, 20);
      expect(g.currentMinutes, 0);
      expect(g.streak, 0);
      final pages = ReadingGoal.fromRow(goalRow(type: 'pages', target: 0));
      expect(pages.target, 15);
    });

    test(
      'history accepts doubles and numeric strings, ignores junk entries',
      () {
        final g = ReadingGoal.fromRow(
          goalRow(
            history: {
              '2026-10-23': {'minutes': 25.0, 'pages': '12', 'completed': true},
              '2026-10-22': 'nonsense',
            },
          ),
        );
        expect(g.history.length, 1);
        expect(g.history['2026-10-23']!.minutes, 25);
        expect(g.history['2026-10-23']!.pages, 12);
      },
    );
  });

  group('today progress', () {
    test('uses history for today, not the undated current_minutes', () {
      final g = ReadingGoal.fromRow(
        goalRow(
          minutes: 18, // stale value from an earlier day
          history: {
            '2026-10-24': {'minutes': 5, 'completed': false},
          },
        ),
      );
      expect(g.todayValue(now), 5);
      expect(g.remaining(now), 15);
      expect(g.progress(now), closeTo(0.25, 0.0001));
    });

    test('falls back to current_* only if updated today', () {
      final fresh = ReadingGoal.fromRow(
        goalRow(
          minutes: 12,
          updatedAt: DateTime(2026, 10, 24, 8).toUtc().toIso8601String(),
        ),
      );
      expect(fresh.todayValue(now), 12);
      final stale = ReadingGoal.fromRow(
        goalRow(
          minutes: 12,
          updatedAt: DateTime(2026, 10, 23, 20).toUtc().toIso8601String(),
        ),
      );
      expect(stale.todayValue(now), 0);
    });

    test('progress is capped at 100% and completion is detected', () {
      final g = ReadingGoal.fromRow(
        goalRow(
          target: 20,
          history: {
            '2026-10-24': {'minutes': 45, 'completed': true},
          },
        ),
      );
      expect(g.progress(now), 1.0);
      expect(g.isCompleted(now), isTrue);
      expect(g.remaining(now), 0);
    });

    test('pages goal reads pages', () {
      final g = ReadingGoal.fromRow(
        goalRow(
          type: 'pages',
          target: 10,
          history: {
            '2026-10-24': {'minutes': 30, 'pages': 4},
          },
        ),
      );
      expect(g.todayValue(now), 4);
    });
  });

  group('streak', () {
    test('alive if last met today or yesterday', () {
      expect(
        ReadingGoal.fromRow(goalRow(streak: 6, last: '2026-10-24'))
            .effectiveStreak(now),
        6,
      );
      expect(
        ReadingGoal.fromRow(goalRow(streak: 6, last: '2026-10-23'))
            .effectiveStreak(now),
        6,
      );
    });

    test('a missed day resets the displayed streak', () {
      expect(
        ReadingGoal.fromRow(goalRow(streak: 6, last: '2026-10-22'))
            .effectiveStreak(now),
        0,
      );
      expect(ReadingGoal.fromRow(goalRow(streak: 6)).effectiveStreak(now), 0);
    });

    test(
      'completed today in history counts even if the date was not updated',
      () {
        final g = ReadingGoal.fromRow(
          goalRow(
            streak: 0,
            history: {
              '2026-10-24': {'minutes': 30, 'completed': true},
            },
          ),
        );
        expect(g.effectiveStreak(now), 1);
      },
    );

    test('yesterday works across a month boundary', () {
      final first = DateTime(2026, 3, 1, 10);
      expect(
        ReadingGoal.fromRow(goalRow(streak: 4, last: '2026-02-28'))
            .effectiveStreak(first),
        4,
      );
    });
  });

  group('week strip', () {
    test('seven days oldest first, ending today, with weekday initials', () {
      final g = ReadingGoal.fromRow(
        goalRow(
          target: 20,
          history: {
            '2026-10-23': {'minutes': 20, 'completed': true},
            '2026-10-22': {'minutes': 10, 'completed': false},
            '2026-10-24': {'minutes': 5},
          },
        ),
      );
      final w = g.week(now);
      expect(w.length, 7);
      expect(w.map((d) => d.label).join(), 'SMTWTFS'); // Sun 18 .. Sat 24
      expect(w.last.isToday, isTrue);
      expect(w.last.value, 5);
      expect(w[5].completed, isTrue); // Fri 23
      expect(w[4].fraction, closeTo(0.5, 0.0001)); // Thu 22
      expect(w.first.value, 0);
    });
  });

  group('continue reading', () {
    final books = {
      'b1': const Book(id: 'b1', title: 'Physics F4'),
      'b2': const Book(id: 'b2', title: 'Maths F3'),
    };

    test('keeps order, skips missing/finished books, clamps progress', () {
      final items = joinContinueReading([
        {
          'book_id': 'b2',
          'progress': 40,
          'current_page': 12,
          'total_pages': 120,
        },
        {'book_id': 'gone', 'progress': 10},
        {'book_id': 'b1', 'progress': 100},
        {'book_id': 'b1', 'progress': 150.0},
        {'book_id': 'b1', 'progress': 65},
      ], books);
      expect(items.length, 2);
      expect(items[0].book.id, 'b2');
      expect(items[0].label, 'Page 12 of 120');
      expect(items[1].label, '65% read');
      expect(items[1].fraction, closeTo(0.65, 0.0001));
    });
  });

  group('small models', () {
    test('quota fraction and guard against bad limits', () {
      final q = TutorQuota.tryFromRow({
        'tokens_used': 12500,
        'tokens_limit': 50000,
      })!;
      expect(q.percentUsed, 25);
      expect(q.isOver, isFalse);
      expect(
        TutorQuota.tryFromRow({'tokens_used': 1, 'tokens_limit': 0}),
        isNull,
      );
      expect(TutorQuota.tryFromRow(null), isNull);
      expect(
        TutorQuota.tryFromRow({'tokens_used': 60000, 'tokens_limit': 50000})!
            .fraction,
        1.0,
      );
    });

    test('profile reads the sign-up selection', () {
      final p = Profile.fromRow({
        'full_name': 'Amina Wanjiru',
        'curriculum': 'CBC',
        'education_level': 'Grade 9 (Junior School)',
        'curriculum_id': 1,
        'grade_level_id': 11,
        'subject_ids': [1, 4.0, 'junk'],
      });
      expect(p.hasStudies, isTrue);
      expect(p.curriculumId, 1);
      expect(p.gradeLevelId, 11);
      expect(p.subjectIds.length, 2);
      expect(p.studiesSummary, 'CBC · Grade 9 (Junior School)');
      final none = Profile.fromRow({'full_name': 'X'});
      expect(none.hasStudies, isFalse);
      expect(none.studiesSummary, isNull);
      expect(none.subjectIds.isEmpty, isTrue);
      expect(Profile.fromRow(null).hasStudies, isFalse);
    });

    test('books from the structured catalog and from recommended_books', () {
      final b = Book.tryFromCurriculumRow({
        'id': 'abc',
        'title': 'Top Scholar Maths',
        'publisher': 'KLB',
        'cover_image_url': 'https://x/y.png',
        'category': 'PAST_PAPER',
      })!;
      expect(b.author, 'KLB');
      expect(b.coverImage, 'https://x/y.png');
      expect(b.category, 'Past papers');
      expect(b.cardSubtitle, 'KLB');
      final r = Book.tryFromRecommendedRow({
        'id': 'def',
        'title': 'Physics',
        'publisher': 'JKF',
        'category': 'STUDENT_TEXTBOOK',
        'subject_name': 'Physics',
        'grade_name': 'Grade 10 (Senior School)',
      })!;
      expect(r.subjectName, 'Physics');
      expect(r.gradeName, 'Grade 10 (Senior School)');
      expect(r.cardSubtitle, 'Physics');
      expect(Book.tryFromCurriculumRow({'title': 'No id'}), isNull);
      expect(
        Book.tryFromRecommendedRow({'id': 'x', 'category': 'OTHER'})!.category,
        'OTHER',
      );
    });

    test('profile first name and book parsing', () {
      expect(
        Profile.fromRow({'full_name': '  Amina Wanjiru '}).firstName,
        'Amina',
      );
      expect(Profile.fromRow({'full_name': ''}).firstName, isNull);
      expect(Book.tryFromRow({'title': 'No id'}), isNull);
      expect(Book.tryFromRow({'id': 7, 'title': ' '})!.title, 'Untitled book');
    });
  });
}
