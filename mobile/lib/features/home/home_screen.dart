import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../studies/studies_models.dart';
import '../studies/studies_picker.dart';
import '../studies/studies_providers.dart';
import 'home_models.dart';
import 'home_providers.dart';

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _dateLabel(DateTime d) =>
    '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final metaName = ref
        .watch(supabaseProvider)
        .auth
        .currentUser
        ?.userMetadata?['full_name'];

    Future<void> refresh() async {
      try {
        ref.invalidate(homeProvider);
        await ref.read(homeProvider.future);
      } catch (_) {
        // The error state is shown by the provider; nothing more to do here.
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sage'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(supabaseProvider).auth.signOut(),
          ),
        ],
      ),
      body: home.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) =>
            _ErrorState(onRetry: () => ref.invalidate(homeProvider)),
        data: (data) => RefreshIndicator(
          onRefresh: refresh,
          child: _HomeContent(
            data: data,
            fallbackName: metaName is String ? metaName.split(' ').first : null,
          ),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 48),
            const SizedBox(height: 12),
            const Text(
              'We couldn\'t load your home screen.\nCheck your internet and try again.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

class _HomeContent extends StatelessWidget {
  const _HomeContent({required this.data, required this.fallbackName});

  final HomeData data;
  final String? fallbackName;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final name = data.profile.firstName ?? fallbackName;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _Header(name: name, now: now, streak: data.goal.effectiveStreak(now)),
        if (data.failedSections.isNotEmpty) ...[
          const SizedBox(height: 12),
          _Notice(
            'Couldn\'t load: ${data.failedSections.join(', ')}. Pull down to try again.',
          ),
        ],
        const SizedBox(height: 16),
        _DailyGoalCard(goal: data.goal, now: now),
        const SizedBox(height: 16),
        _TutorCard(quota: data.quota),
        if (!data.profile.hasStudies) ...[
          const SizedBox(height: 16),
          _StudiesPromptCard(profile: data.profile),
        ],
        const SizedBox(height: 24),
        _Shelf(
          title: 'Continue reading',
          emptyText: 'You haven\'t started a book yet. Pick one below.',
          children: [
            for (final item in data.continueReading)
              _BookCard(
                book: item.book,
                subtitle: item.label,
                progress: item.fraction,
              ),
          ],
        ),
        const SizedBox(height: 24),
        _Shelf(
          title: 'Recommended for you',
          subtitle: data.profile.studiesSummary,
          trailing: data.profile.hasStudies
              ? _ChangeStudiesButton(profile: data.profile)
              : null,
          emptyText: data.profile.hasStudies
              ? 'We don\'t have books for this selection yet. '
                    'Try changing your class or subjects.'
              : 'Choose what you study to see books picked for you.',
          children: [
            for (final book in data.recommended)
              _BookCard(book: book, subtitle: book.cardSubtitle),
          ],
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.name, required this.now, required this.streak});

  final String? name;
  final DateTime now;
  final int streak;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name == null ? greetingFor(now) : '${greetingFor(now)}, $name',
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 2),
              Text(_dateLabel(now), style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
        if (streak > 0)
          Chip(
            avatar: const Icon(Icons.local_fire_department, size: 18),
            label: Text('$streak-day streak'),
          ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text, style: TextStyle(color: scheme.onErrorContainer)),
    );
  }
}

class _DailyGoalCard extends ConsumerWidget {
  const _DailyGoalCard({required this.goal, required this.now});

  final ReadingGoal goal;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final value = goal.todayValue(now);
    final done = goal.isCompleted(now);
    final unit = goal.type.unit;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 84,
                  height: 84,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: goal.progress(now),
                          strokeWidth: 8,
                          backgroundColor: scheme.surfaceContainerHighest,
                        ),
                      ),
                      Text(
                        '${(goal.progress(now) * 100).round()}%',
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Today\'s reading goal',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text('$value / ${goal.target} $unit'),
                      const SizedBox(height: 2),
                      Text(
                        done
                            ? 'Goal reached. Great work!'
                            : '${goal.remaining(now)} $unit to go',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _WeekStrip(days: goal.week(now)),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('Change goal'),
                onPressed: () => _openEditor(context, ref),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openEditor(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _GoalEditor(
        initialType: goal.type,
        initialTarget: goal.target,
        onSave: (type, target) async {
          final user = ref.read(supabaseProvider).auth.currentUser;
          if (user == null) return;
          await ref
              .read(homeRepositoryProvider)
              .saveGoal(userId: user.id, type: type, target: target);
          ref.invalidate(homeProvider);
          if (sheetContext.mounted) Navigator.of(sheetContext).pop();
        },
      ),
    );
  }
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.days});
  final List<WeekDay> days;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const maxBar = 40.0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final d in days)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 22,
                height: 6 + maxBar * d.fraction,
                decoration: BoxDecoration(
                  color: d.completed ? scheme.primary : scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(6),
                  border: d.isToday
                      ? Border.all(color: scheme.primary, width: 1.5)
                      : null,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                d.label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: d.isToday ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _GoalEditor extends StatefulWidget {
  const _GoalEditor({
    required this.initialType,
    required this.initialTarget,
    required this.onSave,
  });

  final GoalType initialType;
  final int initialTarget;
  final Future<void> Function(GoalType type, int target) onSave;

  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<_GoalEditor> {
  late GoalType _type = widget.initialType;
  late int _target = widget.initialTarget.clamp(
    _type.minTarget,
    _type.maxTarget,
  );
  bool _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.onSave(_type, _target);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn\'t save your goal. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Daily reading goal', style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          SegmentedButton<GoalType>(
            segments: const [
              ButtonSegment(value: GoalType.time, label: Text('Minutes')),
              ButtonSegment(value: GoalType.pages, label: Text('Pages')),
            ],
            selected: {_type},
            onSelectionChanged: (selection) => setState(() {
              _type = selection.first;
              _target = _type.defaultTarget;
            }),
          ),
          const SizedBox(height: 16),
          Text(
            '$_target ${_type.unit} a day',
            style: theme.textTheme.titleMedium,
          ),
          Slider(
            value: _target.toDouble(),
            min: _type.minTarget.toDouble(),
            max: _type.maxTarget.toDouble(),
            divisions: (_type.maxTarget - _type.minTarget) ~/ _type.step,
            label: '$_target',
            onChanged: (v) => setState(() => _target = v.round()),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save goal'),
            ),
          ),
        ],
      ),
    );
  }
}

class _TutorCard extends StatelessWidget {
  const _TutorCard({required this.quota});
  final TutorQuota? quota;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = quota;
    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Stuck on something?', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text('Ask Sage about any KCSE or CBC topic.'),
            if (q != null) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: q.fraction),
              const SizedBox(height: 4),
              Text(
                q.isOver
                    ? 'You\'ve used this month\'s tutor allowance.'
                    : '${q.percentUsed}% of this month\'s tutor allowance used',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Ask Sage'),
              onPressed: () => context.go('/tutor'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({
    required this.title,
    required this.emptyText,
    required this.children,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final String emptyText;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
            if (trailing != null) trailing!,
          ],
        ),
        if (subtitle != null) Text(subtitle!, style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        if (children.isEmpty)
          Text(emptyText, style: theme.textTheme.bodyMedium)
        else
          SizedBox(
            height: 232,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: children.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) => children[i],
            ),
          ),
      ],
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({required this.book, this.subtitle, this.progress});

  final Book book;
  final String? subtitle;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 132,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('The reader is coming soon.')),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 3 / 4,
              child: _BookCover(book: book),
            ),
            const SizedBox(height: 6),
            Text(
              book.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge,
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            if (progress != null) ...[
              const SizedBox(height: 4),
              LinearProgressIndicator(value: progress),
            ],
          ],
        ),
      ),
    );
  }
}

class _BookCover extends StatelessWidget {
  const _BookCover({required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      color: scheme.primaryContainer,
      alignment: Alignment.center,
      child: Text(
        book.title.characters.first.toUpperCase(),
        style: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.bold,
          color: scheme.onPrimaryContainer,
        ),
      ),
    );
    final url = book.coverImage;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: url == null
          ? placeholder
          : Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => placeholder,
              loadingBuilder: (_, child, loading) =>
                  loading == null ? child : placeholder,
            ),
    );
  }
}

/// Shown until the student has chosen what they study.
class _StudiesPromptCard extends ConsumerWidget {
  const _StudiesPromptCard({required this.profile});
  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('What do you study?', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text(
              'Choose your curriculum, class and subjects and we\'ll show books that fit.',
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => showStudiesEditor(context, ref, profile),
              child: const Text('Choose'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChangeStudiesButton extends ConsumerWidget {
  const _ChangeStudiesButton({required this.profile});
  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TextButton(
      onPressed: () => showStudiesEditor(context, ref, profile),
      child: const Text('Change'),
    );
  }
}

/// Lets the student change the curriculum, class and subjects behind their book list.
void showStudiesEditor(BuildContext context, WidgetRef ref, Profile profile) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _StudiesEditor(
      initial: StudiesSelection(
        curriculumId: profile.curriculumId,
        gradeLevelId: profile.gradeLevelId,
        subjectIds: profile.subjectIds.toSet(),
      ),
      onSave: (selection) async {
        final user = ref.read(supabaseProvider).auth.currentUser;
        if (user == null) return;
        await ref
            .read(studiesRepositoryProvider)
            .saveSelection(user.id, selection);
        ref.invalidate(homeProvider);
        if (sheetContext.mounted) Navigator.of(sheetContext).pop();
      },
    ),
  );
}

class _StudiesEditor extends ConsumerStatefulWidget {
  const _StudiesEditor({required this.initial, required this.onSave});

  final StudiesSelection initial;
  final Future<void> Function(StudiesSelection selection) onSave;

  @override
  ConsumerState<_StudiesEditor> createState() => _StudiesEditorState();
}

class _StudiesEditorState extends ConsumerState<_StudiesEditor> {
  late StudiesSelection _selection = widget.initial;
  bool _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.onSave(_selection);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn\'t save your choice. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(studiesCatalogProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: catalog.when(
        loading: () => const SizedBox(
          height: 160,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (_, __) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Couldn\'t load the list. Check your internet.'),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => ref.invalidate(studiesCatalogProvider),
              child: const Text('Try again'),
            ),
          ],
        ),
        data: (data) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'What do you study?',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              StudiesPicker(
                catalog: data,
                selection: _selection,
                onChanged: (s) => setState(() => _selection = s),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving || !_selection.isComplete ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
