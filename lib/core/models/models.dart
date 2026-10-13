class Customer {
  const Customer(
    this.name,
    this.id,
    this.connectionId,
    this.phone,
    this.email,
    this.address, {
    this.photoUrl,
    this.connectionAddress,
    this.accountStatus,
    this.joined,
    this.expiry,
  });
  final DateTime? joined, expiry;
  final String name, id, connectionId, phone, email, address;
  final String? photoUrl, connectionAddress, accountStatus;
}

class Plan {
  const Plan(
    this.name,
    this.download,
    this.upload,
    this.price, {
    this.id = '',
    this.billingPeriod = 'Month',
    this.description = '',
    this.popular = false,
  });
  final String id, billingPeriod, description;
  final bool popular;
  final String name;
  final int download, upload;
  final num price;
}

class Bill {
  const Bill(
    this.amount,
    this.previousDue,
    this.due, {
    this.id = '',
    this.paidAmount = 0,
    this.billingMonth,
    this.backendStatus,
  });
  final String id;
  final String? backendStatus;
  final num paidAmount;
  final DateTime? billingMonth;
  num get outstanding => (total - paidAmount).clamp(0, total);
  String get status => backendStatus == 'waived'
      ? 'Waived'
      : outstanding == 0
      ? 'Paid'
      : DateTime.now().isAfter(DateTime(due.year, due.month, due.day + 1))
      ? 'Overdue'
      : paidAmount > 0
      ? 'Partially Paid'
      : 'Unpaid';
  final num amount, previousDue;
  final DateTime due;
  num get total => amount + previousDue;
}

class Invoice {
  const Invoice(
    this.id,
    this.date,
    this.amount,
    this.paid, {
    this.status,
    this.due,
    this.paidAmount,
  });
  final String? status;
  final DateTime? due;
  final num? paidAmount;
  final String id;
  final DateTime date;
  final num amount;
  final bool paid;
}

class Payment {
  const Payment(
    this.date,
    this.amount,
    this.method, {
    this.id = '',
    this.transactionId,
    this.status = 'Successful',
    this.billId,
  });
  final String id, status;
  final String? transactionId, billId;
  final DateTime date;
  final num amount;
  final String method;
}

class Usage {
  const Usage(this.daily, this.uploadGb);
  final List<double> daily;
  final double uploadGb;
  double get total => daily.fold(0, (a, b) => a + b);
  double get average => daily.isEmpty ? 0 : total / daily.length;
}

class SupportTicket {
  const SupportTicket(
    this.id,
    this.subject,
    this.message,
    this.status,
    this.date, {
    this.priority = 'medium',
  });
  final String priority;
  final String id, subject, message, status;
  final DateTime date;
}
