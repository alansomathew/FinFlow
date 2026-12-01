import 'package:finflow/src/database/app_database.dart';
import 'package:finflow/src/features/budget/data/budget_repository.dart';
import 'package:finflow/src/features/debt/data/debt_repository.dart';
import 'package:finflow/src/features/goals/data/goals_repository.dart';
import 'package:finflow/src/features/investments/data/investments_repository.dart';
import 'package:finflow/src/features/transactions/data/transaction_repository.dart';
import 'package:finflow/src/features/transactions/domain/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repository_test_helpers.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    db = makeTestDatabase();
    container = makeTestContainer(db);
    await insertTestAccount(db, id: 'acc1', balance: 1000);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('a deleted transaction is kept, marked, and hidden', () async {
    final repo = container.read(transactionRepositoryProvider);
    await repo.addTransaction(
      TransactionModel(
        id: 'tx1',
        amount: 200,
        category: 'Shopping',
        bucket: BudgetBucket.wants,
        accountId: 'acc1',
        date: DateTime(2026, 12, 5),
        payee: 'Shop',
      ),
    );

    await repo.deleteTransaction('tx1');

    expect(await repo.getTransactions(), isEmpty);
    final row = await db.select(db.transactions).getSingle();
    expect(row.deletedAt, isNotNull);
    expect(await balanceOf(container, 'acc1'), 1000);
  });

  test('a deleted budget disappears and comes back when re-saved', () async {
    final repo = container.read(budgetRepositoryProvider);
    BudgetModel groceries(double limit) => BudgetModel(
      category: 'Groceries',
      monthYear: '2026-03',
      limitAmount: limit,
      spentAmount: 0,
    );

    await repo.saveBudget(groceries(5000));
    await repo.deleteBudget('Groceries', '2026-03');

    expect(await repo.getBudgets(monthYear: '2026-03'), isEmpty);
    expect(await repo.getAvailableMonths(), isEmpty);

    await repo.saveBudget(groceries(4000));

    final march = await repo.getBudgets(monthYear: '2026-03');
    expect(march.single.limitAmount, 4000);
    expect(await repo.getAvailableMonths(), ['2026-03']);
  });

  test('a deleted loan is kept, marked, and hidden', () async {
    final repo = container.read(debtRepositoryProvider);
    await repo.addLoan(
      LoanModel(
        id: 'loan1',
        lenderName: 'SBI',
        loanAmount: 500000,
        interestRate: 8.5,
        tenureMonths: 60,
        startDate: '2026-01-01',
        emiAmount: 10258.27,
        debitAccountId: 'acc1',
      ),
    );

    await repo.deleteLoan('loan1');

    expect(await repo.getLoans(), isEmpty);
    final row = await db.select(db.loans).getSingle();
    expect(row.deletedAt, isNotNull);
  });

  test('a deleted goal is kept, marked, and hidden', () async {
    final repo = container.read(goalsRepositoryProvider);
    await repo.saveGoal(
      GoalModel(id: 'goal1', name: 'Emergency fund', targetAmount: 100000),
    );

    await repo.deleteGoal('goal1');

    expect(await repo.getGoals(), isEmpty);
    final row = await db.select(db.goals).getSingle();
    expect(row.deletedAt, isNotNull);
  });

  test('a deleted investment is kept, marked, and hidden', () async {
    final repo = container.read(investmentsRepositoryProvider);
    await repo.addInvestment(
      InvestmentModel(
        id: 'inv1',
        type: 'Mutual Fund',
        name: 'Index Fund',
        unitsQuantity: 10,
        purchasePrice: 100,
        currentPrice: 120,
        datePurchased: '2026-01-01',
      ),
    );

    await repo.deleteInvestment('inv1');

    expect(await repo.getInvestments(), isEmpty);
    final row = await db.select(db.investments).getSingle();
    expect(row.deletedAt, isNotNull);
  });
}
