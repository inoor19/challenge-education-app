import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/api_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';
import '../providers/package_provider.dart';

class PackagesScreen extends ConsumerStatefulWidget {
  final int? initialSubjectId;
  final String? initialSubjectName;

  const PackagesScreen({
    super.key,
    this.initialSubjectId,
    this.initialSubjectName,
  });

  @override
  ConsumerState<PackagesScreen> createState() => _PackagesScreenState();
}

class _PackagesScreenState extends ConsumerState<PackagesScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(packageProvider.notifier).loadPackages());
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(packageProvider);

    ref.listen(packageProvider, (prev, next) {
      final message = next.error ?? next.successMessage;
      if (message != null && message != (prev?.error ?? prev?.successMessage)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor:
                next.error == null ? AppTheme.success : AppTheme.danger,
          ),
        );
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('شراء حزم الأسئلة'),
        actions: [
          IconButton(
            onPressed: state.isPurchasing
                ? null
                : () => ref.read(packageProvider.notifier).restore(),
            icon: const Icon(Icons.restore_rounded),
            tooltip: 'استعادة المشتريات',
          ),
          IconButton(
            onPressed: state.isLoading
                ? null
                : () => ref.read(packageProvider.notifier).loadPackages(),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'تحديث',
          ),
        ],
      ),
      body: state.isLoading
          ? const _LoadingPackages()
          : state.packages.isEmpty
              ? const _EmptyPackages()
              : _PackageSubjectTabs(
                  packages: state.packages,
                  initialSubjectId: widget.initialSubjectId,
                  initialSubjectName: widget.initialSubjectName,
                  onDetails: _showPackageDetails,
                ),
    );
  }

  void _showPackageDetails(QuestionPackage package) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Consumer(
          builder: (context, ref, _) {
            final state = ref.watch(packageProvider);
            final freshPackage = state.packages.firstWhere(
              (item) => item.id == package.id,
              orElse: () => package,
            );
            final store = ref.read(iapServiceProvider).store;

            return Directionality(
              textDirection: TextDirection.rtl,
              child: _PackageDetailsSheet(
                package: freshPackage,
                isPurchasing: state.isPurchasing,
                storePrice: state.storePriceFor(freshPackage, store),
                onBuy: () =>
                    ref.read(packageProvider.notifier).buy(freshPackage),
              ),
            );
          },
        );
      },
    );
  }
}

class _PackageSubjectTabs extends StatefulWidget {
  final List<QuestionPackage> packages;
  final int? initialSubjectId;
  final String? initialSubjectName;
  final ValueChanged<QuestionPackage> onDetails;

  const _PackageSubjectTabs({
    required this.packages,
    this.initialSubjectId,
    this.initialSubjectName,
    required this.onDetails,
  });

  @override
  State<_PackageSubjectTabs> createState() => _PackageSubjectTabsState();
}

class _PackageSubjectTabsState extends State<_PackageSubjectTabs> {
  final Map<String, String> _selectedSubjectKeysByGrade = {};
  String? _selectedGradeKey;

  @override
  Widget build(BuildContext context) {
    final groups = _groupPackagesByGrade(widget.packages);
    if (groups.isEmpty) {
      return const _EmptyPackages();
    }

    final selectedGrade = groups.firstWhere(
      (group) => group.key == _selectedGradeKey,
      orElse: () => groups[_initialGradeIndex(
        groups,
        subjectId: widget.initialSubjectId,
        subjectName: widget.initialSubjectName,
      )],
    );

    return Column(
      children: [
        _GradeSelectorBar(
          groups: groups,
          selectedKey: selectedGrade.key,
          onSelected: (key) => setState(() => _selectedGradeKey = key),
        ),
        Expanded(
          child: _GradePackagesList(
            key: ValueKey('package-grade-${selectedGrade.key}'),
            group: selectedGrade,
            selectedSubjectKey: _selectedSubjectKey(selectedGrade),
            onSubjectSelected: (subjectKey) {
              setState(() {
                _selectedSubjectKeysByGrade[selectedGrade.key] = subjectKey;
              });
            },
            onDetails: widget.onDetails,
          ),
        ),
      ],
    );
  }

  String? _selectedSubjectKey(_PackageGradeGroup group) {
    if (group.subjects.isEmpty) return null;

    final selectedKey = _selectedSubjectKeysByGrade[group.key];
    if (selectedKey != null &&
        group.subjects.any((subject) => subject.key == selectedKey)) {
      return selectedKey;
    }

    final initialKey = _initialSubjectKey(
      group,
      subjectId: widget.initialSubjectId,
      subjectName: widget.initialSubjectName,
    );
    return initialKey ?? group.subjects.first.key;
  }
}

/// Numbered, colour-coded grade buttons (1, 2, 3 …) across the top.
class _GradeSelectorBar extends StatelessWidget {
  final List<_PackageGradeGroup> groups;
  final String selectedKey;
  final ValueChanged<String> onSelected;

  const _GradeSelectorBar({
    required this.groups,
    required this.selectedKey,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            for (var index = 0; index < groups.length; index++)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: _GradeButton(
                  key: ValueKey('package-grade-button-${groups[index].key}'),
                  number: _gradeNumber(groups[index], index),
                  label: groups[index].label,
                  color: _gradeColors[index % _gradeColors.length],
                  isSelected: groups[index].key == selectedKey,
                  onTap: () => onSelected(groups[index].key),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const _gradeColors = [
  Color(0xFF3B7DD8),
  Color(0xFF3FA36B),
  Color(0xFFE2B33C),
  Color(0xFFE8833A),
  Color(0xFF7E57C2),
  Color(0xFFD84D7A),
  Color(0xFF2BA6A0),
  Color(0xFF8D6E63),
];

class _GradeButton extends StatelessWidget {
  final int number;
  final String label;
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  const _GradeButton({
    super.key,
    required this.number,
    required this.label,
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected ? color.withValues(alpha: 0.12) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minWidth: 84),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? color : Colors.transparent,
              width: 2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$number',
                  style: const TextStyle(
                    fontFamily: 'Tajawal',
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'Tajawal',
                  color: AppTheme.textDark,
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w900 : FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GradePackagesList extends StatelessWidget {
  final _PackageGradeGroup group;
  final String? selectedSubjectKey;
  final ValueChanged<String> onSubjectSelected;
  final ValueChanged<QuestionPackage> onDetails;

  const _GradePackagesList({
    super.key,
    required this.group,
    required this.selectedSubjectKey,
    required this.onSubjectSelected,
    required this.onDetails,
  });

  @override
  Widget build(BuildContext context) {
    if (group.subjects.isEmpty) {
      return const _EmptyPackages();
    }

    final selectedSubject = group.subjects.firstWhere(
      (subject) => subject.key == selectedSubjectKey,
      orElse: () => group.subjects.first,
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'اختر المادة - ${group.label}',
              style: const TextStyle(
                fontFamily: 'Tajawal',
                color: AppTheme.textDark,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 10),
            _SubjectIconGrid(
              subjects: group.subjects,
              selectedSubjectKey: selectedSubject.key,
              onSelected: onSubjectSelected,
            ),
            const SizedBox(height: 18),
            for (var index = 0;
                index < selectedSubject.packages.length;
                index++) ...[
              if (index > 0) const SizedBox(height: 14),
              _PackageCard(
                package: selectedSubject.packages[index],
                index: index,
                onDetails: () => onDetails(selectedSubject.packages[index]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Subjects as large icon tiles, like the owners' mockup.
class _SubjectIconGrid extends StatelessWidget {
  final List<_PackageSubjectGroup> subjects;
  final String selectedSubjectKey;
  final ValueChanged<String> onSelected;

  const _SubjectIconGrid({
    required this.subjects,
    required this.selectedSubjectKey,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 760
            ? 4
            : constraints.maxWidth > 480
                ? 3
                : 2;
        const spacing = 10.0;
        final width =
            (constraints.maxWidth - (columns - 1) * spacing) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var index = 0; index < subjects.length; index++)
              SizedBox(
                width: width,
                child: _SubjectTile(
                  key: ValueKey('package-subject-${subjects[index].key}'),
                  subject: subjects[index],
                  color: AppTheme.iconAccent(index + 2),
                  isSelected: subjects[index].key == selectedSubjectKey,
                  onTap: () => onSelected(subjects[index].key),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SubjectTile extends StatelessWidget {
  final _PackageSubjectGroup subject;
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  const _SubjectTile({
    super.key,
    required this.subject,
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected ? color.withValues(alpha: 0.14) : AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? color : AppTheme.border,
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIconBadge(
                icon: _subjectIcon(subject.subjectName),
                color: color,
                size: 52,
                iconSize: 30,
                filled: isSelected,
              ),
              const SizedBox(height: 8),
              Text(
                subject.subjectName,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Tajawal',
                  color: AppTheme.textDark,
                  fontWeight: isSelected ? FontWeight.w900 : FontWeight.w800,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${subject.packages.length} حزمة',
                style: const TextStyle(
                  fontFamily: 'Tajawal',
                  color: AppTheme.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadingPackages extends StatelessWidget {
  const _LoadingPackages();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: CircularProgressIndicator(color: AppTheme.primary),
    );
  }
}

class _PackageCard extends ConsumerWidget {
  final QuestionPackage package;
  final int index;
  final VoidCallback onDetails;

  const _PackageCard({
    required this.package,
    required this.index,
    required this.onDetails,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(packageProvider);
    final store = ref.read(iapServiceProvider).store;
    final storePrice = state.storePriceFor(package, store);
    final owned = package.isOwned || package.isFree;
    final color = owned ? AppTheme.success : AppTheme.iconAccent(index + 3);
    final subjectName = package.subject?.name ?? package.title;

    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onDetails,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.24)),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.10),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          package.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Tajawal',
                            color: AppTheme.textDark,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            height: 1.3,
                          ),
                        ),
                        if (package.description?.isNotEmpty == true) ...[
                          const SizedBox(height: 4),
                          Text(
                            package.description!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Tajawal',
                              color: AppTheme.textMuted,
                              fontWeight: FontWeight.w600,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  _StatusBadge(package: package),
                ],
              ),
              const SizedBox(height: 14),
              // Banner: big subject icon + name, like the mockup's artwork.
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    AppIconBadge(
                      icon: _subjectIcon(subjectName),
                      color: color,
                      size: 64,
                      iconSize: 36,
                      filled: true,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        subjectName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Tajawal',
                          color: AppTheme.textDark,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (package.isFree)
                      const StatusBadge(
                        label: 'مجاني للتجربة',
                        color: AppTheme.success,
                        icon: Icons.card_giftcard_rounded,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _InfoPill(
                    icon: Icons.quiz_rounded,
                    label: '${package.questionsCount} سؤال',
                    color: color,
                  ),
                  if (package.lessons.isNotEmpty)
                    _InfoPill(
                      icon: Icons.article_rounded,
                      label: '${package.lessons.length} درس',
                      color: color,
                    ),
                  if (package.chapters.isNotEmpty)
                    _InfoPill(
                      icon: Icons.view_module_rounded,
                      label: '${package.chapters.length} فصل',
                      color: color,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final buyButton = owned
                      ? OutlinedButton.icon(
                          onPressed: null,
                          icon: const Icon(Icons.check_circle_rounded),
                          label: Text(package.isFree
                              ? 'متاحة مجاناً'
                              : 'متاحة في حسابك'),
                        )
                      : ElevatedButton.icon(
                          onPressed: state.isPurchasing
                              ? null
                              : () => ref
                                  .read(packageProvider.notifier)
                                  .buy(package),
                          icon: const Icon(Icons.add_shopping_cart_rounded),
                          label: Text(
                            'شراء الحزمة ${_priceLabel(package, storePrice: storePrice)}',
                          ),
                        );
                  final detailsButton = OutlinedButton.icon(
                    onPressed: onDetails,
                    icon: const Icon(Icons.visibility_rounded, size: 18),
                    label: const Text('استعراض التفاصيل'),
                  );

                  if (constraints.maxWidth < 420) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        buyButton,
                        const SizedBox(height: 8),
                        detailsButton,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: buyButton),
                      const SizedBox(width: 10),
                      Expanded(child: detailsButton),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PackageDetailsSheet extends StatelessWidget {
  final QuestionPackage package;
  final bool isPurchasing;
  final String? storePrice;
  final VoidCallback onBuy;

  const _PackageDetailsSheet({
    required this.package,
    required this.isPurchasing,
    required this.onBuy,
    this.storePrice,
  });

  @override
  Widget build(BuildContext context) {
    final owned = package.isOwned || package.isFree;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      decoration: const BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: AppTheme.border,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                20 + MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppTheme.primary.withValues(alpha: 0.24),
                          ),
                        ),
                        child: const Icon(
                          Icons.inventory_2_rounded,
                          color: AppTheme.primary,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              package.title,
                              style: const TextStyle(
                                fontFamily: 'Tajawal',
                                color: AppTheme.textDark,
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _StatusBadge(package: package),
                                _InfoPill(
                                  icon: Icons.quiz_rounded,
                                  label: '${package.questionsCount} سؤال',
                                  color: AppTheme.cardTeal,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (package.description?.isNotEmpty == true) ...[
                    const SizedBox(height: 18),
                    _DetailPanel(
                      title: 'وصف الحزمة',
                      child: Text(
                        package.description!,
                        style: const TextStyle(
                          fontFamily: 'Tajawal',
                          color: AppTheme.textDark,
                          height: 1.6,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _DetailPanel(
                    title: 'تفاصيل المحتوى',
                    child: Column(
                      children: [
                        _DetailRow(
                          icon: Icons.school_rounded,
                          label: 'الصف',
                          value: package.grade?.name ?? 'غير محدد',
                          color: AppTheme.cardGold,
                        ),
                        _DetailRow(
                          icon: Icons.menu_book_rounded,
                          label: 'المادة',
                          value: package.subject?.name ?? 'غير محدد',
                          color: AppTheme.cardTeal,
                        ),
                        _DetailRow(
                          icon: Icons.view_module_rounded,
                          label: 'الفصول',
                          value: _chapterNames(package),
                          color: AppTheme.cardClay,
                        ),
                        _DetailRow(
                          icon: Icons.article_rounded,
                          label: 'الدروس',
                          value: _lessonNames(package),
                          color: AppTheme.cardOlive,
                          showDivider: false,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _DetailPanel(
                    title: 'الشراء',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.payments_rounded,
                              color: AppTheme.primary,
                              size: 22,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _priceLabel(package, storePrice: storePrice),
                                style: const TextStyle(
                                  fontFamily: 'Tajawal',
                                  color: AppTheme.textDark,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (owned)
                          OutlinedButton.icon(
                            onPressed: null,
                            icon: const Icon(Icons.check_circle_rounded),
                            label: Text(package.isFree
                                ? 'الحزمة مجانية ومتاحة'
                                : 'الحزمة مشتراة ومتاحة'),
                          )
                        else
                          ElevatedButton.icon(
                            onPressed: isPurchasing ? null : onBuy,
                            icon: isPurchasing
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.shopping_bag_rounded),
                            label: Text(isPurchasing
                                ? 'جارٍ إتمام الشراء'
                                : 'شراء الحزمة'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailPanel extends StatelessWidget {
  final String title;
  final Widget child;

  const _DetailPanel({
    required this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'Tajawal',
              color: AppTheme.textDark,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final bool showDivider;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppTheme.iconSurface(color),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.iconBorder(color)),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontFamily: 'Tajawal',
                      color: AppTheme.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: const TextStyle(
                      fontFamily: 'Tajawal',
                      color: AppTheme.textDark,
                      fontWeight: FontWeight.w800,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (showDivider)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppTheme.border),
          ),
      ],
    );
  }
}

class _InfoPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _InfoPill({
    required this.icon,
    required this.label,
    this.color = AppTheme.primary,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Tajawal',
              color: AppTheme.textDark,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final QuestionPackage package;
  const _StatusBadge({required this.package});

  @override
  Widget build(BuildContext context) {
    final label = package.isFree
        ? 'مجانية'
        : package.isOwned
            ? 'مشتراة'
            : 'مقفلة';
    final color = package.isFree || package.isOwned
        ? AppTheme.success
        : AppTheme.secondary;

    return StatusBadge(
      label: label,
      color: color,
      icon: package.isFree || package.isOwned
          ? Icons.check_circle_rounded
          : Icons.lock_rounded,
    );
  }
}

class _EmptyPackages extends StatelessWidget {
  const _EmptyPackages();

  @override
  Widget build(BuildContext context) {
    return const AppStateView(
      icon: Icons.inventory_2_rounded,
      title: 'لا توجد حزم متاحة حالياً',
      message: 'ستظهر هنا حزم الأسئلة عند توفرها لهذا الحساب.',
    );
  }
}

class _PackageGradeGroup {
  final String key;
  final int? gradeId;
  final String gradeName;
  final int sortOrder;
  final List<_PackageSubjectGroup> subjects;

  const _PackageGradeGroup({
    required this.key,
    required this.gradeId,
    required this.gradeName,
    required this.sortOrder,
    required this.subjects,
  });

  String get label => gradeName;
}

class _PackageSubjectGroup {
  final String key;
  final int? subjectId;
  final String subjectName;
  final List<QuestionPackage> packages;

  const _PackageSubjectGroup({
    required this.key,
    required this.subjectId,
    required this.subjectName,
    required this.packages,
  });
}

class _MutablePackageGradeGroup {
  final String key;
  Grade? grade;
  String gradeName;
  int sortOrder;
  final Map<String, Subject?> subjectsByKey = {};
  final Map<String, List<QuestionPackage>> packagesBySubjectKey = {};

  _MutablePackageGradeGroup({
    required this.key,
    required this.grade,
    required this.gradeName,
    required this.sortOrder,
  });
}

List<_PackageGradeGroup> _groupPackagesByGrade(
  List<QuestionPackage> packages,
) {
  final grouped = <String, _MutablePackageGradeGroup>{};

  for (final package in packages) {
    final gradeKey = _gradeKey(package);
    final subjectKey = _subjectKey(package);

    final gradeGroup = grouped.putIfAbsent(
      gradeKey,
      () => _MutablePackageGradeGroup(
        key: gradeKey,
        grade: package.grade,
        gradeName: _gradeName(package),
        sortOrder: package.grade?.sortOrder ?? 9999,
      ),
    );

    if (gradeGroup.grade == null && package.grade != null) {
      gradeGroup.grade = package.grade;
      gradeGroup.gradeName = _gradeName(package);
      gradeGroup.sortOrder = package.grade!.sortOrder;
    }

    gradeGroup.subjectsByKey.putIfAbsent(subjectKey, () => package.subject);
    gradeGroup.packagesBySubjectKey
        .putIfAbsent(subjectKey, () => [])
        .add(package);
  }

  final groups = grouped.values.map(
    (entry) {
      final subjects = entry.packagesBySubjectKey.entries.map(
        (subjectEntry) {
          final subject = entry.subjectsByKey[subjectEntry.key];
          final subjectName = subject?.name.trim();

          return _PackageSubjectGroup(
            key: subjectEntry.key,
            subjectId: subject?.id,
            subjectName: subjectName == null || subjectName.isEmpty
                ? 'مواد غير محددة'
                : subjectName,
            packages: subjectEntry.value,
          );
        },
      ).toList();

      subjects.sort((a, b) => a.subjectName.compareTo(b.subjectName));

      return _PackageGradeGroup(
        key: entry.key,
        gradeId: entry.grade?.id,
        gradeName: entry.gradeName,
        sortOrder: entry.sortOrder,
        subjects: subjects,
      );
    },
  ).toList();

  groups.sort((a, b) {
    final orderComparison = a.sortOrder.compareTo(b.sortOrder);
    if (orderComparison != 0) return orderComparison;
    return a.label.compareTo(b.label);
  });
  return groups;
}

int _initialGradeIndex(
  List<_PackageGradeGroup> groups, {
  int? subjectId,
  String? subjectName,
}) {
  if (subjectId != null) {
    final index = groups.indexWhere(
      (group) =>
          group.subjects.any((subject) => subject.subjectId == subjectId),
    );
    if (index != -1) return index;
  }

  final normalizedName = subjectName?.trim();
  if (normalizedName != null && normalizedName.isNotEmpty) {
    final index = groups.indexWhere(
      (group) => group.subjects.any(
        (subject) => subject.subjectName.trim() == normalizedName,
      ),
    );
    if (index != -1) return index;
  }

  return 0;
}

String? _initialSubjectKey(
  _PackageGradeGroup group, {
  int? subjectId,
  String? subjectName,
}) {
  if (subjectId != null) {
    final index =
        group.subjects.indexWhere((subject) => subject.subjectId == subjectId);
    if (index != -1) return group.subjects[index].key;
  }

  final normalizedName = subjectName?.trim();
  if (normalizedName != null && normalizedName.isNotEmpty) {
    final index = group.subjects.indexWhere(
      (subject) => subject.subjectName.trim() == normalizedName,
    );
    if (index != -1) return group.subjects[index].key;
  }

  return null;
}

String _gradeKey(QuestionPackage package) {
  final grade = package.grade;
  if (grade != null) return 'grade:${grade.id}';

  final subject = package.subject;
  if (subject != null) return 'grade:${subject.gradeId}';

  return 'grade:unknown';
}

String _gradeName(QuestionPackage package) {
  final gradeName = package.grade?.name.trim();
  if (gradeName != null && gradeName.isNotEmpty) return gradeName;
  return 'صف غير محدد';
}

String _subjectKey(QuestionPackage package) {
  final subject = package.subject;
  if (subject != null) return 'subject:${subject.id}';
  return 'subject:unknown';
}

const _arabicOrdinals = {
  'الأول': 1,
  'الاول': 1,
  'الثاني': 2,
  'الثالث': 3,
  'الرابع': 4,
  'الخامس': 5,
  'السادس': 6,
  'السابع': 7,
  'الثامن': 8,
  'التاسع': 9,
  'العاشر': 10,
  'الحادي عشر': 11,
  'الثاني عشر': 12,
};

/// The number shown on a grade button: read from the grade's name
/// ("الصف الثالث" → 3) so it matches the real grade even when the teacher
/// only has packages for some grades; falls back to the list position.
int _gradeNumber(_PackageGradeGroup group, int index) {
  final name = group.gradeName;
  final digits = RegExp(r'\d+').firstMatch(name);
  if (digits != null) return int.parse(digits.group(0)!);

  // Check two-word ordinals (الحادي عشر) before single words (الحادي/الثاني).
  final ordinals = _arabicOrdinals.entries.toList()
    ..sort((a, b) => b.key.length.compareTo(a.key.length));
  for (final entry in ordinals) {
    if (name.contains(entry.key)) return entry.value;
  }
  return index + 1;
}

IconData _subjectIcon(String subjectName) {
  final name = subjectName.trim();
  bool has(List<String> words) => words.any(name.contains);

  if (has(['علوم', 'فيزياء', 'كيمياء', 'أحياء'])) return Icons.science_rounded;
  if (has(['رياضيات', 'حساب'])) return Icons.calculate_rounded;
  if (has(['لغتي', 'عربي', 'لغة عربية', 'قراءة'])) {
    return Icons.auto_stories_rounded;
  }
  if (has(['إنجليزي', 'انجليزي', 'English'])) return Icons.translate_rounded;
  if (has(['إسلامية', 'اسلامية', 'قرآن', 'توحيد', 'فقه', 'حديث', 'تجويد'])) {
    return Icons.mosque_rounded;
  }
  if (has(['اجتماعية', 'اجتماعيات', 'وطنية', 'تاريخ', 'جغرافيا'])) {
    return Icons.public_rounded;
  }
  if (has(['حياتية', 'أسرية', 'اسرية'])) return Icons.family_restroom_rounded;
  if (has(['فنية', 'فن', 'رسم'])) return Icons.palette_rounded;
  if (has(['رقمية', 'حاسب', 'تقنية', 'حاسوب'])) return Icons.computer_rounded;
  if (has(['بدنية', 'رياضة'])) return Icons.sports_soccer_rounded;
  return Icons.menu_book_rounded;
}

String _chapterNames(QuestionPackage package) {
  if (package.chapters.isEmpty) return 'غير محدد';
  return package.chapters.map((chapter) => chapter.name).join('، ');
}

String _lessonNames(QuestionPackage package) {
  if (package.lessons.isEmpty) return 'غير محدد';
  return package.lessons.map((lesson) => lesson.name).join('، ');
}

String _priceLabel(QuestionPackage package, {String? storePrice}) {
  if (package.isFree) return 'مجانية';
  // Prefer the store's own localized price (what will actually be charged)
  // over our database's price field, which is for internal reporting and
  // can drift from what App Store Connect / Play Console actually charge.
  if (storePrice != null && storePrice.isNotEmpty) return storePrice;
  if (package.price == null || package.price!.isEmpty) return 'السعر غير محدد';
  return '${package.price} ر.س';
}
