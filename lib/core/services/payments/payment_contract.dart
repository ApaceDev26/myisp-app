/// Pure rules for the EXISTING backend payment-initiation contract
/// (`POST /v1/payments`, gateway enum `bkash|nagad|sslcommerz`).
library;

const paymentGatewayValues = {'bkash', 'nagad', 'sslcommerz'};

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  caseSensitive: false,
);

bool isPaymentBillId(String value) => _uuid.hasMatch(value.trim());

/// Maps the UI's method labels onto the server's strict enum. Bank/card
/// checkout is served by SSLCommerz in the existing contract.
String? paymentGatewayFor(String method) =>
    switch (method.trim().toLowerCase()) {
      'bkash' => 'bkash',
      'nagad' => 'nagad',
      'card' || 'bank' || 'sslcommerz' => 'sslcommerz',
      _ => null,
    };

/// The checkout page must be https; loopback http is allowed for a local
/// provider stand-in only.
bool isSafeCheckoutUri(Uri? uri) =>
    uri != null &&
    uri.host.isNotEmpty &&
    !uri.userInfo.contains(':') &&
    (uri.scheme == 'https' ||
        (uri.scheme == 'http' &&
            (uri.host == 'localhost' || uri.host == '127.0.0.1')));
