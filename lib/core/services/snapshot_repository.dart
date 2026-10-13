import '../models/models.dart';
import '../models/portal_models.dart';
import 'customer_repository.dart';

/// Legacy synchronous widgets read only after DashboardGate has loaded the snapshot.
class SnapshotRepository implements CustomerRepository {
  DashboardData? data;
  DashboardData get _data => data!;
  @override
  Customer get customer => _data.customer;
  @override
  Plan get plan => _data.plan;
  @override
  Bill get bill => _data.bill;
  @override
  Usage get usage => _data.usage;
  @override
  List<Invoice> get invoices => _data.invoices;
  @override
  List<Payment> get payments => _data.payments;
  @override
  List<Plan> get packages => _data.packages;
  @override
  List<SupportTicket> get tickets => data?.tickets ?? [];
}
