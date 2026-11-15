import 'package:supabase_flutter/supabase_flutter.dart';

import 'studies_models.dart';

class StudiesRepository {
  StudiesRepository(this._db);

  final SupabaseClient _db;

  /// The choices offered at sign-up. These tables are readable without signing in.
  Future<StudiesCatalog> loadCatalog() async {
    final curriculums = await _db
        .from('curriculums')
        .select('id, name')
        .order('id');
    final grades = await _db
        .from('grade_levels')
        .select('id, curriculum_id, name, sequence_order')
        .order('sequence_order');
    final subjects = await _db
        .from('subjects')
        .select('id, curriculum_id, name')
        .order('name');
    return StudiesCatalog.fromRows(
      curriculums: curriculums,
      grades: grades,
      subjects: subjects,
    );
  }

  /// Saves a new choice on the student's own profile. A database trigger drops any
  /// grade or subject that doesn't belong to the chosen curriculum.
  Future<void> saveSelection(String userId, StudiesSelection selection) async {
    await _db
        .from('profiles')
        .update(selection.toProfileUpdate())
        .eq('id', userId);
  }
}
