import 'models.dart';

enum ConnectionStatus { online, offline, suspended, expired, unknown }

enum BillStatus { paid, unpaid, partiallyPaid, overdue }

enum TicketStatus {
  open,
  pending,
  inProgress,
  technicianAssigned,
  resolved,
  closed,
}

enum MaintenanceStatus { scheduled, ongoing, resolved }

enum NotificationType {
  billGenerated,
  billDueReminder,
  paymentSuccessful,
  packageExpiry,
  disconnected,
  restored,
  maintenance,
  outage,
  offer,
  ticketUpdate,
  announcement,
}

enum ConnectionRequestStatus {
  submitted,
  underReview,
  surveyPending,
  installationScheduled,
  installed,
  rejected,
}

class ConnectionDetails {
  const ConnectionDetails({
    this.status = ConnectionStatus.unknown,
    this.expiry,
    this.sessionId,
    this.sessionDuration,
    this.lastConnected,
    this.ipAddress,
    this.pppoeUsername,
    this.uptime,
    this.todayGb,
  });
  final ConnectionStatus status;
  final DateTime? expiry, lastConnected;
  final String? sessionId, ipAddress, pppoeUsername;
  final Duration? sessionDuration, uptime;
  final double? todayGb;
}

class DashboardData {
  const DashboardData({
    required this.customer,
    required this.plan,
    required this.bill,
    required this.usage,
    this.invoices = const [],
    this.payments = const [],
    this.packages = const [],
    this.tickets = const [],
    this.connection = const ConnectionDetails(),
    this.hasBill = true,
    this.hasPlan = true,
  });
  final bool hasBill, hasPlan;
  final Customer customer;
  final Plan plan;
  final Bill bill;
  final Usage usage;
  final List<Invoice> invoices;
  final List<Payment> payments;
  final List<Plan> packages;
  final List<SupportTicket> tickets;
  final ConnectionDetails connection;
}

class MaintenanceNotice {
  const MaintenanceNotice({
    required this.id,
    required this.title,
    required this.description,
    required this.area,
    required this.start,
    required this.status,
    this.restoration,
    this.emergency = false,
  });
  final String id, title, description, area;
  final DateTime start;
  final DateTime? restoration;
  final MaintenanceStatus status;
  final bool emergency;
}

class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.title,
    required this.body,
    required this.date,
    required this.type,
    this.read = false,
  });
  final String id, title, body;
  final DateTime date;
  final NotificationType type;
  final bool read;
}

class Offer {
  const Offer({
    required this.id,
    required this.title,
    required this.description,
    this.discount,
    this.validUntil,
    this.packageName,
    this.promoCode,
  });
  final String id, title, description;
  final String? discount, packageName, promoCode;
  final DateTime? validUntil;
}

class ServiceRequest {
  const ServiceRequest({
    required this.id,
    required this.type,
    required this.description,
    required this.status,
    required this.created,
  });
  final String id, type, description, status;
  final DateTime created;
}

class ReferralInfo {
  const ReferralInfo({
    required this.code,
    required this.successful,
    required this.pending,
    this.reward,
    this.shareText,
  });
  final String code;
  final int successful, pending;
  final String? reward, shareText;
}

class EquipmentInfo {
  const EquipmentInfo({
    this.routerModel,
    this.onu,
    this.routerStatus,
    this.onuStatus,
    this.signal,
    this.opticalPower,
    this.deviceCount,
    this.ssid,
  });
  final String? routerModel,
      onu,
      routerStatus,
      onuStatus,
      signal,
      opticalPower,
      ssid;
  final int? deviceCount;
}

class SupportConfiguration {
  const SupportConfiguration({
    this.phone,
    this.whatsapp,
    this.email,
    this.liveChatUrl,
    this.privacyPolicy,
    this.terms,
  });
  final String? phone, whatsapp, email, liveChatUrl, privacyPolicy, terms;
}

class TicketEvent {
  const TicketEvent(this.date, this.message, {this.author});
  final DateTime date;
  final String message;
  final String? author;
}

class TicketDetail {
  const TicketDetail(
    this.ticket, {
    this.category = 'Other',
    this.reply,
    this.technician,
    this.history = const [],
  });
  final SupportTicket ticket;
  final String category;
  final String? reply, technician;
  final List<TicketEvent> history;
}

class TicketDraft {
  const TicketDraft(
    this.category,
    this.subject,
    this.description, {
    this.attachmentToken,
    this.priority = 'medium',
  });
  final String category, subject, description, priority;
  final String? attachmentToken;
}

class NewConnectionDraft {
  const NewConnectionDraft({
    required this.name,
    required this.mobile,
    required this.address,
    required this.area,
    required this.packageId,
    this.email,
    this.note,
  });
  final String name, mobile, address, area, packageId;
  final String? email, note;
}

class ConnectionRequest {
  const ConnectionRequest(this.id, this.status, this.created);
  final String id;
  final ConnectionRequestStatus status;
  final DateTime created;
}

class PaymentRequest {
  const PaymentRequest(this.billId, this.method);
  final String billId, method;
}

class PaymentSession {
  const PaymentSession(this.id, this.checkoutUrl);
  final String id;
  final Uri checkoutUrl;
}

class ProfileUpdate {
  const ProfileUpdate(this.name, this.phone, this.email, this.address);
  final String name, phone, email, address;
}
