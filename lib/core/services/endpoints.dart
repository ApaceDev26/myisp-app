/// Phase 10 — real hosted endpoint definitions.
///
/// Replaces the Phase 6 pending/all-null stub with the actual already-hosted
/// Supabase/PostgREST resources the connected customer app uses. Every live
/// entry maps to an existing table, RPC or policy — nothing in this file
/// requires a backend change, a migration or a policy edit. Security is the
/// authenticated session plus hosted RLS; no secret or service-role key may
/// ever appear in this file.
abstract final class EndpointDefinitions {
  // --- Hosted tables (customer reads are scoped by session RLS). ---
  static const String customersTable = 'customers';
  static const String billsTable = 'bills';
  static const String paymentsTable = 'payments';
  static const String packagesTable = 'packages';
  static const String supportTicketsTable = 'support_tickets';
  static const String ticketMessagesTable = 'ticket_messages';
  static const String serviceRequestsTable = 'service_requests';
  static const String networkStatusTable = 'customer_network_status';
  static const String connectionsTable = 'customer_connections';
  static const String notificationsTable = 'notification_recipients';
  static const String offersTable = 'offers';
  static const String maintenanceTable = 'maintenance_notices';

  // --- Hosted RPCs. ---
  static const String lookupTenantRpc = 'lookup_public_tenant';
  static const String tenantContextRpc = 'tenant_context';
  static const String confirmTenantContextRpc = 'confirm_tenant_context';
  static const String tenantFeatureEnabledRpc = 'tenant_feature_enabled';
  static const String publicBrandingRpc = 'public_platform_branding';
  static const String markNotificationsReadRpc =
      'customer_mark_notifications_read';

  /// Admin-only (server raises `Forbidden` for customer sessions). Flutter
  /// never calls it: the customer's outstanding total is derived from their
  /// own RLS-scoped bills rows instead (see `live['outstanding']`).
  static const String customerOutstandingRpc = 'customer_outstanding';

  // --- Plan feature keys checked before feature-scoped reads. ---
  static const String featureBilling = 'billing';
  static const String featurePayments = 'payments';
  static const String featurePackages = 'packages';
  static const String featureSupportTickets = 'support_tickets';
  static const String featureServiceRequests = 'service_requests';
  static const String featureNotifications = 'notifications';
  static const String featureOffers = 'offers';
  static const String featureCustomerApp = 'customer_app';

  /// Definitions A–J: every customer data need of the Phase 10 screens,
  /// mapped to resources that already exist on the hosted project.
  static const Map<String, String> live = {
    // A. Current customer profile.
    'currentCustomerProfile':
        "customers · own row selected by session RLS (policy customer_self)",
    // B. Outstanding amount (customer sessions cannot call the admin RPC).
    'outstanding':
        "derived from own bills rows: sum(amount - paid) over customer_bills",
    // C. Network/service status.
    'networkServiceStatus': "customer_network_status (policy safe_customer_status) + customer_connections",
    // D. Customer bills.
    'customerBills':
        "bills · own rows, billing_month desc, limit 50 (customer_bills)",
    'customerBillDetail': "bills · own rows filtered by id (customer_bills)",
    // E. Customer payments.
    'customerPayments':
        "payments · own rows, created_at desc (customer_payments)",
    'customerReceiptDetail':
        "payments · own rows filtered by id (customer_payments)",
    // F. Available packages.
    'availablePackages':
        "packages · active catalog (policy available_packages)",
    'currentPackage':
        "own package_id resolved against packages (available_packages)",
    // G/H. Tickets.
    'customerTickets': "support_tickets · own rows (policy customer_tickets)",
    'createTicket': "support_tickets insert, tenant/customer set server-side (policy customer_create_ticket)",
    // I/J. Service requests.
    'customerServiceRequests':
        "service_requests · own rows (policy customer_requests)",
    'createServiceRequest': "service_requests insert, tenant/customer set server-side (policy customer_create_request)",
    // Profile refresh reuses the same own-row read.
    'refreshProfile': "customers · own row re-selected by session RLS",
  };

  /// Operations with no hosted backing. They remain uncalled; wiring them
  /// would require a backend change, which Phase 10 forbids.
  static const Map<String, String> unavailable = {
    'requestPayment': 'no hosted payment initiation or gateway',
    'paymentRequest': 'no hosted payment initiation or gateway',
    'usage': 'no hosted usage telemetry for customers',
    'attachment':
        'attachments out of scope (no hosted storage API for customers)',
    'invoiceDocument': 'no hosted document generation',
    'receiptDocument': 'no hosted document generation',
    'equipment': 'no hosted equipment inventory API',
    'equipmentAction': 'no hosted device control API for customers',
    'referral': 'no hosted referral API',
    'claimOffer': 'no hosted offer claim action (offers are display-only)',
    'newConnection': 'new-connection intake is staff-side only',
    'connectionRequests': 'no hosted customer connection-request list',
    'deleteAccountRequest': 'no hosted account deletion workflow',
    'notificationPreferences': 'no hosted preference API (markRead exists)',
    'updateProfile': 'hosted API does not expose customer profile edits',
    'changePassword': 'password reset uses hosted email recovery only',
  };
}
