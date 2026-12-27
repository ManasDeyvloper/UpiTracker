import 'package:flutter/material.dart';

import '../models.dart';
import '../sms_parser.dart';
import '../view_options.dart';

const List<int> kCategoryColors = [
  0xFFE57373,
  0xFFFFB74D,
  0xFFFFD54F,
  0xFF81C784,
  0xFF4DD0E1,
  0xFF64B5F6,
  0xFF9575CD,
  0xFFF06292,
  0xFFA1887F,
  0xFF78909C,
];

const int kDefaultThemeSeed = 0xFF2E7D32;

const List<({String name, int seed})> kThemeSeeds = [
  (name: 'Forest', seed: 0xFF2E7D32),
  (name: 'Ocean', seed: 0xFF1565C0),
  (name: 'Indigo', seed: 0xFF3949AB),
  (name: 'Plum', seed: 0xFF6A1B9A),
  (name: 'Sunset', seed: 0xFFD84315),
  (name: 'Rose', seed: 0xFFC2185B),
  (name: 'Teal', seed: 0xFF00838F),
  (name: 'Slate', seed: 0xFF455A64),
];

const List<({String value, String label})> kThemeModes = [
  (value: 'system', label: 'System'),
  (value: 'light', label: 'Light'),
  (value: 'dark', label: 'Dark'),
];

const List<({String id, String name, int color})> kStarterCategories = [
  (id: 'food', name: 'Food & Drinks', color: 0xFFFFB74D),
  (id: 'groceries', name: 'Groceries', color: 0xFF81C784),
  (id: 'transport', name: 'Transport', color: 0xFF64B5F6),
  (id: 'recharge', name: 'Recharge', color: 0xFF4DD0E1),
  (id: 'bills', name: 'Bills & Utilities', color: 0xFF9575CD),
  (id: 'shopping', name: 'Shopping', color: 0xFFF06292),
  (id: 'entertainment', name: 'Entertainment', color: 0xFFE57373),
  (id: 'health', name: 'Health', color: 0xFF4CAF50),
  (id: 'income', name: 'Income & Refunds', color: 0xFF66BB6A),
  (id: 'other', name: 'Other', color: 0xFF78909C),
];

String formatDate(DateTime? dt) {
  if (dt == null) return 'Unknown date';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(dt.year, dt.month, dt.day);
  final time = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  if (day == today) return 'Today, $time';
  final yesterday = today.subtract(const Duration(days: 1));
  if (day == yesterday) return 'Yesterday, $time';
  final months = [
    '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${dt.day} ${months[dt.month]} ${dt.year}, $time';
}

String formatMonth(DateTime dt) {
  final months = [
    '', 'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  return '${months[dt.month]} ${dt.year}';
}

Color amountColor(BuildContext context, String direction) {
  if (direction == 'CREDIT') return Colors.green.shade700;
  return Theme.of(context).colorScheme.error;
}

class TransactionTile extends StatelessWidget {
  final Transaction txn;
  final Category? category;
  final Category? suggestedCategory;
  final VoidCallback onTap;
  final Widget? trailing;

  const TransactionTile({
    super.key,
    required this.txn,
    required this.category,
    required this.suggestedCategory,
    required this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final subtitleParts = <String>[
      formatDate(txn.ts),
      if (txn.bankCode != null) txn.bankCode!,
      if (txn.accountLast4 != null) '••••${txn.accountLast4}',
      if (txn.txnType != 'UNKNOWN') txn.txnType,
    ];
    final badge = category ?? suggestedCategory;
    final suggested = suggestedCategory;
    final cat = category;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: badge != null
              ? Color(badge.colorValue).withOpacity(0.2)
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Icon(
            txn.isDebit ? Icons.arrow_upward : Icons.arrow_downward,
            color: amountColor(context, txn.direction),
          ),
        ),
        title: Text(
          txn.counterparty,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            Text(subtitleParts.join(' · '), style: Theme.of(context).textTheme.bodySmall),
            if (txn.isRecurring)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Chip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('Recurring', style: TextStyle(fontSize: 11)),
                  avatar: const Icon(Icons.repeat, size: 13),
                ),
              ),
            if (category == null && suggested != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.auto_awesome, size: 14),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'Suggested: ${suggested.name}'
                      '${txn.suggestionReason == null ? '' : ' · ${txn.suggestionReason}'}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        trailing: trailing ??
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  SmsParser.formatRupees(txn.amountPaise, signed: true, direction: txn.direction),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: amountColor(context, txn.direction),
                  ),
                ),
                if (cat != null)
                  const SizedBox(height: 4),
                if (cat != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: Color(cat.colorValue).withOpacity(0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(cat.name, style: const TextStyle(fontSize: 11)),
                  ),
              ],
            ),
      ),
    );
  }
}

/// Compact toolbar for sorting and filtering transaction lists.
class SortFilterBar extends StatelessWidget {
  final String sortBy;
  final String accountFilter;
  final String directionFilter;
  final List<String> accountOptions;
  final ValueChanged<String> onSortChanged;
  final ValueChanged<String> onAccountChanged;
  final ValueChanged<String> onDirectionChanged;

  const SortFilterBar({
    super.key,
    required this.sortBy,
    required this.accountFilter,
    required this.directionFilter,
    required this.accountOptions,
    required this.onSortChanged,
    required this.onAccountChanged,
    required this.onDirectionChanged,
  });

  @override
  Widget build(BuildContext context) {
    final hasFilter = accountFilter.isNotEmpty || directionFilter != 'all';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        children: [
          Row(
            children: [
              PopupMenuButton<String>(
                tooltip: 'Sort transactions',
                onSelected: onSortChanged,
                itemBuilder: (_) => [
                  for (final c in ViewOptions.sortChoices)
                    PopupMenuItem<String>(
                      value: c.value,
                      child: Row(
                        children: [
                          Icon(
                            c.value == sortBy
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Text(c.label),
                        ],
                      ),
                    ),
                ],
                child: _sortChip(context),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: accountOptions.contains(accountFilter) ? accountFilter : '',
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'Account',
                    border: OutlineInputBorder(),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  items: [
                    const DropdownMenuItem<String>(value: '', child: Text('All accounts')),
                    for (final key in accountOptions)
                      DropdownMenuItem<String>(
                        value: key,
                        child: Text(
                          ViewOptions.accountLabel(key),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => onAccountChanged(v ?? ''),
                ),
              ),
              if (hasFilter)
                IconButton(
                  tooltip: 'Clear filters',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    onAccountChanged('');
                    onDirectionChanged('all');
                  },
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            segments: [
              for (final c in ViewOptions.directionChoices)
                ButtonSegment<String>(value: c.value, label: Text(c.label)),
            ],
            selected: {directionFilter},
            onSelectionChanged: (s) => onDirectionChanged(s.first),
          ),
        ],
      ),
    );
  }

  Widget _sortChip(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.sort, size: 18),
            const SizedBox(width: 5),
            Text(
              ViewOptions.sortChoices
                  .firstWhere((c) => c.value == sortBy)
                  .label
                  .replaceAll('Amount: ', ''),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
}

/// Bottom sheet for picking an existing category or creating a new one inline.
class CategoryPickerSheet extends StatefulWidget {
  final List<Category> categories;
  final String title;

  const CategoryPickerSheet({
    super.key,
    required this.categories,
    this.title = 'Choose a category',
  });

  @override
  State<CategoryPickerSheet> createState() => _CategoryPickerSheetState();
}

class _CategoryPickerSheetState extends State<CategoryPickerSheet> {
  final _controller = TextEditingController();
  int _color = kCategoryColors.first;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.categories.where((c) => !c.archived).toList();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            if (active.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No categories yet — create your first one below.'),
              ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: active.length,
                itemBuilder: (context, i) {
                  final c = active[i];
                  return ListTile(
                    leading: CircleAvatar(backgroundColor: Color(c.colorValue)),
                    title: Text(c.name),
                    onTap: () => Navigator.pop(context, c.id),
                  );
                },
              ),
            ),
            const Divider(),
            TextField(
              controller: _controller,
              decoration: const InputDecoration(
                labelText: 'New category name',
                prefixIcon: Icon(Icons.add),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _create(context),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: kCategoryColors.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, i) => GestureDetector(
                  onTap: () => setState(() => _color = kCategoryColors[i]),
                  child: CircleAvatar(
                    radius: _color == kCategoryColors[i] ? 17 : 14,
                    backgroundColor: Color(kCategoryColors[i]),
                    child: _color == kCategoryColors[i]
                        ? const Icon(Icons.check, size: 16, color: Colors.white)
                        : null,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () => _create(context),
              icon: const Icon(Icons.add),
              label: const Text('Create & use'),
            ),
          ],
        ),
      ),
    );
  }

  void _create(BuildContext context) {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    final base = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final id = 'cat_${base}_${DateTime.now().microsecondsSinceEpoch}';
    Navigator.pop(context, {'id': id, 'name': name, 'colorValue': _color});
  }
}

/// Lets the user pick the app's colour theme and light/dark mode.
/// Changes apply immediately and are persisted locally.
class ThemePickerSheet extends StatefulWidget {
  final int seed;
  final String mode;
  final void Function(int seed, String mode) onChanged;

  const ThemePickerSheet({
    super.key,
    required this.seed,
    required this.mode,
    required this.onChanged,
  });

  @override
  State<ThemePickerSheet> createState() => _ThemePickerSheetState();
}

class _ThemePickerSheetState extends State<ThemePickerSheet> {
  late int _seed = widget.seed;
  late String _mode = widget.mode;

  void _apply({int? seed, String? mode}) {
    _seed = seed ?? _seed;
    _mode = mode ?? _mode;
    widget.onChanged(_seed, _mode);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Theme colours', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.0,
              ),
              itemCount: kThemeSeeds.length,
              itemBuilder: (context, i) {
                final option = kThemeSeeds[i];
                final selected = option.seed == _seed;
                return InkWell(
                  onTap: () => _apply(seed: option.seed),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent,
                        width: 2.5,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: Color(option.seed),
                          child: selected
                              ? const Icon(Icons.check, color: Colors.white, size: 20)
                              : null,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          option.name,
                          style: Theme.of(context).textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const Divider(height: 26),
            Text('Appearance', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: [
                for (final m in kThemeModes)
                  ButtonSegment<String>(
                    value: m.value,
                    label: Text(m.label),
                    icon: Icon(
                      m.value == 'system'
                          ? Icons.brightness_auto
                          : m.value == 'light'
                              ? Icons.light_mode
                              : Icons.dark_mode,
                    ),
                  ),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => _apply(mode: s.first),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
