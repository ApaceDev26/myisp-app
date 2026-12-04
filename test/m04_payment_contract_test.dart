import 'package:apace_isp/core/services/payments/payment_contract.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('payment methods map only onto the server gateway enum', () {
    expect(paymentGatewayFor('bkash'), 'bkash');
    expect(paymentGatewayFor(' Nagad '), 'nagad');
    expect(paymentGatewayFor('card'), 'sslcommerz');
    expect(paymentGatewayFor('bank'), 'sslcommerz');
    expect(paymentGatewayFor('cash'), isNull);
    expect(paymentGatewayFor(''), isNull);
  });

  test('bill ids must be real UUIDs before any request', () {
    expect(isPaymentBillId('8b3c8f9e-4a1b-4c2d-8e3f-1234567890ab'), isTrue);
    expect(isPaymentBillId(''), isFalse);
    expect(isPaymentBillId('bill-1'), isFalse);
    expect(isPaymentBillId('8b3c8f9e-4a1b-4c2d-8e3f-1234567890ab--'), isFalse);
  });

  test('checkout URLs cannot downgrade or smuggle credentials', () {
    expect(
      isSafeCheckoutUri(Uri.parse('https://pay.example.test/checkout/1')),
      isTrue,
    );
    expect(isSafeCheckoutUri(Uri.parse('http://localhost:8080/pay')), isTrue);
    expect(
      isSafeCheckoutUri(Uri.parse('http://pay.example.test/checkout')),
      isFalse,
    );
    expect(isSafeCheckoutUri(Uri.parse('javascript:alert(1)')), isFalse);
    expect(
      isSafeCheckoutUri(Uri.parse('https://user:pass@pay.example.test')),
      isFalse,
    );
    expect(isSafeCheckoutUri(null), isFalse);
  });
}
