// Firestore security rules tests. Run on the emulator:
//   firebase emulators:exec --only firestore --project demo-finflow \
//     "npm --prefix tool/rules_test test"
import { after, before, beforeEach, describe, test } from 'node:test';
import { readFileSync } from 'node:fs';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { deleteDoc, doc, getDoc, setDoc, updateDoc } from 'firebase/firestore';

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-finflow',
    firestore: {
      rules: readFileSync(new URL('../../../firestore.rules', import.meta.url), 'utf8'),
    },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
});

const alice = () => env.authenticatedContext('alice').firestore();
const bob = () => env.authenticatedContext('bob').firestore();
const nobody = () => env.unauthenticatedContext().firestore();

const tx = (overrides = {}) => ({
  id: 't1',
  amount: 250.5,
  category: 'Groceries',
  bucket: 'needs',
  account_id: 'bank',
  date: '2026-11-05T10:00:00.000',
  note: '',
  payee: 'Shop',
  is_recurring: 0,
  ref_id: '',
  to_account_id: null,
  ...overrides,
});

const account = (overrides = {}) => ({
  id: 'bank',
  name: 'HDFC Savings',
  type: 'bank',
  balance: 1000,
  opening_balance: 1000,
  credit_limit: 0,
  card_due_date: '',
  color_hex: '#1E1E1E',
  card_last4: '',
  ...overrides,
});

// Writes data as an admin, bypassing the rules (sets up existing docs).
async function seed(path, data) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), path), data);
  });
}

describe('ownership', () => {
  test('a user can write and read their own transaction', async () => {
    const ref = doc(alice(), 'users/alice/transactions/t1');
    await assertSucceeds(setDoc(ref, tx()));
    await assertSucceeds(getDoc(ref));
  });

  test('another user cannot read or write it', async () => {
    await seed('users/alice/transactions/t1', tx());
    await assertFails(getDoc(doc(bob(), 'users/alice/transactions/t1')));
    await assertFails(setDoc(doc(bob(), 'users/alice/transactions/t2'), tx({ id: 't2' })));
  });

  test('signed-out requests are denied', async () => {
    await assertFails(getDoc(doc(nobody(), 'users/alice/transactions/t1')));
  });

  test('the owner can delete (Clear All Data)', async () => {
    await seed('users/alice/transactions/t1', tx());
    await assertSucceeds(deleteDoc(doc(alice(), 'users/alice/transactions/t1')));
  });
});

describe('collections', () => {
  test('unknown collections are denied', async () => {
    await assertFails(setDoc(doc(alice(), 'users/alice/secrets/x'), { a: 1 }));
    await assertFails(setDoc(doc(alice(), 'other/x'), { a: 1 }));
  });

  test('the profile document is read-only', async () => {
    await assertFails(setDoc(doc(alice(), 'users/alice'), { name: 'A' }));
  });

  test('old sms_inbox copies can be read and deleted, not written', async () => {
    await seed('users/alice/sms_inbox/s1', { message_body: 'old' });
    const ref = doc(alice(), 'users/alice/sms_inbox/s1');
    await assertSucceeds(getDoc(ref));
    await assertFails(setDoc(doc(alice(), 'users/alice/sms_inbox/s2'), { message_body: 'x' }));
    await assertSucceeds(deleteDoc(ref));
  });
});

describe('field validation', () => {
  const ref = () => doc(alice(), 'users/alice/transactions/t1');

  test('amount must be a non-negative number', async () => {
    await assertFails(setDoc(ref(), tx({ amount: '250' })));
    await assertFails(setDoc(ref(), tx({ amount: -5 })));
    await assertSucceeds(setDoc(ref(), tx({ amount: 0 })));
  });

  test('unknown fields are rejected', async () => {
    await assertFails(setDoc(ref(), tx({ hacked: true })));
  });

  test('bucket must be a known bucket', async () => {
    await assertFails(setDoc(ref(), tx({ bucket: 'luxury' })));
    await assertSucceeds(setDoc(ref(), tx({ bucket: 'transfer', to_account_id: 'card' })));
  });

  test('the id field must match the document id', async () => {
    await assertFails(setDoc(ref(), tx({ id: 'other' })));
  });

  test('required fields on create', async () => {
    const { amount, ...noAmount } = tx();
    await assertFails(setDoc(ref(), noAmount));
  });

  test('account balances may be negative, but must be numbers', async () => {
    const a = doc(alice(), 'users/alice/accounts/card');
    await assertSucceeds(
      setDoc(a, account({ id: 'card', type: 'credit_card', balance: -4200, card_last4: '5631' })),
    );
    await assertFails(setDoc(a, account({ id: 'card', type: 'savings_bond' })));
    await assertFails(setDoc(a, account({ id: 'card', card_last4: '123456' })));
  });

  test('budget doc id is category_month', async () => {
    const good = doc(alice(), 'users/alice/budgets/Groceries_2026-11');
    const budget = { category: 'Groceries', month_year: '2026-11', limit_amount: 9000, rollover_enabled: false, carried_in: 0 };
    await assertSucceeds(setDoc(good, budget));
    await assertFails(setDoc(doc(alice(), 'users/alice/budgets/Groceries'), budget));
    await assertFails(
      setDoc(doc(alice(), 'users/alice/budgets/Groceries_Nov'), { ...budget, month_year: 'Nov' }),
    );
  });

  test('monthly income doc id is its month', async () => {
    await assertSucceeds(
      setDoc(doc(alice(), 'users/alice/monthlyIncome/2026-11'), { month_year: '2026-11', salary_amount: 85000 }),
    );
    await assertFails(
      setDoc(doc(alice(), 'users/alice/monthlyIncome/2026-12'), { month_year: '2026-11', salary_amount: 85000 }),
    );
  });

  test('loans: interest rate and tenure bounds', async () => {
    const loan = {
      id: 'car', lender_name: 'HDFC', loan_amount: 500000, interest_rate: 9.5,
      tenure_months: 60, start_date: '2026-08-15', emi_amount: 10500,
      debit_account_id: 'bank', is_card_emi: false,
    };
    const l = doc(alice(), 'users/alice/loans/car');
    await assertSucceeds(setDoc(l, loan));
    await assertFails(setDoc(l, { ...loan, interest_rate: 250 }));
    await assertFails(setDoc(l, { ...loan, tenure_months: 0 }));
  });
});

describe('investments', () => {
  const base = {
    id: 'rd1', type: 'Post Office RD', name: 'PO RD', units_quantity: 1,
    purchase_price: 0, current_price: 0, date_purchased: '2026-01-10',
  };
  const ref = () => doc(alice(), 'users/alice/investments/rd1');

  test('a Post Office RD with rate, tenure and paying account', async () => {
    await assertSucceeds(setDoc(ref(), {
      ...base, kind: 'po_rd', principal: null, monthly_amount: 2000,
      rate_percent: 6.7, start_date: '2026-01-10', tenure_months: 60,
      debit_account_id: 'bank', chit_value: null, prized_month: null,
      prize_amount: null, dividends: null,
    }));
  });

  test('a chit fund with a prize taken', async () => {
    await assertSucceeds(setDoc(ref(), {
      ...base, kind: 'chit', monthly_amount: 5000, tenure_months: 20,
      chit_value: 100000, prized_month: 6, prize_amount: 82000,
      dividends: 4200,
    }));
  });

  test('rates above 100% and negative amounts are rejected', async () => {
    await assertFails(setDoc(ref(), { ...base, kind: 'bank_fd', rate_percent: 250 }));
    await assertFails(setDoc(ref(), { ...base, kind: 'po_rd', monthly_amount: -1 }));
  });

  test('a mutual fund linked to its AMFI scheme code', async () => {
    await assertSucceeds(setDoc(ref(), {
      ...base, type: 'Mutual Fund', kind: 'mf', units_quantity: 152.3,
      current_price: 84.21, scheme_code: '120503',
    }));
    await assertFails(setDoc(ref(), { ...base, scheme_code: 'x'.repeat(40) }));
  });

  test('a SIP with a yearly step-up', async () => {
    await assertSucceeds(setDoc(ref(), {
      ...base, type: 'SIP', kind: 'sip', monthly_amount: 5000,
      step_up_percent: 10, scheme_code: '120503',
    }));
    await assertFails(setDoc(ref(), { ...base, kind: 'sip', step_up_percent: 500 }));
  });

  test('older market holdings without the new fields still save', async () => {
    await assertSucceeds(setDoc(ref(), { ...base, type: 'Stock', units_quantity: 10 }));
  });
});

describe('profile', () => {
  const ref = (id = 'me') => doc(alice(), `users/alice/profile/${id}`);
  const profile = (overrides = {}) => ({
    name: 'Alan',
    dob: '1998-04-12',
    occupation: 'salaried',
    married: null,
    kids: 0,
    parents_dependent: false,
    goal: null,
    city: '',
    risk: 'medium',
    ...overrides,
  });

  test('the app\'s profile document saves', async () => {
    await assertSucceeds(setDoc(ref(), profile()));
  });

  test('only the "me" document, with a real date and known risk', async () => {
    await assertFails(setDoc(ref('other'), profile()));
    await assertFails(setDoc(ref(), profile({ dob: '12/04/1998' })));
    await assertFails(setDoc(ref(), profile({ risk: 'yolo' })));
    await assertFails(setDoc(ref(), profile({ kids: 99 })));
    await assertFails(setDoc(ref(), profile({ salary: 1 })));
  });

  test('others cannot read it', async () => {
    await seed('users/alice/profile/me', profile());
    await assertFails(getDoc(doc(bob(), 'users/alice/profile/me')));
  });
});

describe('merge writes the app makes', () => {
  test('soft delete marks a document deleted', async () => {
    await seed('users/alice/transactions/t1', tx());
    const ref = doc(alice(), 'users/alice/transactions/t1');
    const now = new Date().toISOString();
    await assertSucceeds(
      setDoc(ref, { deleted: true, deleted_at: now, updated_at: now }, { merge: true }),
    );
    await assertFails(setDoc(ref, { deleted: 'yes' }, { merge: true }));
  });

  test('closing an account', async () => {
    await seed('users/alice/accounts/bank', account());
    await assertSucceeds(
      setDoc(doc(alice(), 'users/alice/accounts/bank'), { closed: true }, { merge: true }),
    );
  });

  test('older documents with extra fields can still be updated', async () => {
    await seed('users/alice/accounts/bank', account({ legacy_field: 'x' }));
    await assertSucceeds(
      updateDoc(doc(alice(), 'users/alice/accounts/bank'), { name: 'Renamed' }),
    );
    // But a write can't add new unknown fields.
    await assertFails(
      updateDoc(doc(alice(), 'users/alice/accounts/bank'), { another: 1 }),
    );
  });

  test('a delete marker alone cannot create a document', async () => {
    await assertFails(
      setDoc(doc(alice(), 'users/alice/transactions/ghost'), { deleted: true }, { merge: true }),
    );
  });
});
