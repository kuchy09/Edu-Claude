import 'package:flutter/material.dart';

import 'studies_models.dart';

/// Choose curriculum, grade and subjects. Used at sign-up and when changing the choice later.
class StudiesPicker extends StatelessWidget {
  const StudiesPicker({
    super.key,
    required this.catalog,
    required this.selection,
    required this.onChanged,
  });

  final StudiesCatalog catalog;
  final StudiesSelection selection;
  final ValueChanged<StudiesSelection> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final curriculumId = selection.curriculumId;
    final grades = curriculumId == null
        ? const <GradeOption>[]
        : catalog.gradesFor(curriculumId);
    final subjects = curriculumId == null
        ? const <SubjectOption>[]
        : catalog.subjectsFor(curriculumId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Curriculum', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in catalog.curriculums)
              ChoiceChip(
                label: Text(c.label),
                selected: c.id == curriculumId,
                onSelected: (_) => onChanged(selection.withCurriculum(c.id)),
              ),
          ],
        ),
        if (curriculumId != null) ...[
          const SizedBox(height: 20),
          Text('Class / grade', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          DropdownMenu<int>(
            // A new curriculum has different grades, so start the menu afresh.
            key: ValueKey('grade-$curriculumId'),
            initialSelection: selection.gradeLevelId,
            expandedInsets: EdgeInsets.zero,
            hintText: 'Choose your class',
            dropdownMenuEntries: [
              for (final g in grades)
                DropdownMenuEntry<int>(value: g.id, label: g.name),
            ],
            onSelected: (id) => onChanged(selection.withGrade(id)),
          ),
          const SizedBox(height: 20),
          Text('Subjects (optional)', style: theme.textTheme.titleSmall),
          const SizedBox(height: 2),
          Text(
            'Pick up to $maxSubjects. Leave empty to see every subject for your class.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in subjects)
                FilterChip(
                  label: Text(s.name),
                  selected: selection.subjectIds.contains(s.id),
                  onSelected: (_) => onChanged(selection.toggleSubject(s.id)),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
