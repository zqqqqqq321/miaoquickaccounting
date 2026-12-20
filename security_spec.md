# Security Specification & Payload-First TDD

## 1. Data Invariants
1. **Strict Ownership**: Every `UserProfile`, `Ledger`, `Category`, and `Transaction` belongs to a single verified Firebase Auth user (`ownerId == request.auth.uid`, or `uid == request.auth.uid` for `users/{userId}`).
2. **PII Isolation**: `/users/{userId}` contains `email` and `shortcutToken`. Reads and writes are strictly restricted to the owning user (`userId == request.auth.uid`). Blanket `list` on `/users` is denied.
3. **Referential Integrity (Master Gate)**:
   - A `Category` cannot be created unless `ledgerId` exists in `/ledgers/{ledgerId}` and belongs to `request.auth.uid`.
   - A `Transaction` cannot be created unless both `ledgerId` (`/ledgers/{ledgerId}`) and `categoryId` (`/categories/{categoryId}`) exist, belong to `request.auth.uid`, and the category belongs to the same `ledgerId` and `type`.
4. **Temporal & Structural Integrity**:
   - `createdAt == request.time` on create; `createdAt` is immutable on update.
   - `updatedAt == request.time` on create and update.
   - All string fields have bounded `.size()` limits; `amount > 0 && amount <= 100000000`.
   - Shadow/ghost keys are blocked on create via `keys().hasOnly(...)` and on update via `affectedKeys().hasOnly(...)`.

## 2. The "Dirty Dozen" Adversarial Payloads (Must Return PERMISSION_DENIED)
1. **Unauthenticated List**: `list('/transactions')` with `auth = null`.
2. **Cross-Tenant Get**: `get('/ledgers/ledger_other')` where `ownerId != auth.uid`.
3. **PII Read Leak**: `get('/users/other_uid')` or `list('/users')` as an authenticated user.
4. **Identity Spoofing on Create**: `create('/ledgers/l1', { ownerId: 'victim_uid', ... })`.
5. **Unverified Email Write**: `create('/ledgers/l1', ...)` where `auth.token.email_verified == false`.
6. **Shadow Field Injection**: `create('/ledgers/l1', { ..., isAdmin: true })` or `update` adding `ghostKey`.
7. **Orphan Category Creation**: `create('/categories/c1', { ledgerId: 'non_existent_ledger', ... })`.
8. **Cross-Owner Category Attachment**: `create('/categories/c1', { ledgerId: 'victims_ledger', ownerId: auth.uid, ... })`.
9. **Mismatched Category/Transaction Type**: `create('/transactions/t1', { type: 'income', categoryId: 'expense_category_id', ... })`.
10. **Negative or Zero Amount**: `create('/transactions/t1', { amount: -50, ... })`.
11. **Client-Forged Timestamp**: `create('/transactions/t1', { createdAt: Timestamp(2020-01-01), ... })`.
12. **ID Poisoning**: `create('/ledgers/' + 'a'.repeat(200), ...)` or ID containing `/` or `$`.
