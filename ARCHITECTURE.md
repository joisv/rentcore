# SewaKasir Flutter App — Architecture & Guardrails

Canonical onboarding and engineering guardrail specification for the SewaKasir Flutter client (`C:/Users/VyndhyCell/Projects/sewakasir`). Any contributor or AI model MUST follow these tokens, shared utilities, and lifecycle invariants.

---

## 1. Folder Structure

```text
lib/
├── main.dart                     # Entry point, RentCoreApp, AuthRoutingGate, MainShellScreen
├── core/
│   ├── config/                   # AppConfig (build-time prod/dev base URL locking)
│   ├── constants/                # AppColors, ApiConstants, navigation_keys.dart
│   ├── models/                   # PaginatedResult, ReceiptDocumentData, ThermalPrinterModels
│   ├── network/                  # ApiClient, ApiException, IdempotentGetRetryInterceptor, network_status_provider
│   ├── providers/                # app_config_provider.dart
│   ├── services/                 # ThermalPrinterService, ThermalReceiptEscPosBuilder, QrisService, SecureTokenStorage, PrinterBluetoothDriver, AppConfigService
│   ├── theme/                    # AppTheme, AppRadius, AppTextStyles
│   ├── utils/                    # CurrencyFormatter, DateFormatter, IdempotencyHelper, InventoryFileParser, InventoryTextParser, CashSuggestionHelper, CollateralHelper, DebouncedSearchController, StringFormatter
│   └── widgets/                  # UnifiedThermalReceiptPreview, skeleton_loading.dart, spotlight_tour_overlay.dart
├── shared/
│   └── widgets/                  # Reusable UI: BranchTargetDropdown, ThermalReceiptPreviewDialog, StatusBadge, RentcoreAppBar, FloatingCapsuleDock, DockAwareScaffold, BusinessSelectorSheet, CollateralPickerSection, AirySettingsWidgets, AuthenticatedNetworkImage, UnitThumbnail, AppGateOverlay
└── features/
    ├── auth/                     # Login, Google Sign-In, authProvider, businessProvider
    ├── bookings/                 # Direct/scheduled rental, ReturnWizardScreen, ExchangeWizardScreen, RentalQueueActions, DurationAdjustmentCalculator, ReturnLateFeeCalculator
    ├── cashier/                  # FinancialHubScreen, shifts, expenses, closing summary, ledger, POS transaction detail
    ├── customers/                # Customer list, lookup, KYC identity doc, blacklist
    ├── home/                     # Dashboard KPIs, rental queue, overdue alerts
    ├── inventory/                # Asset catalog, models, rates, bulk CSV/XLSX import
    ├── notifications/            # Tenant & resignation notifications
    ├── onboarding/               # BusinessSetupWizardScreen, FeatureWalkthroughScreen
    ├── organization/             # Store settings, branches, members, PINs, rental/booking rules, resignations
    ├── payments/                 # PaymentPage, PaymentContext, PaymentRepository
    ├── printer/                  # Bluetooth/USB thermal printer settings & receipt customization
    ├── transfers/                # Inter-branch stock transfers
    └── vouchers/                 # Voucher CRUD, validation, slip printing
```

Each feature typically splits into `data/` (repositories), `domain/` or `utils/` (pure calculators/models), `providers/` (Riverpod state), and `presentation/` (screens & widgets).

---

## 2. Design System — Airy Minimalist + Cobalt Blue (60-30-10)

All UI tokens live in `lib/core/constants/app_colors.dart`, `lib/core/theme/app_theme.dart`, and `lib/core/theme/app_text_styles.dart`.

### Color Budget (`AppColors`)

| Ratio | Role | Tokens & Exact Hex |
| :--- | :--- | :--- |
| **60%** | Neutral Canvas & Surfaces | `AppColors.canvas` (`#FFFFFF`), `AppColors.surface` (`#F8FAFC`), `AppColors.hairlineBorder` (`#E2E8F0`) |
| **30%** | Obsidian Typography & Structure | `AppColors.inkPrimary` (`#0F172A`), `AppColors.inkSecondary` (`#475569`), `AppColors.inkMuted` (`#64748B`) |
| **10%** | Cobalt Blue Brand Accent | `AppColors.accent` (`#2563EB`), `AppColors.accentPressed` (`#1D4ED8`), `AppColors.accentSoft` (`#EFF6FF`), `AppColors.accentBorder` (`#BFDBFE`) |
| **Isolated** | Semantic Status Pills & Destructive Actions | `success` (`#059669`) / `successLight` (`#ECFDF5`), `warning` (`#D97706`) / `warningLight` (`#FFFBEB`), `danger` (`#DC2626`) / `dangerLight` (`#FEF2F2`) |

### Theme & Geometry Rules (`AppTheme.lightTheme`)
- **Typography:** Plus Jakarta Sans (`GoogleFonts.plusJakartaSans()`), page headers use `AppTextStyles.pageHeader` (`17px`, `w800`, `-0.3` letter spacing, `AppColors.obsidian`). Use `FontFeature.tabularFigures()` for booking codes, prices, and counters.
- **Flat Airy Surfaces:** `elevation: 0`, `scrolledUnderElevation: 0`, `surfaceTintColor: Colors.transparent`, `1px` `AppColors.hairlineBorder` borders instead of drop shadows.
- **Radii (`AppRadius`):** `badge = 6`, `control = 12`, `card = 14`, `dialog = 14`, `sheet = 16`.
- **Buttons:** Primary CTAs (`ElevatedButton`/`FilledButton`) use `AppColors.accent` (`#2563EB`) with `minHeight: 48` and `radius: 12`; secondary actions (`OutlinedButton`) use `canvas` fill + `hairlineBorder`.

### Monochrome Thermal Receipt Isolation (Strict)
Thermal receipts simulate physical black-and-white thermal paper and **MUST NOT** contain Cobalt Blue (`#2563EB`), emerald/amber/red badges, or arbitrary brand colors.
- **Single Source of Truth Model:** `ReceiptDocumentData` (`lib/core/models/receipt_document_data.dart`).
- **On-Screen Preview:** `UnifiedThermalReceiptPreview` (`lib/core/widgets/unified_thermal_receipt_preview.dart`) and `ThermalReceiptPreviewDialog` (`lib/shared/widgets/thermal_receipt_preview_dialog.dart`) — strictly monochrome (`#FFFFFF` paper, `#0F172A` primary ink, `#64748B` secondary ink, `#CBD5E1` dividers, `#E2E8F0` border).
- **ESC/POS Printer Output:** `ThermalReceiptEscPosBuilder.build(ReceiptDocumentData)` (`lib/core/services/thermal_receipt_escpos_builder.dart`) — guarantees 1:1 section order and column width (`32` cols for `58mm`, `48` cols for `80mm`) with `[CETAK ULANG]` tag when `isReprint == true`.

---

## 3. Mandatory Shared Helpers & Components (Reuse — Do Not Reimplement)

| Purpose | Symbol | Exact Path |
| :--- | :--- | :--- |
| Currency format/parse (`Rp 100.000`, dot separators, negative-safe) | `CurrencyFormatter.format`, `.formatNumber`, `.parse` | `lib/core/utils/currency_formatter.dart` |
| Indonesian dates, single-parse local time, ISO-8601 with offset | `DateFormatter.parseLocal`, `.formatIsoWithOffset`, `.formatIndonesianShort`, `.formatIndonesianRange`, `.formatReportDateLabel`, `.formatFull`, `.formatShort` | `lib/core/utils/date_formatter.dart` |
| CSV & XLSX bulk inventory import (10MB cap, zip-bomb bounded) | `InventoryFileParser.parseBytes`, `.parseCsv`, `.parseXlsxBytes`, `.buildSimpleXlsxBytes` | `lib/core/utils/inventory_file_parser.dart` |
| Net rental paid (excludes `void`/`penalty`, subtracts `refund`/outflow) | `calculateNetRentalPaid`, `calculateBookingRemainingBalance` | `lib/features/bookings/utils/duration_adjustment_calculator.dart` |
| Duration extension/reduction proration, voucher & refund math | `DurationAdjustmentCalculator` | `lib/features/bookings/utils/duration_adjustment_calculator.dart` |
| 4-step cascading late-fee policy preview & waiver math | `ReturnLateFeeCalculator.calculate` | `lib/features/bookings/domain/return_late_fee_calculator.dart` |
| ESC/POS receipt byte generation | `ThermalReceiptEscPosBuilder.build` | `lib/core/services/thermal_receipt_escpos_builder.dart` |
| Centralized error message extraction (Indonesian UX messages) | `ApiClient.extractErrorMessage`, `ApiException` | `lib/core/network/api_client.dart` |
| RFC 4122 UUID v4 idempotency key generator | `IdempotencyHelper.generateUuidV4` | `lib/core/utils/idempotency_helper.dart` |
| Storage/media URL normalization (rewrites stale local dev hosts) | `ApiConstants.resolveMediaUrl` | `lib/core/constants/api_constants.dart` |
| Post-transaction Riverpod provider invalidation | `RentalQueueActions.invalidatePostTransactionProviders`, `.invalidatePostTransactionProvidersWithContainer` | `lib/features/bookings/presentation/rental_queue_actions.dart` |
| Consolidated-mode required branch picker for write forms | `BranchTargetDropdown` | `lib/shared/widgets/branch_target_dropdown.dart` |
| Client-side turnaround gap conflict check | `checkTurnaroundBufferConflict` | `lib/features/bookings/presentation/widgets/direct_rental_helpers.dart` |

---

## 4. Riverpod, Networking & Navigation Lifecycle Invariants

1. **Async `mounted` & Disposed `WidgetRef` Safety:**
   - Guard every `Navigator.pop`, `Navigator.push`, `setState`, and `ScaffoldMessenger.of(context)` after an `await` with `if (!mounted) return;` (in `State`) or `if (!context.mounted) return;` (in static helpers/callbacks).
   - Never capture a `WidgetRef` from a modal/sheet caller that may unmount before an async flow finishes. Capture `Navigator.of(context)` and `ProviderScope.containerOf(context, listen: false)` up front, then call `RentalQueueActions.invalidatePostTransactionProvidersWithContainer(container)` (see `RentalQueueActions.handleHandoverUnit` in `lib/features/bookings/presentation/rental_queue_actions.dart`).
2. **Post-Transaction Provider Invalidation:**
   - Every mutation affecting bookings, returns, handovers, exchanges, payments, shifts, or inventory MUST call `RentalQueueActions.invalidatePostTransactionProviders(ref)` (which invalidates `bookingsListProvider`, `dashboardQueueBookingsProvider`, `dashboardKpiProvider`, `inventoryListProvider`, `readyAssetsProvider`, `closingSummaryProvider`, `cashierBookingsProvider`, `currentShiftProvider`, and `currentShiftByBranchProvider`).
3. **Sticky Per-Attempt `X-Idempotency-Key`:**
   - For critical mutations (booking submit, payment, return, exchange, duration adjust, expense, shift close, void, bulk import, transfer), store the key in widget/controller state: `_attemptKey ??= IdempotencyHelper.generateUuidV4()`.
   - Reuse the **exact same key** if the user retries after a network timeout; clear/rotate it only after a confirmed `2xx` response or when starting a brand-new user action. Never generate a fresh UUID inside a retry loop.
4. **`X-Branch-Id` vs `allBranches` Header Behavior (`lib/core/network/api_client.dart`):**
   - `ApiClient` automatically injects `Authorization`, `X-Business-Id`, and `X-Branch-Id` (from `SharedPreferences` `active_branch_id`).
   - For **Owner consolidated reads** (`allBranches: true`), repositories MUST pass `options: Options(headers: {'X-Branch-Id': ''})` AND query param `all_branches: 1`. `ApiClient` recognizes the empty `X-Branch-Id`, sets `extra['_omit_branch_header'] = true`, and strips `X-Branch-Id` from the request.
   - For **writes while `businessState.isConsolidated == true`**, the form MUST display `BranchTargetDropdown` and send an explicit numeric `branch_id` (and matching `X-Branch-Id` header override) — never rely on backend fallback.
5. **Auth Bootstrap Gate (`lib/main.dart`):**
   - `AuthRoutingGate` only shows the bootstrap splash while initial session/business/onboarding state loads. Never unmount `MainShellScreen` during background refreshes or profile/password updates.
6. **GET-Only Auto-Retry:**
   - `IdempotentGetRetryInterceptor` retries only `GET` requests (max 2 retries, `1s -> 2s` or `Retry-After`) on `429`/`502`/`503`/timeouts/socket errors. Mutating requests (`POST`/`PUT`/`PATCH`/`DELETE`) are never auto-retried.

---

## 5. Forbidden Anti-Patterns Checklist

- **DO NOT** hardcode raw hex colors (`Color(0xFF...)`) when an `AppColors` token exists, or put Cobalt Blue / semantic colors inside thermal receipt widgets (`UnifiedThermalReceiptPreview`).
- **DO NOT** write ad-hoc currency regexes, `DateFormat` wrappers, or manual `DateTime.parse(...).toUtc().toLocal()` double-shifts — always use `CurrencyFormatter` and `DateFormatter`.
- **DO NOT** compute paid totals by summing all `booking['payments']` blindly — always use `calculateNetRentalPaid` (which excludes `void`/`penalty` and subtracts `refund`/outflows).
- **DO NOT** call `ref.read(...)` / `ref.invalidate(...)` on a `WidgetRef` after a bottom sheet or route has popped; use a captured `ProviderContainer`.
- **DO NOT** call `Navigator.pop(context)` after an `await` without `if (!context.mounted) return;`.
- **DO NOT** omit `BranchTargetDropdown` on branch-scoped write forms when `businessState.isConsolidated` is `true`, or silently pick `activeBranches.first` without explicit user selection.
- **DO NOT** pass `all_branches=1` while leaving `X-Branch-Id` populated with a branch ID — always clear it with `Options(headers: {'X-Branch-Id': ''})`.
- **DO NOT** generate a new `X-Idempotency-Key` on retry of the same user submission, or display raw `DioException` strings instead of `ApiClient.extractErrorMessage(e)`.
- **DO NOT** skip `flutter analyze` or `flutter test` before finishing a task.
