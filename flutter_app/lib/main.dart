import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'firebase_options.dart';
import 'models/ledger_models.dart';
import 'models/recurring_rule.dart';
import 'screens/auth_screen.dart';
import 'screens/categories_screen.dart';
import 'screens/ledger_detail_screen.dart';
import 'screens/report_screen.dart';
import 'screens/transaction_search_screen.dart';
import 'services/api_service.dart';
import 'services/automation_service.dart';
import 'services/csv_export_service.dart';
import 'services/firestore_service.dart';
import 'utils/app_colors.dart';
import 'widgets/ledger_form_sheet.dart';
import 'widgets/quick_add_sheet.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const LedgerFlowApp());
}

class LedgerFlowApp extends StatelessWidget {
  const LedgerFlowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '喵喵速记',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [
        Locale('zh', 'CN'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFFF26C57),
        scaffoldBackgroundColor: Colors.white,
        useMaterial3: true,
      ),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          final user = snapshot.data;
          if (user == null) {
            return const AuthScreen();
          }
          return HomeShell(user: user);
        },
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  final User user;
  const HomeShell({super.key, required this.user});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _firestore = FirestoreService();
  final _api = ApiService();
  final _automation = AutomationService();
  final _csvExport = CsvExportService();

  int _tabIndex = 0; // 0: 记账, 1: 报表, 2: 设置
  String _selectedLedgerId = '';
  Set<String> _reportSelectedLedgerIds = {};
  List<RecurringRuleModel> _recurringRules = [];
  double _usdToCnyRate = defaultUsdToCnyRate;
  bool _prefsLoaded = false;
  bool _runningAutomations = false;
  String _lastAutoCheckMonth = '';
  bool _attemptedLedgerSeed = false;
  bool _attemptedCatSeed = false;

  @override
  void initState() {
    super.initState();
    _firestore.ensureUserProfile(widget.user);
    _loadLocalPrefs();
  }

  Future<void> _loadLocalPrefs() async {
    final results = await Future.wait([
      _automation.loadRules(widget.user.uid),
      _automation.loadUsdToCnyRate(widget.user.uid),
    ]);
    if (!mounted) return;
    setState(() {
      _recurringRules = results[0] as List<RecurringRuleModel>;
      _usdToCnyRate = results[1] as double;
      _prefsLoaded = true;
    });
  }

  Future<void> _updateUsdToCnyRate(double rate) async {
    setState(() => _usdToCnyRate = rate);
    await _automation.saveUsdToCnyRate(widget.user.uid, rate);
  }

  Future<void> _runDueAutomations({
    required List<LedgerModel> ledgers,
    required List<CategoryModel> categories,
    required List<TransactionModel> transactions,
    List<RecurringRuleModel>? overrideRules,
  }) async {
    if (_runningAutomations || ledgers.isEmpty || categories.isEmpty) return;
    final rulesToCheck = overrideRules ?? _recurringRules;
    if (rulesToCheck.isEmpty) return;

    _runningAutomations = true;
    final now = DateTime.now();
    _lastAutoCheckMonth =
        '${now.year}-${now.month.toString().padLeft(2, '0')}';

    try {
      final res = await _automation.runDueAutomations(
        uid: widget.user.uid,
        rules: rulesToCheck,
        ledgers: ledgers,
        categories: categories,
        existingTransactions: transactions,
        firestore: _firestore,
        now: now,
      );
      if (!mounted) return;
      setState(() => _recurringRules = res.updatedRules);
      if (res.triggeredRules.isNotEmpty) {
        final names = res.triggeredRules.map((r) => r.name).join('、');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '已自动入账 ${res.triggeredRules.length} 笔周期账单：$names',
            ),
          ),
        );
      }
    } finally {
      _runningAutomations = false;
    }
  }

  void _openSearch({
    required List<LedgerModel> ledgers,
    required List<CategoryModel> categories,
    required List<TransactionModel> transactions,
    required String activeLedgerId,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StreamBuilder<List<TransactionModel>>(
          stream: _firestore.transactionsStream(widget.user.uid),
          initialData: transactions,
          builder: (context, txSnap) => TransactionSearchScreen(
            uid: widget.user.uid,
            ledgers: ledgers,
            categories: categories,
            transactions: txSnap.data ?? transactions,
            initialLedgerId: activeLedgerId,
            onOpenEditTx: (tx) =>
                _openQuickAdd(ledgers, categories, editingTx: tx),
            firestore: _firestore,
          ),
        ),
      ),
    );
  }

  void _openQuickAdd(
    List<LedgerModel> ledgers,
    List<CategoryModel> categories, {
    CategoryType defaultType = CategoryType.expense,
    TransactionModel? editingTx,
  }) {
    final defaultId =
        _selectedLedgerId.isNotEmpty && ledgers.any((l) => l.id == _selectedLedgerId)
            ? _selectedLedgerId
            : (ledgers.isNotEmpty ? ledgers.first.id : '');

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => QuickAddSheet(
          uid: widget.user.uid,
          ledgers: ledgers,
          categories: categories,
          defaultLedgerId: defaultId,
          defaultType: defaultType,
          editingTx: editingTx,
          firestore: _firestore,
          apiService: _api,
        ),
      ),
    );
  }

  void _openLedgerForm(List<LedgerModel> ledgers, {LedgerModel? editingLedger}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => LedgerFormSheet(
        uid: widget.user.uid,
        editingLedger: editingLedger,
        totalLedgerCount: ledgers.length,
        firestore: _firestore,
        onSaved: (id) => setState(() => _selectedLedgerId = id),
        onDeleted: (deletedId) {
          setState(() {
            if (_selectedLedgerId == deletedId) {
              _selectedLedgerId = '';
            }
            _reportSelectedLedgerIds = Set<String>.from(_reportSelectedLedgerIds)
              ..remove(deletedId);
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['记账', '报表', '设置'];

    return StreamBuilder<List<LedgerModel>>(
      stream: _firestore.ledgersStream(widget.user.uid),
      builder: (context, ledgerSnap) {
        final ledgers = ledgerSnap.data ?? [];
        if (ledgerSnap.hasData && ledgers.isEmpty && !_attemptedLedgerSeed) {
          _attemptedLedgerSeed = true;
          _firestore.seedStarterLedger(widget.user.uid);
        }

        final activeLedgerId =
            _selectedLedgerId.isNotEmpty && ledgers.any((l) => l.id == _selectedLedgerId)
                ? _selectedLedgerId
                : (ledgers.isNotEmpty ? ledgers.first.id : '');

        return StreamBuilder<List<CategoryModel>>(
          stream: _firestore.categoriesStream(widget.user.uid),
          builder: (context, catSnap) {
            final categories = catSnap.data ?? [];
            if (catSnap.hasData && categories.isEmpty && !_attemptedCatSeed) {
              _attemptedCatSeed = true;
              _firestore.seedStarterCategories(widget.user.uid);
            }

            return StreamBuilder<List<TransactionModel>>(
              stream: _firestore.transactionsStream(widget.user.uid),
              builder: (context, txSnap) {
                final transactions = txSnap.data ?? [];
                final now = DateTime.now();
                final curMonthKey =
                    '${now.year}-${now.month.toString().padLeft(2, '0')}';

                if (_prefsLoaded &&
                    txSnap.hasData &&
                    ledgers.isNotEmpty &&
                    categories.isNotEmpty &&
                    _recurringRules.isNotEmpty &&
                    !_runningAutomations &&
                    _lastAutoCheckMonth != curMonthKey) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    _runDueAutomations(
                      ledgers: ledgers,
                      categories: categories,
                      transactions: transactions,
                    );
                  });
                }

                final body = switch (_tabIndex) {
                  0 => LedgerDetailScreen(
                      uid: widget.user.uid,
                      ledgers: ledgers,
                      categories: categories,
                      transactions: transactions,
                      selectedLedgerId: activeLedgerId,
                      onSelectLedger: (id) => setState(() => _selectedLedgerId = id),
                      onOpenQuickAdd: () => _openQuickAdd(ledgers, categories),
                      onOpenEditTx: (tx) =>
                          _openQuickAdd(ledgers, categories, editingTx: tx),
                      firestore: _firestore,
                      usdToCnyRate: _usdToCnyRate,
                    ),
                  1 => ReportScreen(
                      ledgers: ledgers,
                      categories: categories,
                      transactions: transactions,
                      selectedLedgerIds: _reportSelectedLedgerIds,
                      onSelectLedgers: (ids) =>
                          setState(() => _reportSelectedLedgerIds = ids),
                      apiService: _api,
                      onOpenEditTx: (tx) =>
                          _openQuickAdd(ledgers, categories, editingTx: tx),
                      usdToCnyRate: _usdToCnyRate,
                      onUpdateUsdToCnyRate: _updateUsdToCnyRate,
                    ),
                  _ => CategoriesScreen(
                      uid: widget.user.uid,
                      ledgers: ledgers,
                      categories: categories,
                      transactions: transactions,
                      onOpenNewLedger: () => _openLedgerForm(ledgers),
                      onOpenEditLedger: (l) => _openLedgerForm(ledgers, editingLedger: l),
                      firestore: _firestore,
                      recurringRules: _recurringRules,
                      generateRuleId: _automation.generateRuleId,
                      onSaveRule: (rule) async {
                        final updated = await _automation.upsertRule(
                          widget.user.uid,
                          rule,
                        );
                        if (!mounted) return;
                        setState(() => _recurringRules = updated);
                        if (rule.enabled) {
                          await _runDueAutomations(
                            ledgers: ledgers,
                            categories: categories,
                            transactions: transactions,
                            overrideRules: updated,
                          );
                        }
                      },
                      onDeleteRule: (ruleId) async {
                        final updated = await _automation.deleteRule(
                          widget.user.uid,
                          ruleId,
                        );
                        if (!mounted) return;
                        setState(() => _recurringRules = updated);
                      },
                      onToggleRule: (ruleId, enabled) async {
                        final updated = await _automation.toggleRuleEnabled(
                          widget.user.uid,
                          ruleId,
                          enabled,
                        );
                        if (!mounted) return;
                        setState(() => _recurringRules = updated);
                        if (enabled) {
                          await _runDueAutomations(
                            ledgers: ledgers,
                            categories: categories,
                            transactions: transactions,
                            overrideRules: updated,
                          );
                        }
                      },
                      onRunRuleNow: (rule) => _automation.runRuleNow(
                        uid: widget.user.uid,
                        rule: rule,
                        ledgers: ledgers,
                        categories: categories,
                        firestore: _firestore,
                      ),
                      csvExportService: _csvExport,
                    ),
                };

                return Scaffold(
                  appBar: AppBar(
                    title: Text(
                      titles[_tabIndex],
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        color: AppColors.ink,
                      ),
                    ),
                    backgroundColor: Colors.white,
                    surfaceTintColor: Colors.white,
                    elevation: 0,
                    actions: [
                      if (_tabIndex == 0)
                        IconButton(
                          key: const Key('ledger_search_btn'),
                          tooltip: '搜索与筛选账单',
                          onPressed: () => _openSearch(
                            ledgers: ledgers,
                            categories: categories,
                            transactions: transactions,
                            activeLedgerId: activeLedgerId,
                          ),
                          icon: const Icon(
                            Icons.search_rounded,
                            size: 22,
                            color: AppColors.ink,
                          ),
                        ),
                      IconButton(
                        tooltip: '退出登录',
                        onPressed: () => FirebaseAuth.instance.signOut(),
                        icon: const Icon(
                          Icons.logout_rounded,
                          size: 20,
                          color: Color(0xFF6E7582),
                        ),
                      ),
                    ],
                  ),
                  body: body,
                  bottomNavigationBar: NavigationBar(
                    backgroundColor: Colors.white,
                    indicatorColor: const Color(0xFFF0F2F5),
                    selectedIndex: _tabIndex,
                    onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
                    destinations: const [
                      NavigationDestination(
                        icon: Icon(Icons.location_on_outlined),
                        selectedIcon: Icon(Icons.location_on, color: Color(0xFFF26C57)),
                        label: '记账',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.pie_chart_outline),
                        selectedIcon: Icon(Icons.pie_chart, color: Color(0xFFF26C57)),
                        label: '报表',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.settings_outlined),
                        selectedIcon: Icon(Icons.settings, color: Color(0xFFF26C57)),
                        label: '设置',
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}
