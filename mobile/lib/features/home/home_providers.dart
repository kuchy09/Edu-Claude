import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'home_models.dart';
import 'home_repository.dart';

final homeRepositoryProvider = Provider<HomeRepository>(
  (ref) => HomeRepository(ref.watch(supabaseProvider)),
);

/// Loads the home screen. Re-runs when the signed-in user changes.
final homeProvider = FutureProvider.autoDispose<HomeData>((ref) {
  final user = ref.watch(supabaseProvider).auth.currentUser;
  if (user == null) throw const HomeLoadException();
  return ref.watch(homeRepositoryProvider).load(userId: user.id);
});
