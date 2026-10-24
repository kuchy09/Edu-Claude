import 'dart:developer' as developer;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'home_models.dart';

class HomeLoadException implements Exception {
  const HomeLoadException();
  @override
  String toString() => 'Could not load your home screen.';
}

/// Reads everything the home screen shows. Each section loads on its own, so
/// one failing query doesn't blank the whole screen.
class HomeRepository {
  HomeRepository(this._db);

  final SupabaseClient _db;

  static const _bookColumns =
      'id, title, author, cover_image, category, education_level, curriculum';

  Future<HomeData> load({required String userId}) async {
    final failed = <String>[];

    Future<T?> guard<T>(
      String name,
      Future<T> Function() run, {
      bool report = true,
    }) async {
      try {
        return await run();
      } catch (e, st) {
        developer.log(
          'Home section "$name" failed',
          error: e,
          stackTrace: st,
          name: 'eduai.home',
        );
        if (report) failed.add(name);
        return null;
      }
    }

    final profileF = guard('profile', () => _profile(userId));
    final goalF = guard('daily goal', () => _goal(userId));
    final continueF = guard('continue reading', () => _continueReading(userId));
    final quotaF = guard('tutor allowance', _quota, report: false);

    final profile = await profileF;
    final goal = await goalF;
    final continueReading = await continueF;
    final quota = await quotaF;

    final recommended = await guard(
      'recommended books',
      () => _recommended(
        profile,
        exclude: {for (final i in continueReading ?? const []) i.book.id},
      ),
    );

    if (failed.length >= 4) throw const HomeLoadException();

    return HomeData(
      profile: profile ?? const Profile(),
      goal: goal ?? const ReadingGoal(),
      continueReading: continueReading ?? const [],
      recommended: recommended ?? const [],
      quota: quota,
      failedSections: failed,
    );
  }

  Future<void> saveGoal({
    required String userId,
    required GoalType type,
    required int target,
  }) async {
    final clamped = target.clamp(type.minTarget, type.maxTarget);
    // Only these columns are written; the day-by-day history is left untouched.
    await _db.from('user_reading_goals').upsert({
      'user_id': userId,
      'goal_type': type.name,
      'target': clamped,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<Profile> _profile(String userId) async {
    final row = await _db
        .from('profiles')
        .select('full_name, education_level, curriculum')
        .eq('id', userId)
        .maybeSingle();
    return Profile.fromRow(row);
  }

  Future<ReadingGoal> _goal(String userId) async {
    final row = await _db
        .from('user_reading_goals')
        .select()
        .eq('user_id', userId)
        .maybeSingle();
    return ReadingGoal.fromRow(row);
  }

  Future<List<ContinueReadingItem>> _continueReading(String userId) async {
    final progress = await _db
        .from('reading_progress')
        .select('book_id, progress, current_page, total_pages, last_read_at')
        .eq('user_id', userId)
        .lt('progress', 100)
        .order('last_read_at', ascending: false)
        .limit(10);
    if (progress.isEmpty) return const [];

    final ids = [for (final r in progress) '${r['book_id']}'];
    final bookRows = await _db
        .from('books')
        .select(_bookColumns)
        .inFilter('id', ids);
    final books = <String, Book>{
      for (final row in bookRows)
        if (Book.tryFromRow(row) case final book?) book.id: book,
    };
    return joinContinueReading(progress, books);
  }

  Future<List<Book>> _recommended(
    Profile? profile, {
    required Set<String> exclude,
  }) async {
    // Strip characters that have meaning in a filter pattern.
    final curriculum = profile?.curriculum
        ?.replaceAll(RegExp(r'[%_\\,()*]'), ' ')
        .trim();

    List<Map<String, dynamic>> rows = const [];
    if (curriculum != null && curriculum.isNotEmpty) {
      rows = await _db
          .from('books')
          .select(_bookColumns)
          .ilike('curriculum', '%$curriculum%')
          .order('created_at', ascending: false)
          .limit(14);
    }
    if (rows.isEmpty) {
      rows = await _db
          .from('books')
          .select(_bookColumns)
          .order('created_at', ascending: false)
          .limit(14);
    }
    return [
      for (final row in rows)
        if (Book.tryFromRow(row) case final book?
            when !exclude.contains(book.id))
          book,
    ].take(10).toList();
  }

  Future<TutorQuota?> _quota() async {
    final result = await _db.rpc('my_tutor_quota');
    if (result is List && result.isNotEmpty && result.first is Map) {
      return TutorQuota.tryFromRow(
        Map<String, dynamic>.from(result.first as Map),
      );
    }
    return null;
  }
}
