import '../models/isp_billing.dart';
import '../models/isp_customer_mutations.dart';
import '../models/isp_customers.dart';
import '../models/isp_dashboard.dart';
import '../models/isp_due.dart';
import '../models/isp_expenses.dart';
import '../models/isp_finance.dart';
import '../models/isp_payments.dart';
import '../models/isp_record_payment.dart';
import '../models/isp_reports.dart';
import '../models/isp_staff.dart';
import '../models/platform_plan_subscriptions.dart';
import '../models/platform_staff_directory.dart';
import '../models/platform_settings.dart';
import '../models/platform_tenants.dart';
import '../models/models.dart';
import '../models/portal_models.dart';
import '../models/workspace_account.dart';

/// Implement this boundary with the ISP's authenticated API client.
/// Never embed admin credentials or gateway/router secrets here.
abstract class PortalService {
  /// Clear persisted credentials before attempting remote session revocation.
  Future<void> signOut();
  Future<void> authenticate(String identity, String password);

  /// Mobile-number sign-in: sends an SMS code (same answer for every number).
  Future<void> requestLoginOtp(String phone);

  /// Verifies the SMS code and opens the session for whatever the number is
  /// (super admin, ISP admin/staff or customer).
  Future<void> authenticateWithOtp(String phone, String code);

  /// A signed-in customer changes their own mobile number: a code is sent to
  /// the NEW number, and the number changes only after the code is confirmed.
  Future<void> requestPhoneChange(String phone);
  Future<void> confirmPhoneChange(String code);
  Future<void> resetPassword(String identity);
  Future<DashboardData> dashboard();
  Future<Customer> profile();
  Future<Plan> currentPackage();
  Future<List<Plan>> packages();
  Future<String> requestPackageChange(String packageId);
  Future<Bill> currentBill();
  Future<List<Invoice>> bills();
  Future<List<Payment>> payments();
  Future<PaymentSession> requestPayment(PaymentRequest request);
  Future<Usage> usage();
  Future<List<SupportTicket>> tickets();
  Future<TicketDetail> ticket(String id);
  Future<void> replyToTicket(String id, String message);
  Future<String> createTicket(TicketDraft draft);
  Future<List<MaintenanceNotice>> maintenance();
  Future<List<NotificationItem>> notifications();
  Future<void> markRead(String id);
  Future<void> markAllRead();
  Future<List<Offer>> offers();
  Future<String> claimOffer(String id);
  Future<List<ServiceRequest>> serviceRequests();
  Future<String> createServiceRequest(String type, String description);
  Future<ReferralInfo?> referral();
  Future<EquipmentInfo?> equipment();
  Future<SupportConfiguration> configuration();
  Future<String> requestConnection(NewConnectionDraft draft);
  Future<List<ConnectionRequest>> connectionRequests();
  Future<void> updateProfile(ProfileUpdate update);
  Future<void> changePassword(String current, String next);
  Future<void> updateNotificationPreferences(bool enabled);
  Future<void> requestAccountDeletion(String reason);
  Future<Uri> documentUrl(String id, {required bool receipt});
  Future<String> uploadAttachment(List<int> bytes, String filename);
  Future<void> equipmentAction(String action, {String? newPassword});

  /// Read-only ISP staff ticket inbox. Tenant and support permission are
  /// resolved by the authenticated service context; callers cannot choose a
  /// tenant id.
  Future<List<SupportTicket>> loadIspSupportTickets();
  Future<TicketDetail> loadIspSupportTicket(String ticketId);

  /// Tenant-scoped ISP workspace dashboard aggregated in the service layer.
  /// Fails closed when the session is not an admitted tenant-bound ISP
  /// workspace member.
  Future<IspDashboardSnapshot> loadIspDashboard();

  /// One bounded, server-side filtered page of the tenant's customers.
  /// Fails closed without a verified tenant-bound ISP workspace member.
  Future<IspCustomerPage> loadIspCustomers(IspCustomerQuery query);

  /// One customer's detail, verified against BOTH the customer id and the
  /// authenticated tenant (an id from another tenant fails closed).
  Future<IspCustomerDetail> loadIspCustomerDetail(String customerId);

  /// Customer- and tenant-scoped rolling traffic/session history from the
  /// authenticated integration API. The backend remains the permission gate.
  Future<Map<String, dynamic>> loadCustomerTrafficHistory(
    String customerId, {
    String? cursor,
    String? month,
    String? from,
    String? to,
  });

  /// One bounded, server-side filtered page of the tenant's invoices.
  /// Fails closed without a verified tenant-bound ISP workspace member
  /// holding the `billing.view` permission.
  Future<IspInvoicePage> loadIspInvoices(IspInvoiceQuery query);

  /// One invoice's detail, verified against BOTH the invoice id and the
  /// authenticated tenant (an id from another tenant fails closed).
  Future<IspInvoiceDetail> loadIspInvoiceDetail(String invoiceId);

  /// One bounded, server-side filtered page of the tenant's payments.
  /// Fails closed without a verified tenant-bound ISP workspace member
  /// holding the `payments.view` permission.
  Future<IspPaymentPage> loadIspPayments(IspPaymentQuery query);

  /// One payment's detail, verified against BOTH the payment id and the
  /// authenticated tenant (an id from another tenant fails closed).
  Future<IspPaymentDetail> loadIspPaymentDetail(String paymentId);

  /// One bounded, server-side filtered page of the tenant's due invoices
  /// for the collections workspace (settled and non-collectible invoices
  /// excluded). Fails closed without a verified tenant-bound ISP workspace
  /// member holding the `billing.view` permission.
  Future<IspDuePage> loadIspDues(IspDueQuery query);

  /// Records one manual collection against a tenant invoice through the
  /// atomic `record_tenant_payment` RPC: the invoice and customer are
  /// re-verified and the amount re-validated INSIDE that server
  /// transaction, and every result is a typed [RecordPaymentResult] — raw
  /// backend errors are never surfaced. Fails closed without a verified
  /// tenant-bound ISP workspace member holding the `payments.create`
  /// permission.
  Future<RecordPaymentResult> recordPayment(RecordPaymentRequest request);

  /// Creates one customer in the authenticated tenant through the atomic
  /// `create_tenant_customer` RPC: every field and the package link are
  /// re-validated INSIDE that server transaction, the tenant id comes from
  /// the caller's membership (never from the client), and every outcome is
  /// a typed [CustomerMutationResult] — raw backend errors are never
  /// surfaced. Fails closed without a verified tenant-bound ISP workspace
  /// member holding the `customers.create` permission.
  Future<CustomerMutationResult> createCustomer(CustomerMutationDraft draft);

  /// Edits ONE tenant customer's profile fields through the atomic
  /// `update_tenant_customer` RPC (row locked FOR UPDATE, tenant-scoped).
  /// Status, user_id, tenant_id and created_at are never part of this
  /// mutation — service status moves only through [setCustomerStatus].
  Future<CustomerMutationResult> updateCustomer(
    String customerId,
    CustomerMutationDraft draft,
  );

  /// Changes one tenant customer's service status through the REUSED
  /// `set_customer_service_status` RPC (migration 202610060013): the same
  /// `can_manage('customers')`, feature, read-only and tenant gates plus
  /// the audit trigger apply. This changes the service status only —
  /// billing and payment history are never altered.
  Future<CustomerMutationResult> setCustomerStatus(
    String customerId,
    String status,
  );

  /// All packages of the authenticated tenant for the customer form's
  /// package picker (empty when the packages feature is off — the field
  /// is optional server-side, so nothing is ever fabricated).
  Future<List<Plan>> loadIspPackages();

  /// Available packages for the ISP Packages workspace. This checks the
  /// distinct `packages.view` staff grant.
  Future<List<Plan>> loadTenantPackages();

  /// One bounded, server-side filtered page of the tenant's staff through
  /// the SECURITY DEFINER `tenant_staff_list` RPC (tenant always derived
  /// from the caller's membership). Fails closed without a verified
  /// tenant-bound ISP workspace member holding `staff.view`.
  Future<IspStaffPage> loadIspStaff(IspStaffQuery query);

  /// One staff member resolved from the same authorized list (bounded,
  /// tenant-pinned): an id that is not part of the caller's tenant fails
  /// closed with a not-found [PortalFailure] — existence never leaks.
  Future<IspStaffSummary> loadIspStaffDetail(String staffId);

  /// Adds/invites one staff member through the atomic `add_tenant_staff`
  /// RPC: the identity must already be a verified, unassigned My ISP
  /// account (NO password is ever collected), the tenant comes from the
  /// caller's membership, and every outcome is a typed
  /// [StaffMutationResult]. Fails closed without `staff.manage`.
  Future<StaffMutationResult> addTenantStaff(StaffInviteDraft draft);

  /// Updates ONE member's permission set through the atomic
  /// `update_tenant_staff_permissions` RPC (self, owner, cross-tenant and
  /// beyond-authority targets refused server-side).
  Future<StaffMutationResult> updateStaffPermissions(
    String staffId,
    Set<String> permissions,
  );

  /// Enables/disables ONE member through the atomic
  /// `set_tenant_staff_status` RPC — the membership AND profile flip
  /// together, so a disabled member fails closed on the next backend call.
  Future<StaffMutationResult> setStaffStatus(
    String staffId, {
    required bool enabled,
  });

  // ---------------------------------------------------------------------
  // Phase 16: tenant-scoped reports. Every call aggregates SERVER-SIDE
  // inside one SECURITY DEFINER RPC (bounded rows + exact totals), so the
  // client never downloads production rows to compute a KPI. The tenant
  // always comes from the caller's membership — report signatures carry no
  // tenant parameter. Fails closed without a verified tenant-bound ISP
  // workspace member holding `reports.view`.
  // ---------------------------------------------------------------------

  /// Collected money in the half-open range [range) (failed-set excluded,
  /// the dashboard's exact rule) with method breakdown, daily trend and a
  /// bounded 50-row preview.
  Future<IspCollectionReport> loadIspCollectionReport(IspReportRange range);
  Future<IspReportsOverview> loadIspReportsOverview(IspReportRange range);
  Future<IspCollectionPage> loadIspCollectionPage(IspCollectionPageQuery query);

  /// Point-in-time outstanding balances as of the client's local today:
  /// totals, age buckets (all/due today/overdue/7+/30+) and a bounded
  /// preview. Settled and non-collectible invoices are never counted.
  Future<IspDueReport> loadIspDueReport({String filter = 'all'});

  /// Customer status totals, customers created inside [range) and the
  /// package distribution / growth series for the same window.
  Future<IspCustomerReport> loadIspCustomerReport(IspReportRange range);

  /// Invoice money states for invoices billed in [range) (billed / paid /
  /// partial / unpaid / overdue, collected against invoices and the
  /// remaining balance), evaluated as of the client's local today.
  Future<IspBillingReport> loadIspBillingReport(IspReportRange range);

  /// Payment states in the half-open range [range): collected vs failed,
  /// method / status / collector breakdowns and a bounded row preview.
  Future<IspPaymentReport> loadIspPaymentReport(IspReportRange range);

  /// Snapshot of package distribution: active customers per package, share
  /// and the safely derived monthly recurring (price x active customers).
  Future<IspPackageReport> loadIspPackageReport();

  /// The optional staff activity report: audit rows inside [range) plus
  /// actor/action summaries (bounded preview, 50 rows).
  Future<IspActivityReport> loadIspActivityReport(IspReportRange range);

  // ---------------------------------------------------------------------
  // Phase 16 (platform): the Super Admin Reports overview. Platform-wide
  // aggregates from `platform_read('overview')` plus the optional
  // `platform_automation_health()` roll-up — NO tenant parameter, NO
  // tenant rows. Fails closed without a resolved super-admin context
  // holding `reports.view`; the backend `require_platform_permission`
  // gate stays the real boundary.
  // ---------------------------------------------------------------------

  Future<PlatformReportOverview> loadPlatformReportOverview();

  /// Read one server-filtered platform tenant page. The caller supplies
  /// search/status/page only; authorization is rechecked by the service and
  /// backend on every request.
  Future<PlatformTenantPage> loadPlatformTenants(PlatformTenantQuery query);

  /// Read one tenant detail through `platform_read('tenant')` after validating
  /// the identifier and current platform `tenants` permission.
  Future<PlatformTenantDetail?> loadPlatformTenantDetail(String tenantId);

  /// Read one server-paged platform plan catalog page (exact `plans` grant).
  Future<PlatformPlanPage> loadPlatformPlans(PlatformPlansQuery query);

  /// Read one server-paged platform subscription page (exact `subscriptions`
  /// grant). The optional upcoming filter is the only non-page filter exposed.
  Future<PlatformSubscriptionPage> loadPlatformSubscriptions(
    PlatformSubscriptionsQuery query,
  );

  /// Read the owner-only platform staff directory through the existing
  /// `platform_staff_list` RPC. No staff-management grant exists.
  Future<List<PlatformStaffSummary>> loadPlatformStaffDirectory();

  /// Read allowlisted platform settings through the `settings` grant and
  /// existing `platform_read('settings')` RPC.
  Future<PlatformSettingsSnapshot?> loadPlatformSettings();

  // ---------------------------------------------------------------------
  // Phase 17: tenant-scoped Income & Expense bookkeeping. Every read and
  // write runs through ONE gated SECURITY DEFINER RPC — the expense tables
  // are revoked from the API roles — so the staff permission catalog is
  // actually enforced server-side. The tenant always comes from the
  // caller's membership; no expense signature carries a tenant parameter.
  // Reads fail closed without `expenses.view`, writes without
  // `expenses.create` / `expenses.edit` (admins are admitted by role).
  // ---------------------------------------------------------------------

  /// One bounded, server-side filtered page of expenses with the EXACT
  /// total for the active filters (search / category / method / status /
  /// optional window — never client-scanned).
  Future<IspExpensePage> loadIspExpenses(IspExpenseQuery query);

  /// Expense categories of this tenant (active only by default; archived
  /// rows appear only when explicitly requested).
  Future<List<IspExpenseCategory>> loadIspExpenseCategories({
    bool includeArchived = false,
  });

  /// Expense side of the P&L: exact ACTIVE totals for the half-open range
  /// with category / method / day slices and a bounded 50-row preview.
  /// Voided rows are excluded everywhere — they are not money.
  Future<IspExpenseReport> loadIspExpenseReport(IspReportRange range);

  /// Create or edit ONE expense in a single atomic RPC (`p_id` null =
  /// create). Validation runs on both sides; every outcome is a typed
  /// result, never an exception for a business failure.
  Future<ExpenseMutationResult> saveExpense(ExpenseDraft draft);

  /// Move ONE expense to `void` (never a delete): it leaves every total
  /// while the row and its audit trail stay. Repeating it is a no-op.
  Future<ExpenseMutationResult> voidExpense(String expenseId);

  /// Create (draft without id) or edit/archive ONE category.
  Future<ExpenseMutationResult> saveExpenseCategory(ExpenseCategoryDraft draft);

  // ---------------------------------------------------------------------
  // Phase 17: the tenant Finance workspace (accounts, income books, the
  // approval decision, the true P&L and the read-only transaction
  // journal). Every call is ONE gated SECURITY DEFINER RPC from
  // migration 202610090002/0003 — the finance tables are revoked from
  // the API roles, so there is no table fallback to drift into. The
  // tenant always comes from the caller's membership; no signature
  // carries a tenant parameter. Reads fail closed with the exact gate
  // (`finance_view_tenant` / `require_expenses` / `require_reports`),
  // infrastructure writes without owner/admin authority, and every
  // write returns a typed result — never an exception for a business
  // failure.
  // ---------------------------------------------------------------------

  /// One call that tells the finance UI what this staff member may see and
  /// do (`tenant_finance_context`). Presentation only — every list RPC
  /// re-checks the same grants inside PostgreSQL regardless.
  Future<IspFinanceContext> loadIspFinanceContext();

  /// The tenant's finance accounts (`tenant_finance_accounts`): derived
  /// balances straight from the backend's posting path — the client never
  /// recomputes one.
  Future<List<IspFinanceAccount>> loadIspFinanceAccounts({
    bool includeArchived = false,
  });

  /// Create/edit ONE finance account (`tenant_finance_account_save`) —
  /// owner/admin authority only, enforced server-side AND refused before
  /// any call client-side.
  Future<AccountMutationResult> saveFinanceAccount(FinanceAccountDraft draft);

  /// The tenant-local approval policy (`tenant_finance_settings`) —
  /// owner/admin only; Platform Super Admin is never involved.
  Future<AccountMutationResult> setExpenseApprovalRequired({
    required bool required,
  });

  /// Income categories of this tenant (active only by default).
  Future<List<IspIncomeCategory>> loadIspIncomeCategories({
    bool includeArchived = false,
  });

  /// Create (draft without id) or edit/archive ONE income category.
  Future<IncomeMutationResult> saveIncomeCategory(IncomeCategoryDraft draft);

  /// One bounded, server-side filtered page of income with the EXACT total
  /// for the active filters (`tenant_income_list`).
  Future<IspIncomePage> loadIspIncomes(IspIncomeQuery query);

  /// Create or edit ONE income entry in a single atomic RPC
  /// (`tenant_income_save`): the create posts to the account exactly once,
  /// an edit posts signed adjustments — history is never rewritten.
  Future<IncomeMutationResult> saveIncome(IncomeDraft draft);

  /// Move ONE income entry to `void` (never a delete): one compensating
  /// posting, then frozen. Repeating it is a no-op success.
  Future<IncomeMutationResult> voidIncome(String incomeId);

  /// The TRUE tenant P&L (`tenant_pnl_report`): server-side income,
  /// posted-expense and net aggregates with category and day breakdowns
  /// for the half-open range — the client never composes a balance from a
  /// partial row set.
  Future<IspPnlReport> loadIspPnlReport(IspReportRange range);

  /// Approve or reject ONE pending expense (`tenant_expense_approve`):
  /// approval posts the deduction exactly once, rejection never posts, and
  /// a repeated decision reports the existing outcome without moving money.
  /// Requires `expenses.approve` (or owner/admin authority).
  Future<ApprovalMutationResult> decideExpense(
    String expenseId, {
    required ExpenseDecision decision,
    String? note,
  });

  /// One page of the read-only transaction journal: authorized income and
  /// expense rows merged date-descending with exact combined totals.
  /// Requires BOTH `income.view` and `expenses.view` for
  /// [IspLedgerScope.all] (a partial journal would be dishonest).
  Future<IspLedgerPage> loadIspLedger(IspLedgerQuery query);

  // ---------------------------------------------------------------------
  // M04: workspace account surfaces. Only existing backend contracts are
  // implemented; unavailable features throw [BackendContractMissing] with
  // the exact contract the backend must add — never a fabricated result.
  // ---------------------------------------------------------------------

  /// Tenant business profile (`tenants` row read under RLS). Editing is
  /// offered only to owner/admin, matching `save_isp_profile`.
  Future<TenantBusinessProfile> loadTenantBusinessProfile();
  Future<void> saveTenantBusinessProfile(TenantBusinessProfile profile);

  /// Platform account identity from the existing `platform_access_context`
  /// RPC (name, role, grants).
  Future<PlatformAccount> loadPlatformAccount();

  /// Tenant-staff notification inbox (`staff_notification_inbox`). Rows are
  /// the caller's own staff recipients only; customer recipients are never
  /// reused. Requires `notifications.view` (owner/admin implicitly).
  Future<List<TenantNotification>> loadTenantNotifications();
  Future<void> markTenantNotificationRead(String id);
  Future<void> markTenantNotificationUnread(String id);

  /// The signed-in tenant staff member's own name/phone via
  /// `staff_self_profile`. Platform identities have no tenant staff row and
  /// keep the read-only display.
  Future<StaffSelfProfile> loadStaffSelfProfile();
  Future<void> saveStaffSelfProfile(String name, String phone);
}

/// A screen-renderable statement that the backend contract does not exist yet.
/// The message names the capability, never customer data or internals.
class BackendContractMissing implements Exception {
  const BackendContractMissing(this.capability);
  final String capability;
  @override
  String toString() => 'BackendContractMissing($capability)';
}

class ServiceUnavailable implements Exception {
  const ServiceUnavailable();
}

/// Fails closed. No fabricated records, mutations, successful payments or URLs.
class UnconnectedPortalService implements PortalService {
  @override
  Future<void> replyToTicket(String id, String message) =>
      Future.error(const ServiceUnavailable());
  @override
  Future<void> signOut() async {}
  @override
  Future<void> authenticate(String identity, String password) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<void> requestLoginOtp(String phone) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<void> authenticateWithOtp(String phone, String code) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<void> requestPhoneChange(String phone) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<void> confirmPhoneChange(String code) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<void> resetPassword(String identity) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<DashboardData> dashboard() =>
      Future<DashboardData>.error(const ServiceUnavailable());
  @override
  Future<Customer> profile() =>
      Future<Customer>.error(const ServiceUnavailable());
  @override
  Future<Plan> currentPackage() =>
      Future<Plan>.error(const ServiceUnavailable());
  @override
  Future<List<Plan>> packages() =>
      Future<List<Plan>>.error(const ServiceUnavailable());
  @override
  Future<String> requestPackageChange(String packageId) =>
      Future<String>.error(const ServiceUnavailable());
  @override
  Future<Bill> currentBill() => Future<Bill>.error(const ServiceUnavailable());
  @override
  Future<List<Invoice>> bills() =>
      Future<List<Invoice>>.error(const ServiceUnavailable());
  @override
  Future<List<Payment>> payments() =>
      Future<List<Payment>>.error(const ServiceUnavailable());
  @override
  Future<PaymentSession> requestPayment(PaymentRequest request) =>
      Future<PaymentSession>.error(const ServiceUnavailable());
  @override
  Future<Usage> usage() => Future<Usage>.error(const ServiceUnavailable());
  @override
  Future<List<SupportTicket>> tickets() =>
      Future<List<SupportTicket>>.error(const ServiceUnavailable());
  @override
  Future<TicketDetail> ticket(String id) =>
      Future<TicketDetail>.error(const ServiceUnavailable());
  @override
  Future<String> createTicket(TicketDraft draft) =>
      Future<String>.error(const ServiceUnavailable());
  @override
  Future<List<MaintenanceNotice>> maintenance() =>
      Future<List<MaintenanceNotice>>.error(const ServiceUnavailable());
  @override
  Future<List<NotificationItem>> notifications() =>
      Future<List<NotificationItem>>.error(const ServiceUnavailable());
  @override
  Future<void> markRead(String id) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<void> markAllRead() => Future<void>.error(const ServiceUnavailable());
  @override
  Future<List<Offer>> offers() =>
      Future<List<Offer>>.error(const ServiceUnavailable());
  @override
  Future<String> claimOffer(String id) =>
      Future<String>.error(const ServiceUnavailable());
  @override
  Future<List<ServiceRequest>> serviceRequests() =>
      Future<List<ServiceRequest>>.error(const ServiceUnavailable());
  @override
  Future<String> createServiceRequest(String type, String description) =>
      Future<String>.error(const ServiceUnavailable());
  @override
  Future<ReferralInfo?> referral() =>
      Future<ReferralInfo?>.error(const ServiceUnavailable());
  @override
  Future<EquipmentInfo?> equipment() =>
      Future<EquipmentInfo?>.error(const ServiceUnavailable());
  @override
  Future<SupportConfiguration> configuration() =>
      Future<SupportConfiguration>.error(const ServiceUnavailable());
  @override
  Future<String> requestConnection(NewConnectionDraft draft) =>
      Future<String>.error(const ServiceUnavailable());
  @override
  Future<List<ConnectionRequest>> connectionRequests() =>
      Future<List<ConnectionRequest>>.error(const ServiceUnavailable());
  @override
  Future<void> updateProfile(ProfileUpdate update) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<void> changePassword(String current, String next) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<void> updateNotificationPreferences(bool enabled) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<void> requestAccountDeletion(String reason) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<Uri> documentUrl(String id, {required bool receipt}) =>
      Future<Uri>.error(const ServiceUnavailable());
  @override
  Future<String> uploadAttachment(List<int> bytes, String filename) =>
      Future<String>.error(const ServiceUnavailable());
  @override
  Future<void> equipmentAction(String action, {String? newPassword}) =>
      Future<void>.error(const ServiceUnavailable());

  @override
  Future<List<SupportTicket>> loadIspSupportTickets() =>
      Future<List<SupportTicket>>.error(const ServiceUnavailable());
  @override
  Future<TicketDetail> loadIspSupportTicket(String ticketId) =>
      Future<TicketDetail>.error(const ServiceUnavailable());
  @override
  Future<IspDashboardSnapshot> loadIspDashboard() =>
      Future<IspDashboardSnapshot>.error(const ServiceUnavailable());
  @override
  Future<IspCustomerPage> loadIspCustomers(IspCustomerQuery query) =>
      Future<IspCustomerPage>.error(const ServiceUnavailable());
  @override
  Future<IspCustomerDetail> loadIspCustomerDetail(String customerId) =>
      Future<IspCustomerDetail>.error(const ServiceUnavailable());
  @override
  Future<Map<String, dynamic>> loadCustomerTrafficHistory(
    String customerId, {
    String? cursor,
    String? month,
    String? from,
    String? to,
  }) => Future<Map<String, dynamic>>.error(const ServiceUnavailable());
  @override
  Future<IspInvoicePage> loadIspInvoices(IspInvoiceQuery query) =>
      Future<IspInvoicePage>.error(const ServiceUnavailable());
  @override
  Future<IspInvoiceDetail> loadIspInvoiceDetail(String invoiceId) =>
      Future<IspInvoiceDetail>.error(const ServiceUnavailable());
  @override
  Future<IspPaymentPage> loadIspPayments(IspPaymentQuery query) =>
      Future<IspPaymentPage>.error(const ServiceUnavailable());
  @override
  Future<IspPaymentDetail> loadIspPaymentDetail(String paymentId) =>
      Future<IspPaymentDetail>.error(const ServiceUnavailable());
  @override
  Future<IspDuePage> loadIspDues(IspDueQuery query) =>
      Future<IspDuePage>.error(const ServiceUnavailable());
  @override
  Future<RecordPaymentResult> recordPayment(RecordPaymentRequest request) =>
      Future<RecordPaymentResult>.error(const ServiceUnavailable());
  @override
  Future<CustomerMutationResult> createCustomer(CustomerMutationDraft draft) =>
      Future<CustomerMutationResult>.error(const ServiceUnavailable());
  @override
  Future<CustomerMutationResult> updateCustomer(
    String customerId,
    CustomerMutationDraft draft,
  ) => Future<CustomerMutationResult>.error(const ServiceUnavailable());
  @override
  Future<CustomerMutationResult> setCustomerStatus(
    String customerId,
    String status,
  ) => Future<CustomerMutationResult>.error(const ServiceUnavailable());
  @override
  Future<List<Plan>> loadIspPackages() =>
      Future<List<Plan>>.error(const ServiceUnavailable());
  @override
  Future<List<Plan>> loadTenantPackages() =>
      Future<List<Plan>>.error(const ServiceUnavailable());
  @override
  Future<IspStaffPage> loadIspStaff(IspStaffQuery query) =>
      Future<IspStaffPage>.error(const ServiceUnavailable());
  @override
  Future<IspStaffSummary> loadIspStaffDetail(String staffId) =>
      Future<IspStaffSummary>.error(const ServiceUnavailable());
  @override
  Future<StaffMutationResult> addTenantStaff(StaffInviteDraft draft) =>
      Future<StaffMutationResult>.error(const ServiceUnavailable());
  @override
  Future<StaffMutationResult> updateStaffPermissions(
    String staffId,
    Set<String> permissions,
  ) => Future<StaffMutationResult>.error(const ServiceUnavailable());
  @override
  Future<StaffMutationResult> setStaffStatus(
    String staffId, {
    required bool enabled,
  }) => Future<StaffMutationResult>.error(const ServiceUnavailable());
  @override
  Future<IspReportsOverview> loadIspReportsOverview(IspReportRange range) =>
      Future.error(const ServiceUnavailable());
  @override
  Future<IspCollectionPage> loadIspCollectionPage(
    IspCollectionPageQuery query,
  ) => Future.error(const ServiceUnavailable());
  @override
  Future<IspCollectionReport> loadIspCollectionReport(IspReportRange range) =>
      Future<IspCollectionReport>.error(const ServiceUnavailable());
  @override
  Future<IspDueReport> loadIspDueReport({String filter = 'all'}) =>
      Future<IspDueReport>.error(const ServiceUnavailable());
  @override
  Future<IspCustomerReport> loadIspCustomerReport(IspReportRange range) =>
      Future<IspCustomerReport>.error(const ServiceUnavailable());
  @override
  Future<IspBillingReport> loadIspBillingReport(IspReportRange range) =>
      Future<IspBillingReport>.error(const ServiceUnavailable());
  @override
  Future<IspPaymentReport> loadIspPaymentReport(IspReportRange range) =>
      Future<IspPaymentReport>.error(const ServiceUnavailable());
  @override
  Future<IspPackageReport> loadIspPackageReport() =>
      Future<IspPackageReport>.error(const ServiceUnavailable());
  @override
  Future<IspActivityReport> loadIspActivityReport(IspReportRange range) =>
      Future<IspActivityReport>.error(const ServiceUnavailable());
  @override
  Future<PlatformReportOverview> loadPlatformReportOverview() =>
      Future<PlatformReportOverview>.error(const ServiceUnavailable());
  @override
  Future<PlatformTenantPage> loadPlatformTenants(PlatformTenantQuery query) =>
      Future<PlatformTenantPage>.error(const ServiceUnavailable());
  @override
  Future<PlatformTenantDetail?> loadPlatformTenantDetail(String tenantId) =>
      Future<PlatformTenantDetail?>.error(const ServiceUnavailable());
  @override
  Future<PlatformPlanPage> loadPlatformPlans(PlatformPlansQuery query) =>
      Future<PlatformPlanPage>.error(const ServiceUnavailable());
  @override
  Future<PlatformSubscriptionPage> loadPlatformSubscriptions(
    PlatformSubscriptionsQuery query,
  ) => Future<PlatformSubscriptionPage>.error(const ServiceUnavailable());
  @override
  Future<List<PlatformStaffSummary>> loadPlatformStaffDirectory() =>
      Future<List<PlatformStaffSummary>>.error(const ServiceUnavailable());
  @override
  Future<PlatformSettingsSnapshot?> loadPlatformSettings() =>
      Future<PlatformSettingsSnapshot?>.error(const ServiceUnavailable());
  @override
  Future<IspExpensePage> loadIspExpenses(IspExpenseQuery query) =>
      Future<IspExpensePage>.error(const ServiceUnavailable());
  @override
  Future<List<IspExpenseCategory>> loadIspExpenseCategories({
    bool includeArchived = false,
  }) => Future<List<IspExpenseCategory>>.error(const ServiceUnavailable());
  @override
  Future<IspExpenseReport> loadIspExpenseReport(IspReportRange range) =>
      Future<IspExpenseReport>.error(const ServiceUnavailable());
  @override
  Future<ExpenseMutationResult> saveExpense(ExpenseDraft draft) =>
      Future<ExpenseMutationResult>.error(const ServiceUnavailable());
  @override
  Future<ExpenseMutationResult> voidExpense(String expenseId) =>
      Future<ExpenseMutationResult>.error(const ServiceUnavailable());
  @override
  Future<ExpenseMutationResult> saveExpenseCategory(
    ExpenseCategoryDraft draft,
  ) => Future<ExpenseMutationResult>.error(const ServiceUnavailable());
  @override
  Future<IspFinanceContext> loadIspFinanceContext() =>
      Future<IspFinanceContext>.error(const ServiceUnavailable());
  @override
  Future<List<IspFinanceAccount>> loadIspFinanceAccounts({
    bool includeArchived = false,
  }) => Future<List<IspFinanceAccount>>.error(const ServiceUnavailable());
  @override
  Future<AccountMutationResult> saveFinanceAccount(FinanceAccountDraft draft) =>
      Future<AccountMutationResult>.error(const ServiceUnavailable());
  @override
  Future<AccountMutationResult> setExpenseApprovalRequired({
    required bool required,
  }) => Future<AccountMutationResult>.error(const ServiceUnavailable());
  @override
  Future<List<IspIncomeCategory>> loadIspIncomeCategories({
    bool includeArchived = false,
  }) => Future<List<IspIncomeCategory>>.error(const ServiceUnavailable());
  @override
  Future<IncomeMutationResult> saveIncomeCategory(IncomeCategoryDraft draft) =>
      Future<IncomeMutationResult>.error(const ServiceUnavailable());
  @override
  Future<IspIncomePage> loadIspIncomes(IspIncomeQuery query) =>
      Future<IspIncomePage>.error(const ServiceUnavailable());
  @override
  Future<IncomeMutationResult> saveIncome(IncomeDraft draft) =>
      Future<IncomeMutationResult>.error(const ServiceUnavailable());
  @override
  Future<IncomeMutationResult> voidIncome(String incomeId) =>
      Future<IncomeMutationResult>.error(const ServiceUnavailable());
  @override
  Future<IspPnlReport> loadIspPnlReport(IspReportRange range) =>
      Future<IspPnlReport>.error(const ServiceUnavailable());
  @override
  Future<ApprovalMutationResult> decideExpense(
    String expenseId, {
    required ExpenseDecision decision,
    String? note,
  }) => Future<ApprovalMutationResult>.error(const ServiceUnavailable());
  @override
  Future<IspLedgerPage> loadIspLedger(IspLedgerQuery query) =>
      Future<IspLedgerPage>.error(const ServiceUnavailable());
  @override
  Future<TenantBusinessProfile> loadTenantBusinessProfile() =>
      Future<TenantBusinessProfile>.error(const ServiceUnavailable());
  @override
  Future<void> saveTenantBusinessProfile(TenantBusinessProfile profile) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<PlatformAccount> loadPlatformAccount() =>
      Future<PlatformAccount>.error(const ServiceUnavailable());
  @override
  Future<List<TenantNotification>> loadTenantNotifications() =>
      Future<List<TenantNotification>>.error(const ServiceUnavailable());
  @override
  Future<void> markTenantNotificationRead(String id) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<void> markTenantNotificationUnread(String id) =>
      Future<void>.error(const ServiceUnavailable());
  @override
  Future<StaffSelfProfile> loadStaffSelfProfile() =>
      Future<StaffSelfProfile>.error(const ServiceUnavailable());
  @override
  Future<void> saveStaffSelfProfile(String name, String phone) =>
      Future<void>.error(const ServiceUnavailable());
}
