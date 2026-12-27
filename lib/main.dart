import 'dart:io';

import 'package:flutter/material.dart';

import 'models.dart';
import 'sms_bridge.dart';
import 'sms_parser.dart';
import 'store.dart';
import 'ui/widgets.dart';
import 'view_options.dart';

/// Bump to force a one-time automatic rebuild of the transaction list from SMS.
const int kRebuildVersion = 3;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ExpenseApp());
}

class ExpenseApp extends StatefulWidget {
  const ExpenseApp({super.key});

  @override
  State<ExpenseApp> createState() => _ExpenseAppState();
}

class _ExpenseAppState extends State<ExpenseApp> with WidgetsBindingObserver {
  Store? _store;
  bool _loading = true;
  bool _granted = false;
  bool _syncing = false;
  int _tab = 0;
  String? _error;
  int _themeSeed = kDefaultThemeSeed;
  String _themeMode = 'system';
  String _sortBy = ViewOptions.sortLatest;
  String _accountFilter = '';
  String _directionFilter = 'all';
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_loading && _store != null) {
      _sync();
    }
  }

  Future<void> _init() async {
    try {
      final path = await SmsBridge.getFilesDir();
      if (path == null) {
        throw Exception('Android app directory unavailable');
      }
      final store = Store(Directory(path));
      await store.load();
      await store.repairFutureDates();
      final installTime = await SmsBridge.getFirstInstallTime();
      if (installTime > 0 &&
          (store.settings.minSmsDate == 0 || store.settings.minSmsDate < installTime)) {
        await store.setMinSmsDate(installTime);
      }
      if (!mounted) return;
      setState(() {
        _store = store;
        _loading = false;
        _themeSeed = store.settings.themeSeed;
        _themeMode = store.settings.themeMode;
        _sortBy = store.settings.sortBy;
        _accountFilter = store.settings.accountFilter;
        _directionFilter = store.settings.directionFilter;
      });
      final granted = await SmsBridge.hasPermission();
      if (mounted) setState(() => _granted = granted);
      if (!granted) return;
      if (store.settings.rebuildVersion < kRebuildVersion) {
        await _rebuildFromSms();
      } else {
        await _sync();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _sync() async {
    final store = _store;
    if (store == null || _syncing) return;
    setState(() => _syncing = true);
    try {
      final granted = await SmsBridge.hasPermission();
      if (!granted) {
        if (mounted) setState(() => _granted = false);
        return;
      }
      final result = await SmsBridge.drainAndBackfill(store.settings.lastSyncTs);
      if (result.messages.isNotEmpty || result.maxDate > store.settings.lastSyncTs) {
        await store.ingest(result.messages, maxDate: result.maxDate);
      }
      if (mounted) setState(() => _granted = true);
    } catch (e) {
      final ctx = _navKey.currentContext;
      if (mounted && ctx != null) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(content: Text('SMS sync failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _rebuildFromSms() async {
    final store = _store;
    if (store == null || _syncing) return;
    setState(() => _syncing = true);
    try {
      final minDate = store.settings.minSmsDate;
      final result = await SmsBridge.fullRescan(minDate);
      final restored = await store.rebuildFromSms(
        result.messages,
        minSmsDate: minDate,
        maxDate: result.maxDate,
        rebuildVersion: kRebuildVersion,
      );
      if (mounted) {
        setState(() {});
        final ctx = _navKey.currentContext;
        if (ctx != null) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: Text(
                'Rebuilt ${store.transactions.length} payments from SMS'
                '${restored > 0 ? ' ($restored categories kept)' : ''}.'
                ' Only messages from after the app was installed are included.',
              ),
            ),
          );
        }
      }
    } catch (e) {
      final ctx = _navKey.currentContext;
      if (mounted && ctx != null) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(content: Text('Rebuild failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _requestPermission() async {
    final ok = await SmsBridge.requestPermission();
    if (mounted) setState(() => _granted = ok);
    if (ok) await _sync();
  }

  Future<void> _refresh() async {
    await _sync();
    if (mounted) setState(() {});
  }

  Map<String, Category> get _catById => {
        for (final c in _store!.categories) c.id: c,
      };

  Future<void> _updateView({
    String? sortBy,
    String? accountFilter,
    String? directionFilter,
  }) async {
    setState(() {
      _sortBy = sortBy ?? _sortBy;
      _accountFilter = accountFilter ?? _accountFilter;
      _directionFilter = directionFilter ?? _directionFilter;
    });
    await _store?.setViewOptions(
      sortBy: _sortBy,
      accountFilter: _accountFilter,
      directionFilter: _directionFilter,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navKey,
      title: 'Expense Tracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Color(_themeSeed),
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Color(_themeSeed),
        brightness: Brightness.dark,
      ),
      themeMode: _themeMode == 'light'
          ? ThemeMode.light
          : _themeMode == 'dark'
              ? ThemeMode.dark
              : ThemeMode.system,
      home: _buildHome(),
    );
  }

  Widget _buildHome() {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null || _store == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Expense Tracker')),
        body: Center(child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Could not start: $_error'),
        )),
      );
    }
    if (!_granted) return _buildPermissionScreen();

    final all = _store!.transactions;
    final accountOptions = ViewOptions.accountOptions(all);
    final effectiveAccount =
        accountOptions.contains(_accountFilter) ? _accountFilter : '';
    final visible = ViewOptions.apply(
      all,
      sortBy: _sortBy,
      accountFilter: effectiveAccount,
      directionFilter: _directionFilter,
    );
    final pending = visible.where((t) => t.categoryId == null).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Expense Tracker'),
        actions: [
          _themeAction(),
          IconButton(
            tooltip: 'Rescan SMS',
            onPressed: _syncing ? null : _refresh,
            icon: _syncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          _PendingTab(
            transactions: pending,
            catById: _catById,
            sortBy: _sortBy,
            accountFilter: effectiveAccount,
            directionFilter: _directionFilter,
            accountOptions: accountOptions,
            onSortChanged: (v) => _updateView(sortBy: v),
            onAccountChanged: (v) => _updateView(accountFilter: v),
            onDirectionChanged: (v) => _updateView(directionFilter: v),
            onAssign: (txnId, cat) async {
              await _store!.assignCategory(txnId, cat.id);
              setState(() {});
            },
            onPick: (txnId) => _pickCategory(context, txnId),
          ),
          _HistoryTab(
            transactions: visible,
            catById: _catById,
            sortBy: _sortBy,
            accountFilter: effectiveAccount,
            directionFilter: _directionFilter,
            accountOptions: accountOptions,
            onSortChanged: (v) => _updateView(sortBy: v),
            onAccountChanged: (v) => _updateView(accountFilter: v),
            onDirectionChanged: (v) => _updateView(directionFilter: v),
            onEditCategory: (txnId) => _pickCategory(context, txnId),
          ),
          _CategoriesTab(
            store: _store!,
            onChanged: () => setState(() {}),
            onThemePressed: _showThemeSheet,
            onRebuild: _confirmRebuild,
            onExport: (asCsv) async {
              final text = asCsv ? _store!.exportCsv() : _store!.exportJson();
              await SmsBridge.shareText(text);
            },
            onRescan: _refresh,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.label_outline),
            selectedIcon: const Icon(Icons.label),
            label: 'Needs category${pending.isEmpty ? '' : ' (${pending.length})'}',
          ),
          const NavigationDestination(
            icon: Icon(Icons.history),
            label: 'History',
          ),
          const NavigationDestination(
            icon: Icon(Icons.category_outlined),
            selectedIcon: Icon(Icons.category),
            label: 'Categories',
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionScreen() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Expense Tracker'),
        actions: [_themeAction()],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lock_outline, size: 64, color: Colors.green),
              const SizedBox(height: 20),
              const Text(
                'Private, offline expense tracking',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              const Text(
                'With your permission, this app reads incoming UPI and bank SMS to record '
                'payment amounts, dates and who you paid. Only minimal payment details are '
                'stored on your phone.\n\n'
                'No internet access, no account, no uploads.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: _requestPermission,
                icon: const Icon(Icons.sms),
                label: const Text('Allow SMS access'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _requestPermission,
                child: const Text('Already allowed? Check again'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _themeAction() => IconButton(
        tooltip: 'Theme colours',
        icon: const Icon(Icons.palette_outlined),
        onPressed: _showThemeSheet,
      );

  Future<void> _confirmRebuild() async {
    final ctx = _navKey.currentContext;
    if (ctx == null) return;
    final ok = await showDialog<bool>(
      context: ctx,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Rebuild from SMS?'),
        content: const Text(
          'Clears and rebuilds the transaction list using the actual SMS receive '
          'timestamps. Only messages received after the app was installed are '
          'included. Your categories are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Rebuild'),
          ),
        ],
      ),
    );
    if (ok == true) await _rebuildFromSms();
  }

  Future<void> _showThemeSheet() async {
    final store = _store;
    final ctx = _navKey.currentContext;
    if (store == null || ctx == null) return;
    await showModalBottomSheet<void>(
      context: ctx,
      builder: (_) => ThemePickerSheet(
        seed: _themeSeed,
        mode: _themeMode,
        onChanged: (seed, mode) async {
          setState(() {
            _themeSeed = seed;
            _themeMode = mode;
          });
          await store.setTheme(seed: seed, mode: mode);
        },
      ),
    );
  }

  Future<void> _pickCategory(BuildContext context, String txnId) async {
    final ctx = _navKey.currentContext;
    if (ctx == null) return;
    final result = await showModalBottomSheet<dynamic>(
      context: ctx,
      builder: (_) => CategoryPickerSheet(
        categories: _store!.categories,
        title: 'Assign category',
      ),
    );
    if (result == null || !mounted) return;
    if (result is String) {
      await _store!.assignCategory(txnId, result);
      setState(() {});
      return;
    }
    if (result is Map<String, dynamic>) {
      final cat = await _store!.createCategory(
        result['name'] as String,
        colorValue: result['colorValue'] as int,
      );
      await _store!.assignCategory(txnId, cat.id);
      setState(() {});
    }
  }
}

class _PendingTab extends StatelessWidget {
  final List<Transaction> transactions;
  final Map<String, Category> catById;
  final String sortBy;
  final String accountFilter;
  final String directionFilter;
  final List<String> accountOptions;
  final ValueChanged<String> onSortChanged;
  final ValueChanged<String> onAccountChanged;
  final ValueChanged<String> onDirectionChanged;
  final Future<void> Function(String txnId, Category cat) onAssign;
  final Future<void> Function(String txnId) onPick;

  const _PendingTab({
    required this.transactions,
    required this.catById,
    required this.sortBy,
    required this.accountFilter,
    required this.directionFilter,
    required this.accountOptions,
    required this.onSortChanged,
    required this.onAccountChanged,
    required this.onDirectionChanged,
    required this.onAssign,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SortFilterBar(
          sortBy: sortBy,
          accountFilter: accountFilter,
          directionFilter: directionFilter,
          accountOptions: accountOptions,
          onSortChanged: onSortChanged,
          onAccountChanged: onAccountChanged,
          onDirectionChanged: onDirectionChanged,
        ),
        Expanded(
          child: transactions.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.check_circle_outline, size: 56, color: Colors.green),
                        SizedBox(height: 14),
                        Text(
                          'All caught up!',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'New UPI or bank payment messages will appear here until you assign a category.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(top: 4, bottom: 80),
                  itemCount: transactions.length,
                  itemBuilder: (context, i) {
                    final txn = transactions[i];
        final suggested = txn.suggestedCategoryId == null
            ? null
            : catById[txn.suggestedCategoryId];
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            txn.counterparty,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            [
                              formatDate(txn.ts),
                              if (txn.bankCode != null) txn.bankCode,
                              if (txn.accountLast4 != null) '••••${txn.accountLast4}',
                            ].join(' · '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Text(
                      SmsParser.formatRupees(txn.amountPaise, signed: true, direction: txn.direction),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                        color: amountColor(context, txn.direction),
                      ),
                    ),
                  ],
                ),
                if (suggested != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.45),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.auto_awesome, size: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Suggested: ${suggested.name}'
                            '${txn.suggestionReason == null ? '' : ' · ${txn.suggestionReason}'}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: () => onAssign(txn.id, suggested),
                        icon: const Icon(Icons.check, size: 16),
                        label: Text('Use ${suggested.name}'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => onPick(txn.id),
                        child: const Text('Pick category'),
                      ),
                    ],
                  ),
                ] else ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      onPressed: () => onPick(txn.id),
                      icon: const Icon(Icons.category_outlined, size: 16),
                      label: const Text('Assign category'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
                  },
                ),
        ),
      ],
    );
  }
}

class _HistoryTab extends StatefulWidget {
  final List<Transaction> transactions;
  final Map<String, Category> catById;
  final String sortBy;
  final String accountFilter;
  final String directionFilter;
  final List<String> accountOptions;
  final ValueChanged<String> onSortChanged;
  final ValueChanged<String> onAccountChanged;
  final ValueChanged<String> onDirectionChanged;
  final Future<void> Function(String txnId) onEditCategory;

  const _HistoryTab({
    required this.transactions,
    required this.catById,
    required this.sortBy,
    required this.accountFilter,
    required this.directionFilter,
    required this.accountOptions,
    required this.onSortChanged,
    required this.onAccountChanged,
    required this.onDirectionChanged,
    required this.onEditCategory,
  });

  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab> {
  DateTime? _month;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final months = <DateTime>{
      DateTime(now.year, now.month),
      for (final t in widget.transactions)
        if (t.ts != null) DateTime(t.ts!.year, t.ts!.month),
    }.toList()..sort((a, b) => b.compareTo(a));
    final selected = _month != null && months.contains(_month!) ? _month! : months.first;
    final list = widget.transactions.where((t) {
      if (t.categoryId == null) return false;
      if (t.ts == null) return selected.year == now.year && selected.month == now.month;
      return t.ts!.year == selected.year && t.ts!.month == selected.month;
    }).toList();
    int spent = 0;
    int received = 0;
    for (final t in list) {
      if (t.direction == 'CREDIT') received += t.amountPaise;
      else spent += t.amountPaise;
    }

    return Column(
      children: [
        SortFilterBar(
          sortBy: widget.sortBy,
          accountFilter: widget.accountFilter,
          directionFilter: widget.directionFilter,
          accountOptions: widget.accountOptions,
          onSortChanged: widget.onSortChanged,
          onAccountChanged: widget.onAccountChanged,
          onDirectionChanged: widget.onDirectionChanged,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Row(
            children: [
              DropdownButton<DateTime>(
                value: selected,
                items: months
                    .map((m) => DropdownMenuItem(
                          value: m,
                          child: Text(formatMonth(m)),
                        ))
                    .toList(),
                onChanged: (m) => setState(() => _month = m),
              ),
              const Spacer(),
              Text(
                '−${SmsParser.formatRupees(spent)} spent',
                style: TextStyle(color: amountColor(context, 'DEBIT'), fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 12),
              Text(
                '+${SmsParser.formatRupees(received)} in',
                style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('No categorised transactions for this month.'))
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final t = list[i];
                    return TransactionTile(
                      txn: t,
                      category: widget.catById[t.categoryId],
                      suggestedCategory: null,
                      onTap: () => widget.onEditCategory(t.id),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _CategoriesTab extends StatefulWidget {
  final Store store;
  final VoidCallback onChanged;
  final VoidCallback onThemePressed;
  final VoidCallback onRebuild;
  final Future<void> Function(bool asCsv) onExport;
  final Future<void> Function() onRescan;

  const _CategoriesTab({
    required this.store,
    required this.onChanged,
    required this.onThemePressed,
    required this.onRebuild,
    required this.onExport,
    required this.onRescan,
  });

  @override
  State<_CategoriesTab> createState() => _CategoriesTabState();
}

class _CategoriesTabState extends State<_CategoriesTab> {
  final _nameController = TextEditingController();
  int _color = kCategoryColors.first;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final active = widget.store.categories.where((c) => !c.archived).toList();
    final totals = <String, int>{};
    for (final t in widget.store.transactions) {
      if (t.categoryId == null || t.direction == 'CREDIT') continue;
      final ts = t.ts;
      if (ts != null && (ts.year != now.year || ts.month != now.month)) continue;
      totals[t.categoryId!] = (totals[t.categoryId!] ?? 0) + t.amountPaise;
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Card(
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.shield_outlined, color: Colors.green, size: 28),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    '100% offline · No internet permission · Only minimal payment fields stored on this phone.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('Your categories', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        if (active.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Create a category below, or add the common starter set.'),
          ),
        for (final c in active)
          ListTile(
            leading: CircleAvatar(backgroundColor: Color(c.colorValue)),
            title: Text(c.name),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  SmsParser.formatRupees(totals[c.id] ?? 0),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                IconButton(
                  tooltip: 'Edit category',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: () => _editCategory(c),
                ),
                IconButton(
                  tooltip: 'Delete category',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () => _deleteCategory(c),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        const Text('Add a category', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        TextField(
          controller: _nameController,
          decoration: const InputDecoration(
            labelText: 'Category name',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _addCategory(),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 32,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: kCategoryColors.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) => GestureDetector(
              onTap: () => setState(() => _color = kCategoryColors[i]),
              child: CircleAvatar(
                radius: _color == kCategoryColors[i] ? 16 : 13,
                backgroundColor: Color(kCategoryColors[i]),
                child: _color == kCategoryColors[i]
                    ? const Icon(Icons.check, size: 15, color: Colors.white)
                    : null,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            FilledButton.icon(
              onPressed: _addCategory,
              icon: const Icon(Icons.add),
              label: const Text('Create'),
            ),
            const SizedBox(width: 8),
            if (active.isEmpty)
              OutlinedButton(
                onPressed: () async {
                  for (final s in kStarterCategories) {
                    await widget.store.createCategory(s.name, colorValue: s.color);
                  }
                  widget.onChanged();
                },
                child: const Text('Add common set'),
              ),
          ],
        ),
        const Divider(height: 28),
        const Text('Data & privacy', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: widget.onThemePressed,
              icon: const Icon(Icons.palette_outlined),
              label: const Text('Theme colours'),
            ),
            OutlinedButton.icon(
              onPressed: () => widget.onExport(false),
              icon: const Icon(Icons.download),
              label: const Text('Export JSON'),
            ),
            OutlinedButton.icon(
              onPressed: () => widget.onExport(true),
              icon: const Icon(Icons.table_chart_outlined),
              label: const Text('Export CSV'),
            ),
            OutlinedButton.icon(
              onPressed: widget.onRescan,
              icon: const Icon(Icons.refresh),
              label: const Text('Rescan SMS'),
            ),
            OutlinedButton.icon(
              onPressed: widget.onRebuild,
              icon: const Icon(Icons.restart_alt),
              label: const Text('Rebuild list'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          'Tip: Assign a category once to a ₹15 payment. The next time a similar '
          'payment arrives, the app will suggest that category.',
          style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
        ),
      ],
    );
  }

  Future<void> _editCategory(Category category) async {
    final nameController = TextEditingController(text: category.name);
    var color = category.colorValue;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateDialog) => AlertDialog(
          title: const Text('Edit category'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                autofocus: true,
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 32,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: kCategoryColors.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, i) => GestureDetector(
                    onTap: () => setStateDialog(() => color = kCategoryColors[i]),
                    child: CircleAvatar(
                      radius: color == kCategoryColors[i] ? 16 : 13,
                      backgroundColor: Color(kCategoryColors[i]),
                      child: color == kCategoryColors[i]
                          ? const Icon(Icons.check, size: 15, color: Colors.white)
                          : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (nameController.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final newName = nameController.text.trim();
    nameController.dispose();
    if (saved == true && newName.isNotEmpty) {
      await widget.store.updateCategory(category.id, newName, color);
      widget.onChanged();
    }
  }

  Future<void> _deleteCategory(Category category) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${category.name}"?'),
        content: const Text(
          'Transactions in this category will move back to "Needs category". '
          'Your payment records are not deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.store.deleteCategory(category.id);
      widget.onChanged();
    }
  }

  Future<void> _addCategory() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    await widget.store.createCategory(name, colorValue: _color);
    _nameController.clear();
    widget.onChanged();
  }
}
