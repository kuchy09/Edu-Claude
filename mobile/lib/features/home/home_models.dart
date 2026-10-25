// Pure Dart models and logic for the home screen. No Flutter or Supabase
// imports, so everything here is unit-testable anywhere.

import 'dart:math' as math;

/// 'YYYY-MM-DD' in the given (local) date, the key format used by the goal history.
String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime _daysAgo(DateTime now, int days) =>
    DateTime(now.year, now.month, now.day - days);

int _int(Object? v) {
  final n = switch (v) {
    num() => v.toInt(),
    String() => int.tryParse(v) ?? 0,
    _ => 0,
  };
  return n < 0 ? 0 : n;
}

String? _str(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

String greetingFor(DateTime now) {
  if (now.hour < 12) return 'Good morning';
  if (now.hour < 17) return 'Good afternoon';
  return 'Good evening';
}

enum GoalType {
  time('minutes', 5, 120, 5, 20),
  pages('pages', 1, 100, 1, 15);

  const GoalType(
    this.unit,
    this.minTarget,
    this.maxTarget,
    this.step,
    this.defaultTarget,
  );
  final String unit;
  final int minTarget;
  final int maxTarget;
  final int step;
  final int defaultTarget;

  static GoalType parse(Object? v) =>
      v == 'pages' ? GoalType.pages : GoalType.time;
}

/// What was read on one day (an entry of the `history` JSON).
class DayRecord {
  const DayRecord({
    this.minutes = 0,
    this.pages = 0,
    this.completed = false,
    this.target = 0,
  });

  factory DayRecord.fromJson(Map<String, dynamic> j) => DayRecord(
    minutes: _int(j['minutes']),
    pages: _int(j['pages']),
    completed: j['completed'] == true,
    target: _int(j['target']),
  );

  final int minutes;
  final int pages;
  final bool completed;
  final int target;

  int valueFor(GoalType type) => type == GoalType.time ? minutes : pages;
}

class WeekDay {
  const WeekDay({
    required this.label,
    required this.value,
    required this.fraction,
    required this.completed,
    required this.isToday,
  });
  final String label;
  final int value;
  final double fraction; // 0..1 of the goal
  final bool completed;
  final bool isToday;
}

/// The student's daily reading goal.
///
/// `current_minutes`/`current_pages` in the database are not stamped with a
/// date, so today's progress is read from `history[today]` and only falls back
/// to them if they were updated today. The streak is validated against dates
/// so a stale value never shows after a missed day.
class ReadingGoal {
  const ReadingGoal({
    this.type = GoalType.time,
    this.target = 20,
    this.currentMinutes = 0,
    this.currentPages = 0,
    this.streak = 0,
    this.lastCompletedDate,
    this.history = const {},
    this.updatedAt,
  });

  factory ReadingGoal.fromRow(Map<String, dynamic>? row) {
    if (row == null) return const ReadingGoal();
    final type = GoalType.parse(row['goal_type']);
    final target = _int(row['target']);
    final history = <String, DayRecord>{};
    final raw = row['history'];
    if (raw is Map) {
      raw.forEach((key, value) {
        if (key is String && value is Map) {
          history[key] = DayRecord.fromJson(Map<String, dynamic>.from(value));
        }
      });
    }
    return ReadingGoal(
      type: type,
      target: target > 0 ? target : type.defaultTarget,
      currentMinutes: _int(row['current_minutes']),
      currentPages: _int(row['current_pages']),
      streak: _int(row['streak']),
      lastCompletedDate: _str(row['last_completed_date']),
      history: history,
      updatedAt: DateTime.tryParse('${row['updated_at'] ?? ''}')?.toLocal(),
    );
  }

  final GoalType type;
  final int target;
  final int currentMinutes;
  final int currentPages;
  final int streak;
  final String? lastCompletedDate;
  final Map<String, DayRecord> history;
  final DateTime? updatedAt;

  int todayValue(DateTime now) {
    final record = history[dateKey(now)];
    if (record != null) return record.valueFor(type);
    final updated = updatedAt;
    if (updated != null && dateKey(updated) == dateKey(now)) {
      return type == GoalType.time ? currentMinutes : currentPages;
    }
    return 0;
  }

  double progress(DateTime now) =>
      target <= 0 ? 0 : (todayValue(now) / target).clamp(0.0, 1.0);

  bool isCompleted(DateTime now) => todayValue(now) >= target;

  int remaining(DateTime now) => math.max(0, target - todayValue(now));

  /// Streak that is still alive: only counts if the goal was last met today or yesterday.
  int effectiveStreak(DateTime now) {
    final today = dateKey(now);
    final yesterday = dateKey(_daysAgo(now, 1));
    final last = lastCompletedDate;
    if (last == today || last == yesterday) return streak;
    if (history[today]?.completed == true) return math.max(streak, 1);
    return 0;
  }

  /// The last seven days, oldest first, ending today.
  List<WeekDay> week(DateTime now) {
    const initials = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return [
      for (var i = 6; i >= 0; i--)
        () {
          final day = _daysAgo(now, i);
          final isToday = i == 0;
          final value = isToday
              ? todayValue(now)
              : (history[dateKey(day)]?.valueFor(type) ?? 0);
          final completed = isToday
              ? isCompleted(now)
              : (history[dateKey(day)]?.completed ?? false);
          return WeekDay(
            label: initials[day.weekday - 1],
            value: value,
            fraction: target <= 0 ? 0.0 : (value / target).clamp(0.0, 1.0),
            completed: completed,
            isToday: isToday,
          );
        }(),
    ];
  }
}

class Profile {
  const Profile({this.fullName, this.educationLevel, this.curriculum});

  factory Profile.fromRow(Map<String, dynamic>? row) => row == null
      ? const Profile()
      : Profile(
          fullName: _str(row['full_name']),
          educationLevel: _str(row['education_level']),
          curriculum: _str(row['curriculum']),
        );

  final String? fullName;
  final String? educationLevel;
  final String? curriculum;

  String? get firstName => fullName?.split(RegExp(r'\s+')).first;
}

class Book {
  const Book({
    required this.id,
    required this.title,
    this.author,
    this.coverImage,
    this.category,
    this.educationLevel,
    this.curriculum,
  });

  /// Returns null if the row has no usable id.
  static Book? tryFromRow(Map<String, dynamic> row) {
    final id = row['id'] == null ? null : '${row['id']}';
    if (id == null || id.isEmpty) return null;
    return Book(
      id: id,
      title: _str(row['title']) ?? 'Untitled book',
      author: _str(row['author']),
      coverImage: _str(row['cover_image']),
      category: _str(row['category']),
      educationLevel: _str(row['education_level']),
      curriculum: _str(row['curriculum']),
    );
  }

  final String id;
  final String title;
  final String? author;
  final String? coverImage;
  final String? category;
  final String? educationLevel;
  final String? curriculum;
}

class ContinueReadingItem {
  const ContinueReadingItem({
    required this.book,
    required this.progress,
    this.currentPage,
    this.totalPages,
    this.lastReadAt,
  });

  final Book book;
  final int progress; // 0..100
  final int? currentPage;
  final int? totalPages;
  final DateTime? lastReadAt;

  double get fraction => progress / 100;

  String get label =>
      (currentPage != null && totalPages != null && totalPages! > 0)
      ? 'Page $currentPage of $totalPages'
      : '$progress% read';
}

/// Joins `reading_progress` rows with their books. Keeps the rows' order,
/// skips books that no longer exist and rows that are finished (>= 100%).
List<ContinueReadingItem> joinContinueReading(
  List<Map<String, dynamic>> progressRows,
  Map<String, Book> booksById,
) {
  final items = <ContinueReadingItem>[];
  for (final row in progressRows) {
    final book = booksById['${row['book_id']}'];
    if (book == null) continue;
    final progress = _int(row['progress']).clamp(0, 100);
    if (progress >= 100) continue;
    final page = _int(row['current_page']);
    final total = _int(row['total_pages']);
    items.add(
      ContinueReadingItem(
        book: book,
        progress: progress,
        currentPage: page > 0 ? page : null,
        totalPages: total > 0 ? total : null,
        lastReadAt: DateTime.tryParse('${row['last_read_at'] ?? ''}')
            ?.toLocal(),
      ),
    );
  }
  return items;
}

class TutorQuota {
  const TutorQuota({required this.used, required this.limit});

  static TutorQuota? tryFromRow(Map<String, dynamic>? row) {
    if (row == null) return null;
    final limit = _int(row['tokens_limit']);
    if (limit <= 0) return null;
    return TutorQuota(used: _int(row['tokens_used']), limit: limit);
  }

  final int used;
  final int limit;

  double get fraction => (used / limit).clamp(0.0, 1.0);
  bool get isOver => used >= limit;
  int get percentUsed => (fraction * 100).round();
}

class HomeData {
  const HomeData({
    required this.profile,
    required this.goal,
    required this.continueReading,
    required this.recommended,
    required this.quota,
    required this.failedSections,
  });

  final Profile profile;
  final ReadingGoal goal;
  final List<ContinueReadingItem> continueReading;
  final List<Book> recommended;
  final TutorQuota? quota;

  /// Names of sections that failed to load (the rest of the screen still works).
  final List<String> failedSections;
}
