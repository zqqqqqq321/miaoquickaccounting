import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
// Run `flutterfire configure` locally and uncomment:
// import 'firebase_options.dart';
import 'models/ledger_models.dart';
import 'screens/auth_screen.dart';
import 'screens/categories_screen.dart';
import 'screens/ledger_detail_screen.dart';
import 'screens/report_screen.dart';
import 'services/api_service.dart';
import 'services/firestore_service.dart';
import 'widgets/ledger_form_sheet.dart';
import 'widgets/quick_add_sheet.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    // options: DefaultFirebaseOptions.currentPlatform,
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

  int _tabIndex = 0; // 0: 记账, 1: 报表, 2: 设置
  String _selectedLedgerId = '';
  String _reportLedgerScope = 'all';
  bool _attemptedLedgerSeed = false;
  bool _attemptedCatSeed = false;

  @override
  void initState() {
    super.initState();
    _firestore.ensureUserProfile(widget.user);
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

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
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
          if (_selectedLedgerId == deletedId) {
            setState(() => _selectedLedgerId = '');
          }
          if (_reportLedgerScope == deletedId) {
            setState(() => _reportLedgerScope = 'all');
          }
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

                final body = switch (_tabIndex) {
                  0 => LedgerDetailScreen(
                      uid: widget.user.uid,
                      ledgers: ledgers,
                      transactions: transactions,
                      selectedLedgerId: activeLedgerId,
                      onSelectLedger: (id) => setState(() => _selectedLedgerId = id),
                      onOpenQuickAdd: () => _openQuickAdd(ledgers, categories),
                      onOpenEditTx: (tx) =>
                          _openQuickAdd(ledgers, categories, editingTx: tx),
                      firestore: _firestore,
                    ),
                  1 => ReportScreen(
                      ledgers: ledgers,
                      transactions: transactions,
                      selectedLedgerId: _reportLedgerScope,
                      onSelectLedger: (id) => setState(() => _reportLedgerScope = id),
                      apiService: _api,
                    ),
                  _ => CategoriesScreen(
                      uid: widget.user.uid,
                      ledgers: ledgers,
                      categories: categories,
                      transactions: transactions,
                      onOpenNewLedger: () => _openLedgerForm(ledgers),
                      onOpenEditLedger: (l) => _openLedgerForm(ledgers, editingLedger: l),
                      firestore: _firestore,
                    ),
                };

                return Scaffold(
                  appBar: AppBar(
                    title: Text(
                      titles[_tabIndex],
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        color: Color(0xFF2B2E34),
                      ),
                    ),
                    backgroundColor: Colors.white,
                    surfaceTintColor: Colors.white,
                    elevation: 0,
                    actions: [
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
