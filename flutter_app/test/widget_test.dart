import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledgerflow_ios/models/ledger_models.dart';
import 'package:ledgerflow_ios/models/recurring_rule.dart';
import 'package:ledgerflow_ios/screens/categories_screen.dart';
import 'package:ledgerflow_ios/screens/ledger_detail_screen.dart';
import 'package:ledgerflow_ios/screens/report_screen.dart';
import 'package:ledgerflow_ios/screens/transaction_search_screen.dart';
import 'package:ledgerflow_ios/services/api_service.dart';
import 'package:ledgerflow_ios/services/automation_service.dart';
import 'package:ledgerflow_ios/services/csv_export_service.dart';
import 'package:ledgerflow_ios/services/firestore_service.dart';
import 'package:ledgerflow_ios/utils/app_colors.dart';
import 'package:ledgerflow_ios/utils/category_style.dart';
import 'package:ledgerflow_ios/widgets/ledger_form_sheet.dart';
import 'package:ledgerflow_ios/widgets/quick_add_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeFirestore implements FirestoreService {
  final List<Map<String, dynamic>> createdTxs = [];
  final List<Map<String, dynamic>> createdCategories = [];
  final Set<String> existingDocIds = {};
  final Map<String, Map<String, String>> updatedCategories = {};

  @override
  Future<String> createCategory({
    required String uid,
    required CategoryType type,
    required String name,
    required int sortOrder,
    String? icon,
    String? color,
  }) async {
    createdCategories.add({
      'type': type,
      'name': name,
      'icon': icon,
      'color': color,
    });
    return 'cat_new_${createdCategories.length}';
  }

  @override
  Future<void> updateCategory({
    required String categoryId,
    required String name,
    required String icon,
    required String color,
  }) async {
    updatedCategories[categoryId] = {
      'name': name,
      'icon': icon,
      'color': color,
    };
  }

  @override
  Future<void> createTransaction({
    required String uid,
    required String ledgerId,
    required String categoryId,
    required String categoryName,
    required CategoryType type,
    required double amount,
    required String occurredAt,
    required String note,
    String currency = 'CNY',
    String? accountId,
    String? accountName,
    String source = 'manual',
  }) async {
    createdTxs.add({
      'ledgerId': ledgerId,
      'categoryName': categoryName,
      'type': type,
      'amount': amount,
      'currency': currency,
      'occurredAt': occurredAt,
      'note': note,
      'source': source,
    });
  }

  @override
  Future<bool> createTransactionWithId({
    required String txId,
    required String uid,
    required String ledgerId,
    required String categoryId,
    required String categoryName,
    required CategoryType type,
    required double amount,
    required String occurredAt,
    required String note,
    String currency = 'CNY',
    String source = 'manual',
  }) async {
    if (existingDocIds.contains(txId)) return false;
    existingDocIds.add(txId);
    createdTxs.add({
      'id': txId,
      'ledgerId': ledgerId,
      'categoryName': categoryName,
      'type': type,
      'amount': amount,
      'currency': currency,
      'occurredAt': occurredAt,
      'note': note,
      'source': source,
    });
    return true;
  }

  @override
  Future<void> updateCategoryName(String categoryId, String name) async {
    updatedCategories[categoryId] = {'name': name};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _wrapApp(Widget child) {
  return MaterialApp(
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: child,
  );
}

void main() {
  final sampleLedgers = [
    const LedgerModel(
      id: 'ldg_1',
      ownerId: 'u1',
      name: '回国工作',
      description: '',
      currency: 'DUAL',
      color: '#F26C57',
      monthlyBudget: 8000,
    ),
    const LedgerModel(
      id: 'ldg_2',
      ownerId: 'u1',
      name: '北京本科+澳洲留学R',
      description: '',
      currency: 'CNY',
      color: '#2BB69B',
      monthlyBudget: 0,
    ),
    const LedgerModel(
      id: 'ldg_3',
      ownerId: 'u1',
      name: '美国留学D',
      description: '',
      currency: 'USD',
      color: '#4B8DF8',
      monthlyBudget: 0,
    ),
  ];

  final sampleCategories = [
    const CategoryModel(
      id: 'c_food',
      ownerId: 'u1',
      ledgerId: 'global',
      type: CategoryType.expense,
      name: '餐饮',
      color: '#E89A1C',
      icon: 'utensils',
      sortOrder: 1,
    ),
    const CategoryModel(
      id: 'c_trans',
      ownerId: 'u1',
      ledgerId: 'global',
      type: CategoryType.expense,
      name: '交通',
      color: '#2E9E77',
      icon: 'car',
      sortOrder: 2,
    ),
    const CategoryModel(
      id: 'c_salary',
      ownerId: 'u1',
      ledgerId: 'global',
      type: CategoryType.income,
      name: '工资',
      color: '#E89A1C',
      icon: 'wallet',
      sortOrder: 1,
    ),
  ];

  test('formatMoney formats CNY and USD values accurately', () {
    expect(formatMoney(1234.5, 'CNY'), '¥1,234.50');
    expect(formatMoney(-99.5, 'USD'), '-\$99.50');
  });

  test('resolveTxCurrency prefers transaction currency over ledger default', () {
    const usdTx = TransactionModel(
      id: 'tx_1',
      ownerId: 'u1',
      ledgerId: 'ldg_1',
      categoryId: 'cat_1',
      categoryName: '餐饮',
      type: CategoryType.expense,
      amount: 12.5,
      currency: 'USD',
      occurredAt: '2026-11-20',
      note: '',
      source: 'manual',
    );
    expect(resolveTxCurrency(usdTx, sampleLedgers.first), 'USD');
  });

  test('evaluateAmountExpression handles chained addition and subtraction', () {
    expect(evaluateAmountExpression('45+18.5'), 63.5);
    expect(evaluateAmountExpression('100-23.45+5'), 81.55);
    expect(evaluateAmountExpression('12+'), 12.0);
    expect(evaluateAmountExpression(''), isNull);
    expect(evaluateAmountExpression('10-20'), isNull);
    expect(hasActiveArithmetic('45+18.5'), isTrue);
    expect(hasActiveArithmetic('45+'), isFalse);
  });

  testWidgets('CategoriesScreen and LedgerFormSheet render without assertions or overflow', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_wrapApp(
      Scaffold(
        body: CategoriesScreen(
          uid: 'u1',
          ledgers: sampleLedgers,
          categories: sampleCategories,
          transactions: const [],
          onOpenNewLedger: () {},
          onOpenEditLedger: (_) {},
          firestore: _FakeFirestore(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('账本管理'), findsOneWidget);

    await tester.pumpWidget(_wrapApp(
      Scaffold(
        body: LedgerFormSheet(
          uid: 'u1',
          editingLedger: null,
          totalLedgerCount: 3,
          firestore: _FakeFirestore(),
          onSaved: (_) {},
          onDeleted: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('新建账本'), findsOneWidget);
  });

  testWidgets('LedgerDetailScreen scrolls continuously across historical months', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final multiMonthTxs = [
      const TransactionModel(
        id: 'tx_nov',
        ownerId: 'u1',
        ledgerId: 'ldg_1',
        categoryId: 'c_food',
        categoryName: '餐饮',
        type: CategoryType.expense,
        amount: 42.0,
        currency: 'CNY',
        occurredAt: '2026-11-20',
        note: '十一月午饭',
        source: 'manual',
      ),
      const TransactionModel(
        id: 'tx_oct',
        ownerId: 'u1',
        ledgerId: 'ldg_1',
        categoryId: 'c_trans',
        categoryName: '交通',
        type: CategoryType.expense,
        amount: 15.0,
        currency: 'CNY',
        occurredAt: '2026-10-08',
        note: '十月地铁',
        source: 'manual',
      ),
      const TransactionModel(
        id: 'tx_2024',
        ownerId: 'u1',
        ledgerId: 'ldg_1',
        categoryId: 'c_salary',
        categoryName: '工资',
        type: CategoryType.income,
        amount: 12000.0,
        currency: 'CNY',
        occurredAt: '2024-05-15',
        note: '2024历史工资',
        source: 'manual',
      ),
    ];

    await tester.pumpWidget(_wrapApp(
      Scaffold(
        body: LedgerDetailScreen(
          uid: 'u1',
          ledgers: sampleLedgers,
          transactions: multiMonthTxs,
          selectedLedgerId: 'ldg_1',
          onSelectLedger: (_) {},
          onOpenQuickAdd: () {},
          onOpenEditTx: (_) {},
          firestore: _FakeFirestore(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('2026年11月'), findsOneWidget);
    expect(find.text('2026年10月'), findsOneWidget);
    expect(find.text('2024年5月'), findsOneWidget);
  });

  testWidgets('ReportScreen uses compact dropdown filters, supports multi-ledger, Donut, drill-down edit, and FX conversion', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final txs = <TransactionModel>[];
    for (var y = 2016; y <= 2026; y++) {
      txs.add(TransactionModel(
        id: 'tx_$y',
        ownerId: 'u1',
        ledgerId: y < 2021 ? 'ldg_2' : (y < 2024 ? 'ldg_3' : 'ldg_1'),
        categoryId: 'c_food',
        categoryName: '餐饮',
        type: CategoryType.expense,
        amount: 100.0,
        currency: y >= 2021 && y < 2024 ? 'USD' : 'CNY',
        occurredAt: '$y-11-15',
        note: '测试$y',
        source: 'manual',
      ));
    }

    TransactionModel? editedTx;
    Set<String> selectedIds = {};
    double savedRate = defaultUsdToCnyRate;

    await tester.pumpWidget(_wrapApp(
      StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: ReportScreen(
            ledgers: sampleLedgers,
            transactions: txs,
            selectedLedgerIds: selectedIds,
            onSelectLedgers: (ids) => setState(() => selectedIds = ids),
            apiService: ApiService(),
            onOpenEditTx: (tx) => editedTx = tx,
            usdToCnyRate: savedRate,
            onUpdateUsdToCnyRate: (r) async => setState(() => savedRate = r),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Redundant helper notes must be removed
    expect(find.textContaining('点击日期可精确选几号到几号'), findsNothing);
    expect(find.textContaining('笔账单'), findsNothing);

    // Donut chart card is rendered
    expect(find.text('分类占比'), findsOneWidget);

    // Switch time range to 全部 via compact dropdown
    await tester.tap(find.byKey(const Key('report_range_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部').last);
    await tester.pumpAndSettle();

    // Switch to consolidated CNY via currency dropdown
    await tester.tap(find.byKey(const Key('report_currency_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('折合人民币（合并）'));
    await tester.pumpAndSettle();

    // 8 CNY * 100 = 800, 3 USD * 100 * 7.20 = 2160 -> total ¥2,960.00
    expect(find.text('¥ 折合人民币总览'), findsOneWidget);
    expect(find.text('¥2,960.00'), findsWidgets);

    // Update custom exchange rate via badge dialog (must not throw disposal error)
    await tester.tap(find.byKey(const Key('report_rate_badge')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '7.50');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(savedRate, 7.50);
    // 800 + 300 * 7.5 = 3050
    expect(find.text('¥3,050.00'), findsWidgets);

    // Multi-select ledgers via ledger dropdown sheet (select 2 of 3)
    await tester.tap(find.byKey(const Key('report_ledger_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('回国工作').last);
    await tester.tap(find.text('美国留学D').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定（已选 2 个账本）'));
    await tester.pumpAndSettle();
    expect(find.text('已选2个账本'), findsOneWidget);

    // Drill down into 餐饮 category and tap a transaction to edit
    final foodRow = find.text('餐饮').last;
    await tester.ensureVisible(foodRow);
    await tester.pumpAndSettle();
    await tester.tap(foodRow);
    await tester.pumpAndSettle();
    expect(find.text('测试2026'), findsOneWidget);
    await tester.tap(find.text('测试2026'));
    await tester.pumpAndSettle();
    expect(editedTx?.id, 'tx_2026');
  });

  test('computeBudgetProgress classifies healthy, warning, and overspent states', () {
    final healthy = computeBudgetProgress(3000, 8000);
    expect(healthy.status, BudgetStatus.healthy);
    expect(healthy.color, AppColors.income);

    final warning = computeBudgetProgress(6800, 8000);
    expect(warning.status, BudgetStatus.warning);
    expect(warning.color, AppColors.warning);

    final overspent = computeBudgetProgress(8500, 8000);
    expect(overspent.status, BudgetStatus.overspent);
    expect(overspent.color, AppColors.expense);
    expect(overspent.remaining, -500);
  });

  testWidgets('LedgerDetailScreen unifies income/expense colors and shows monthly budget progress', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final txs = [
      const TransactionModel(
        id: 'tx_exp',
        ownerId: 'u1',
        ledgerId: 'ldg_1',
        categoryId: 'c_food',
        categoryName: '餐饮',
        type: CategoryType.expense,
        amount: 2000.0,
        currency: 'CNY',
        occurredAt: '2026-12-10',
        note: '大餐',
        source: 'manual',
      ),
      const TransactionModel(
        id: 'tx_inc',
        ownerId: 'u1',
        ledgerId: 'ldg_1',
        categoryId: 'c_salary',
        categoryName: '工资',
        type: CategoryType.income,
        amount: 10000.0,
        currency: 'CNY',
        occurredAt: '2026-12-05',
        note: '月薪',
        source: 'manual',
      ),
    ];

    await tester.pumpWidget(_wrapApp(
      Scaffold(
        body: LedgerDetailScreen(
          uid: 'u1',
          ledgers: sampleLedgers,
          transactions: txs,
          selectedLedgerId: 'ldg_1',
          onSelectLedger: (_) {},
          onOpenQuickAdd: () {},
          onOpenEditTx: (_) {},
          firestore: _FakeFirestore(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Unified semantic colors: Income = mint (#2BB69B), Expense = coral (#F26C57)
    final incText = tester.widget<Text>(find.text('¥10,000.00'));
    final expText = tester.widget<Text>(find.text('¥2,000.00'));
    expect(incText.style?.color, AppColors.income);
    expect(expText.style?.color, AppColors.expense);

    // Budget progress bar shown because ldg_1 has monthlyBudget = 8000
    expect(find.byKey(const Key('monthly_budget_progress')), findsOneWidget);
    expect(find.textContaining('月预算已用 25%'), findsOneWidget);

    // Ledger with monthlyBudget == 0 hides the budget progress bar
    await tester.pumpWidget(_wrapApp(
      Scaffold(
        body: LedgerDetailScreen(
          uid: 'u1',
          ledgers: sampleLedgers,
          transactions: txs,
          selectedLedgerId: 'ldg_2',
          onSelectLedger: (_) {},
          onOpenQuickAdd: () {},
          onOpenEditTx: (_) {},
          firestore: _FakeFirestore(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('monthly_budget_progress')), findsNothing);
  });

  test('filterTransactions filters by keyword, type, currency, and amount range', () {
    final ledgerMap = {for (final l in sampleLedgers) l.id: l};
    const txs = [
      TransactionModel(
        id: 't1',
        ownerId: 'u1',
        ledgerId: 'ldg_1',
        categoryId: 'c_food',
        categoryName: '餐饮',
        type: CategoryType.expense,
        amount: 35.0,
        currency: 'CNY',
        occurredAt: '2026-12-10',
        note: '牛肉面午餐',
        source: 'manual',
      ),
      TransactionModel(
        id: 't2',
        ownerId: 'u1',
        ledgerId: 'ldg_1',
        categoryId: 'c_food',
        categoryName: '餐饮',
        type: CategoryType.expense,
        amount: 20.0,
        currency: 'USD',
        occurredAt: '2026-12-09',
        note: 'coffee',
        source: 'manual',
      ),
      TransactionModel(
        id: 't3',
        ownerId: 'u1',
        ledgerId: 'ldg_1',
        categoryId: 'c_salary',
        categoryName: '工资',
        type: CategoryType.income,
        amount: 15000.0,
        currency: 'CNY',
        occurredAt: '2026-12-01',
        note: '年底薪资',
        source: 'manual',
      ),
    ];

    expect(
      filterTransactions(transactions: txs, ledgerMap: ledgerMap, keyword: '牛肉面')
          .map((e) => e.id),
      ['t1'],
    );
    expect(
      filterTransactions(
        transactions: txs,
        ledgerMap: ledgerMap,
        type: CategoryType.income,
      ).map((e) => e.id),
      ['t3'],
    );
    expect(
      filterTransactions(
        transactions: txs,
        ledgerMap: ledgerMap,
        currency: 'USD',
      ).map((e) => e.id),
      ['t2'],
    );
    expect(
      filterTransactions(
        transactions: txs,
        ledgerMap: ledgerMap,
        minAmount: 30,
        maxAmount: 100,
      ).map((e) => e.id),
      ['t1'],
    );
  });

  testWidgets('TransactionSearchScreen filters interactively and taps to edit', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    TransactionModel? tapped;
    const txs = [
      TransactionModel(
        id: 't1',
        ownerId: 'u1',
        ledgerId: 'ldg_1',
        categoryId: 'c_food',
        categoryName: '餐饮',
        type: CategoryType.expense,
        amount: 48.0,
        currency: 'CNY',
        occurredAt: '2026-12-10',
        note: '拉面',
        source: 'manual',
      ),
      TransactionModel(
        id: 't2',
        ownerId: 'u1',
        ledgerId: 'ldg_1',
        categoryId: 'c_salary',
        categoryName: '工资',
        type: CategoryType.income,
        amount: 8000.0,
        currency: 'CNY',
        occurredAt: '2026-12-01',
        note: '十二月工资',
        source: 'manual',
      ),
    ];

    await tester.pumpWidget(_wrapApp(
      TransactionSearchScreen(
        uid: 'u1',
        ledgers: sampleLedgers,
        transactions: txs,
        initialLedgerId: 'ldg_1',
        onOpenEditTx: (tx) => tapped = tx,
        firestore: _FakeFirestore(),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('search_keyword_field')), '拉面');
    await tester.pumpAndSettle();
    expect(find.text('共 1 笔'), findsOneWidget);

    await tester.tap(find.text('餐饮'));
    await tester.pumpAndSettle();
    expect(tapped?.id, 't1');
  });

  testWidgets('CategoriesScreen supports icon library selection for adding and editing categories safely', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final fakeFs = _FakeFirestore();
    await tester.pumpWidget(_wrapApp(
      Scaffold(
        body: CategoriesScreen(
          uid: 'u1',
          ledgers: sampleLedgers,
          categories: sampleCategories,
          transactions: const [],
          onOpenNewLedger: () {},
          onOpenEditLedger: (_) {},
          firestore: fakeFs,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // 1. Pick custom icon from icon library when creating a new category
    final iconPickerBtn = find.byKey(const Key('new_category_icon_picker_btn'));
    await tester.ensureVisible(iconPickerBtn);
    await tester.pumpAndSettle();
    await tester.tap(iconPickerBtn);
    await tester.pumpAndSettle();

    expect(find.text('选择分类图标与颜色'), findsOneWidget);
    await tester.tap(find.byKey(const Key('icon_opt_coffee')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('new_category_name_field')), '下午茶');
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    expect(fakeFs.createdCategories.length, 1);
    expect(fakeFs.createdCategories.first['name'], '下午茶');
    expect(fakeFs.createdCategories.first['icon'], 'coffee');

    // 2. Edit an existing category's name and icon without TextEditingController crash
    final editBtn = find.byIcon(Icons.edit_outlined).first;
    await tester.ensureVisible(editBtn);
    await tester.pumpAndSettle();
    await tester.tap(editBtn);
    await tester.pumpAndSettle();

    expect(find.text('编辑条目'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('edit_category_name_field')), '美食餐饮');
    await tester.tap(find.byKey(const Key('icon_opt_cake')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(fakeFs.updatedCategories['c_food']?['name'], '美食餐饮');
    expect(fakeFs.updatedCategories['c_food']?['icon'], 'cake');
    expect(tester.takeException(), isNull);

    // 3. Explicit iconKey overrides default inference across app
    final resolved = resolveCategoryVisual(
      '自定义杂项',
      type: CategoryType.expense,
      iconKey: 'pets',
      colorHex: '#D9822B',
    );
    expect(resolved.icon, Icons.pets_rounded);
  });

  test('AutomationService runs due monthly rules idempotently and clamps month-end days', () async {
    SharedPreferences.setMockInitialValues({});
    final service = AutomationService();
    final fakeFs = _FakeFirestore();

    final rule = RecurringRuleModel(
      id: 'auto_rent',
      name: '房租',
      ledgerId: 'ldg_1',
      categoryId: 'c_food',
      categoryName: '餐饮',
      type: CategoryType.expense,
      amount: 4500.0,
      currency: 'CNY',
      dayOfMonth: 31,
      note: '每月房租',
      enabled: true,
      createdAt: '2026-01-01T00:00:00Z',
    );

    // Day 31 clamps to Feb 28 in non-leap year 2026
    expect(rule.effectiveDayFor(2026, 2), 28);
    expect(rule.effectiveDayFor(2024, 2), 29);

    await service.upsertRule('u1', rule);
    final loaded = await service.loadRules('u1');
    expect(loaded.length, 1);

    // Before due day (Feb 20): should not post
    final resBefore = await service.runDueAutomations(
      uid: 'u1',
      rules: loaded,
      ledgers: sampleLedgers,
      categories: sampleCategories,
      existingTransactions: const [],
      firestore: fakeFs,
      now: DateTime(2026, 2, 20),
    );
    expect(resBefore.triggeredRules, isEmpty);
    expect(fakeFs.createdTxs, isEmpty);

    // On due day (Feb 28): posts once
    final resDue = await service.runDueAutomations(
      uid: 'u1',
      rules: resBefore.updatedRules,
      ledgers: sampleLedgers,
      categories: sampleCategories,
      existingTransactions: const [],
      firestore: fakeFs,
      now: DateTime(2026, 2, 28),
    );
    expect(resDue.triggeredRules.length, 1);
    expect(fakeFs.createdTxs.length, 1);
    expect(fakeFs.createdTxs.first['occurredAt'], '2026-02-28');
    expect(fakeFs.createdTxs.first['source'], 'manual');

    // Calling again in same month (even with stale rule state): idempotent, no duplicate!
    final resAgain = await service.runDueAutomations(
      uid: 'u1',
      rules: loaded,
      ledgers: sampleLedgers,
      categories: sampleCategories,
      existingTransactions: const [],
      firestore: fakeFs,
      now: DateTime(2026, 2, 28),
    );
    expect(resAgain.triggeredRules, isEmpty);
    expect(fakeFs.createdTxs.length, 1);

    // One-tap 立即记一笔 creates a new manual tx immediately
    await service.runRuleNow(
      uid: 'u1',
      rule: rule,
      ledgers: sampleLedgers,
      categories: sampleCategories,
      firestore: fakeFs,
      now: DateTime(2026, 2, 28),
    );
    expect(fakeFs.createdTxs.length, 2);
  });

  test('buildTransactionsCsvBytes outputs UTF-8 BOM and properly escapes commas/quotes/newlines', () {
    const txs = [
      TransactionModel(
        id: 'tx_csv_1',
        ownerId: 'u1',
        ledgerId: 'ldg_1',
        categoryId: 'c_food',
        categoryName: '餐饮',
        type: CategoryType.expense,
        amount: 68.5,
        currency: 'CNY',
        occurredAt: '2026-12-15',
        note: '火锅, "微辣"\n加牛肉',
        source: 'manual',
      ),
    ];

    final bytes = buildTransactionsCsvBytes(
      transactions: txs,
      ledgers: sampleLedgers,
    );
    // Exact UTF-8 BOM prefix
    expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);

    final decoded = utf8.decode(bytes.sublist(3));
    expect(decoded, startsWith('日期,账本,收支类型,分类,金额,币种,备注,来源'));
    expect(decoded, contains('2026-12-15,回国工作,支出,餐饮,68.50,CNY,"火锅, ""微辣""\n加牛肉",手动/模板'));
  });

  testWidgets('Redesigned QuickAddSheet keypad calculates and saves with 再记一笔', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final fakeFs = _FakeFirestore();
    await tester.pumpWidget(_wrapApp(
      QuickAddSheet(
        uid: 'u1',
        ledgers: sampleLedgers,
        categories: sampleCategories,
        defaultLedgerId: 'ldg_1',
        editingTx: null,
        firestore: fakeFs,
        apiService: ApiService(),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('4'));
    await tester.tap(find.text('5'));
    await tester.tap(find.text('+'));
    await tester.tap(find.text('1'));
    await tester.tap(find.text('5'));
    await tester.pumpAndSettle();

    // Pending arithmetic displays '=' on the confirm key
    expect(find.text('='), findsOneWidget);
    await tester.tap(find.text('='));
    await tester.pumpAndSettle();
    expect(find.text('¥ 60'), findsOneWidget);

    // Tap 再记一笔 saves and stays open with reset amount
    await tester.tap(find.text('再记一笔'));
    await tester.pumpAndSettle();
    expect(fakeFs.createdTxs.length, 1);
    expect(fakeFs.createdTxs.first['amount'], 60.0);
    expect(find.text('¥ 0.00'), findsOneWidget);
  });
}


