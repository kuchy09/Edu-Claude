import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'studies_models.dart';
import 'studies_repository.dart';

final studiesRepositoryProvider = Provider<StudiesRepository>(
  (ref) => StudiesRepository(ref.watch(supabaseProvider)),
);

/// The curricula, grades and subjects to choose from. Invalidate it to retry.
final studiesCatalogProvider = FutureProvider.autoDispose<StudiesCatalog>(
  (ref) => ref.watch(studiesRepositoryProvider).loadCatalog(),
);
