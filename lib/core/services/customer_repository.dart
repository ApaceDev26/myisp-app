import '../models/models.dart';

abstract class CustomerRepository {
  Customer get customer;
  Plan get plan;
  Bill get bill;
  List<Invoice> get invoices;
  List<Payment> get payments;
  Usage get usage;
  List<Plan> get packages;
  List<SupportTicket> get tickets;
}
