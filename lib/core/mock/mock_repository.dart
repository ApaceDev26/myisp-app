import '../models/models.dart';
import '../services/customer_repository.dart';

class MockRepository implements CustomerRepository {
  @override
  final customer = const Customer(
    'Samira Rahman',
    'AP-DEMO-2048',
    'FTTH-DEMO-82',
    '+880 1700 000000',
    'samira@example.com',
    'Uttara, Dhaka, Bangladesh',
  );
  @override
  final plan = const Plan('Fiber Plus', 60, 60, 1350);
  @override
  final bill = Bill(1350, 0, DateTime.now().add(const Duration(days: 9)));
  @override
  final invoices = List.generate(
    5,
    (i) => Invoice(
      'INV-DEMO-${105 - i}',
      DateTime(DateTime.now().year, DateTime.now().month - i, 5),
      1350,
      i != 0,
    ),
  );
  @override
  final payments = List.generate(
    4,
    (i) => Payment(
      DateTime(DateTime.now().year, DateTime.now().month - i - 1, 5),
      1350,
      'Mobile Banking',
    ),
  );
  @override
  final usage = const Usage([
    8,
    5,
    4,
    9,
    6,
    8,
    7,
    5,
    4,
    10,
    15,
    7,
    12,
    6,
    5,
    9,
    6,
    11,
    4,
    8,
    16,
  ], 32.4);
  @override
  final packages = const [
    Plan('Fiber Essential', 30, 30, 850),
    Plan('Fiber Plus', 60, 60, 1350),
    Plan('Fiber Ultra', 100, 100, 1950),
  ];
  @override
  final tickets = [
    SupportTicket(
      'TKT-DEMO-01',
      'Evening connection slowdown',
      'My connection slows down in the evening. Please check the line.',
      'Open',
      DateTime.now().subtract(const Duration(days: 1)),
    ),
  ];
}
