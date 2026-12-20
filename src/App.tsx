import { useEffect, useRef, useState } from 'react';
import { onAuthStateChanged, signOut, type User } from 'firebase/auth';
import { collection, onSnapshot, query, where } from 'firebase/firestore';
import { BarChart3, MapPin, Settings } from 'lucide-react';
import { auth, db, handleFirestoreError, OperationType } from './lib/firebase';
import {
  ensureUserProfile,
  seedStarterCategories,
  seedStarterLedger,
} from './lib/firestoreService';
import type { Category, Ledger, Transaction } from './types/ledger';
import { ErrorBoundary } from './components/ErrorBoundary';
import { AuthView } from './components/AuthView';
import { OverviewLedgerView } from './components/OverviewLedgerView';
import { CategoriesView } from './components/CategoriesView';
import { ReportView } from './components/ReportView';
import { QuickAddModal } from './components/QuickAddModal';
import { LedgerModal } from './components/LedgerModal';
import { MascotMark } from './components/CuteIcons';

type ActiveTab = 'ledger' | 'report' | 'categories';

function LedgerWorkspace() {
  const [user, setUser] = useState<User | null>(null);
  const [authReady, setAuthReady] = useState(false);

  const [ledgers, setLedgers] = useState<Ledger[]>([]);
  const [categories, setCategories] = useState<Category[]>([]);
  const [transactions, setTransactions] = useState<Transaction[]>([]);
  const [dataLoading, setDataLoading] = useState(true);
  const [ledgersLoaded, setLedgersLoaded] = useState(false);
  const [categoriesLoaded, setCategoriesLoaded] = useState(false);

  const [activeTab, setActiveTab] = useState<ActiveTab>('ledger');
  const [selectedLedgerId, setSelectedLedgerId] = useState<string>('');
  const [reportLedgerScope, setReportLedgerScope] = useState<string>('all');

  const [quickAddOpen, setQuickAddOpen] = useState(false);
  const [editingTx, setEditingTx] = useState<Transaction | null>(null);
  const [ledgerModalOpen, setLedgerModalOpen] = useState(false);
  const [editingLedger, setEditingLedger] = useState<Ledger | null>(null);

  const seededLedgerRef = useRef(false);
  const seededCatsRef = useRef(false);

  useEffect(() => {
    const unsub = onAuthStateChanged(auth, (nextUser) => {
      setUser(nextUser);
      setAuthReady(true);
      if (!nextUser) {
        setLedgers([]);
        setCategories([]);
        setTransactions([]);
        setDataLoading(false);
        setLedgersLoaded(false);
        setCategoriesLoaded(false);
        seededLedgerRef.current = false;
        seededCatsRef.current = false;
      }
    });
    return () => unsub();
  }, []);

  useEffect(() => {
    if (!authReady || !user) return;
    setDataLoading(true);

    void ensureUserProfile(user);

    const ledgersQ = query(collection(db, 'ledgers'), where('ownerId', '==', user.uid));
    const categoriesQ = query(collection(db, 'categories'), where('ownerId', '==', user.uid));
    const transactionsQ = query(collection(db, 'transactions'), where('ownerId', '==', user.uid));

    const unsubLedgers = onSnapshot(
      ledgersQ,
      (snap) => {
        const list = snap.docs.map((d) => ({
          id: d.id,
          ...(d.data() as Omit<Ledger, 'id'>),
        }));
        setLedgers(list);
        setLedgersLoaded(true);
        setDataLoading(false);
      },
      (err) => handleFirestoreError(err, OperationType.LIST, 'ledgers')
    );

    const unsubCategories = onSnapshot(
      categoriesQ,
      (snap) => {
        const list = snap.docs.map((d) => ({
          id: d.id,
          ...(d.data() as Omit<Category, 'id'>),
        }));
        setCategories(list);
        setCategoriesLoaded(true);
      },
      (err) => handleFirestoreError(err, OperationType.LIST, 'categories')
    );

    const unsubTransactions = onSnapshot(
      transactionsQ,
      (snap) => {
        const list = snap.docs.map((d) => ({
          id: d.id,
          ...(d.data() as Omit<Transaction, 'id'>),
        }));
        setTransactions(list);
      },
      (err) => handleFirestoreError(err, OperationType.LIST, 'transactions')
    );

    return () => {
      unsubLedgers();
      unsubCategories();
      unsubTransactions();
    };
  }, [authReady, user]);

  useEffect(() => {
    if (!user || !ledgersLoaded || seededLedgerRef.current) return;
    if (ledgers.length === 0) {
      seededLedgerRef.current = true;
      void seedStarterLedger(user.uid);
    }
  }, [user, ledgersLoaded, ledgers.length]);

  useEffect(() => {
    if (!user || !categoriesLoaded || seededCatsRef.current) return;
    if (categories.length === 0) {
      seededCatsRef.current = true;
      void seedStarterCategories(user.uid);
    }
  }, [user, categoriesLoaded, categories.length]);

  useEffect(() => {
    if (ledgers.length > 0 && (!selectedLedgerId || !ledgers.some((l) => l.id === selectedLedgerId))) {
      setSelectedLedgerId(ledgers[0].id);
    }
  }, [ledgers, selectedLedgerId]);

  if (!authReady) {
    return (
      <div className="min-h-screen bg-white flex flex-col items-center justify-center gap-3">
        <MascotMark className="w-14 h-14" />
        <p className="text-sm font-medium text-[#8A9099]">正在打开喵喵速记...</p>
      </div>
    );
  }

  if (!user) {
    return <AuthView />;
  }

  const defaultLedgerIdForModal =
    selectedLedgerId && ledgers.some((l) => l.id === selectedLedgerId)
      ? selectedLedgerId
      : ledgers[0]?.id ?? '';

  const navItems: Array<{ id: ActiveTab; label: string; icon: typeof MapPin }> = [
    { id: 'ledger', label: '记账', icon: MapPin },
    { id: 'report', label: '报表', icon: BarChart3 },
    { id: 'categories', label: '设置', icon: Settings },
  ];

  function openQuickAdd() {
    setEditingTx(null);
    setQuickAddOpen(true);
  }

  return (
    <div className="min-h-screen bg-white flex flex-col pb-24 md:pb-8">
      {/* Desktop Clean White Header (No top-right 记一笔 button on any page) */}
      <header className="sticky top-0 z-30 bg-white/95 backdrop-blur-md border-b border-[#F0F1F4]">
        <div className="max-w-5xl mx-auto px-4 sm:px-6 h-14 flex items-center justify-between gap-6">
          <button
            type="button"
            onClick={() => setActiveTab('ledger')}
            className="inline-flex items-center gap-2 text-base font-bold tracking-tight text-[#2B2E34] whitespace-nowrap shrink-0 cursor-pointer"
          >
            <MascotMark className="w-8 h-8" />
            <span>喵喵速记</span>
          </button>

          <nav className="hidden md:flex items-center gap-10">
            {navItems.map((item) => {
              const active = activeTab === item.id;
              return (
                <button
                  key={item.id}
                  type="button"
                  onClick={() => setActiveTab(item.id)}
                  className={`h-14 text-sm font-semibold border-b-2 transition-colors whitespace-nowrap shrink-0 cursor-pointer ${
                    active
                      ? 'border-[#F26C57] text-[#F26C57]'
                      : 'border-transparent text-[#6E7582] hover:text-[#2B2E34]'
                  }`}
                >
                  {item.label}
                </button>
              );
            })}
          </nav>

          <div className="hidden md:block w-24 shrink-0" aria-hidden="true" />
        </div>
      </header>

      {/* Main Content */}
      <main className="flex-1 w-full max-w-5xl mx-auto px-3 sm:px-6 py-4 sm:py-6">
        {activeTab === 'ledger' && (
          <OverviewLedgerView
            ledgers={ledgers}
            transactions={transactions}
            selectedLedgerId={selectedLedgerId}
            onSelectLedger={setSelectedLedgerId}
            onOpenQuickAdd={openQuickAdd}
            onOpenEditTx={(tx) => {
              setEditingTx(tx);
              setQuickAddOpen(true);
            }}
            loading={dataLoading}
          />
        )}

        {activeTab === 'report' && (
          <ReportView
            ledgers={ledgers}
            transactions={transactions}
            selectedLedgerId={reportLedgerScope}
            onSelectLedger={setReportLedgerScope}
            onOpenQuickAdd={openQuickAdd}
          />
        )}

        {activeTab === 'categories' && (
          <CategoriesView
            uid={user.uid}
            ledgers={ledgers}
            categories={categories}
            transactions={transactions}
            userEmail={user.email || ''}
            userDisplayName={user.displayName || ''}
            onOpenNewLedger={() => {
              setEditingLedger(null);
              setLedgerModalOpen(true);
            }}
            onOpenEditLedger={(ledger) => {
              setEditingLedger(ledger);
              setLedgerModalOpen(true);
            }}
            onSignOut={() => void signOut(auth)}
          />
        )}
      </main>

      {/* Mobile Floating Frosted Pill Bottom Navigation Bar (3 Tabs) */}
      <nav
        aria-label="主导航"
        className="md:hidden fixed bottom-3 left-4 right-4 z-40 rounded-full bg-white/90 backdrop-blur-md shadow-[0_8px_30px_rgba(0,0,0,0.08)] border border-[#ECEEF2] p-1.5"
      >
        <div className="grid grid-cols-3 gap-1">
          {navItems.map((item) => {
            const Icon = item.icon;
            const active = activeTab === item.id;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => setActiveTab(item.id)}
                className={`min-h-[48px] rounded-full flex flex-col items-center justify-center gap-0.5 cursor-pointer transition-colors ${
                  active ? 'bg-[#F0F2F5] text-[#F26C57]' : 'text-[#5B6270]'
                }`}
              >
                <Icon className="w-[18px] h-[18px]" strokeWidth={active ? 2.2 : 1.7} />
                <span className="text-[11px] font-semibold tracking-tight">{item.label}</span>
              </button>
            );
          })}
        </div>
      </nav>

      {/* Modals */}
      <QuickAddModal
        open={quickAddOpen}
        onClose={() => {
          setQuickAddOpen(false);
          setEditingTx(null);
        }}
        uid={user.uid}
        ledgers={ledgers}
        categories={categories}
        defaultLedgerId={defaultLedgerIdForModal}
        editingTx={editingTx}
      />

      <LedgerModal
        open={ledgerModalOpen}
        onClose={() => {
          setLedgerModalOpen(false);
          setEditingLedger(null);
        }}
        uid={user.uid}
        editingLedger={editingLedger}
        totalLedgerCount={ledgers.length}
        onCreatedOrUpdated={(id) => setSelectedLedgerId(id)}
        onDeleted={(deletedId) => {
          if (selectedLedgerId === deletedId) {
            setSelectedLedgerId(ledgers.find((l) => l.id !== deletedId)?.id ?? '');
          }
          if (reportLedgerScope === deletedId) {
            setReportLedgerScope('all');
          }
        }}
      />
    </div>
  );
}

export default function App() {
  return (
    <ErrorBoundary>
      <LedgerWorkspace />
    </ErrorBoundary>
  );
}
