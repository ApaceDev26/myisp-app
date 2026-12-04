import '../../core/models/money_input.dart';

import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_billing.dart';
import '../../core/models/isp_record_payment.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../customers/customer_detail_screen.dart';
import '../customers/customer_form_screen.dart';

/// Manual collection form for ONE tenant invoice.
///
/// Trust model: the customer and invoice identity come from the canonical
/// invoice context loaded through `loadIspInvoiceDetail` (tenant-verified);
/// they are displayed read-only and never editable. The service re-reads
/// and re-validates everything — including the amount against the FRESH
/// remaining due — immediately before writing, so this screen is never the
/// security or consistency boundary.
///
/// Access requires `RecordPaymentAccess.canRecord` (role + tenant +
/// `payments.create` + `payments` feature); without it the screen renders
/// a denial and issues ZERO backend requests.
class RecordPaymentScreen extends StatefulWidget {
  const RecordPaymentScreen({super.key, required this.invoiceId});

  /// Loaded authoritative invoice id — never a free-text target.
  final String invoiceId;

  @override
  State<RecordPaymentScreen> createState() => _RecordPaymentScreenState();
}

class _RecordPaymentScreenState extends State<RecordPaymentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _referenceController = TextEditingController();

  bool _started = false;
  bool _allowed = false;
  bool _submitting = false;
  DateTime _paidAt = DateTime.now();
  IspPaymentMethod _method = IspPaymentMethod.cash;
  RecordPaymentResult? _result;
  num _submittedAmount = 0;

  /// Idempotency key of the CURRENT logical attempt; null = "generate a
  /// fresh one on the next submit". One attempt spans a submit and any
  /// "Try again" of the unchanged form, so a retry of an attempt that
  /// already landed server-side resolves as a replayed success instead of
  /// a second collection. Editing any field starts a NEW attempt.
  String? _idempotencyKey;
  late Future<IspInvoiceDetail> _contextFuture;

  @override
  void initState() {
    super.initState();
    _amountController.addListener(_invalidateAttemptKey);
    _referenceController.addListener(_invalidateAttemptKey);
  }

  /// Any field edit starts a new logical attempt: the next submit gets a
  /// fresh idempotency key (the backend keys dedup on the full payload,
  /// so a changed form must not reuse the old key).
  void _invalidateAttemptKey() {
    if (_submitting) return;
    _idempotencyKey = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _allowed = RecordPaymentAccess.canRecord(
        AppScope.of(context).userContext,
      );
      if (_allowed) _contextFuture = _loadContext();
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _referenceController.dispose();
    super.dispose();
  }

  Future<IspInvoiceDetail> _loadContext() {
    final future = AppScope.of(context).service
        .loadIspInvoiceDetail(widget.invoiceId);
    // A retry can start from a tap before the FutureBuilder subscribes.
    future.ignore();
    return future;
  }

  /// Submits exactly once: the in-progress lock plus the form key means a
  /// rapid double tap can never produce two writes (the backend still
  /// re-validates, but the UI never races itself). The SAME idempotency
  /// key is reused until the form changes or an attempt succeeds, so a
  /// retry can never double-collect.
  Future<void> _submit(IspInvoiceDetail detail) async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final parsed = num.tryParse(_amountController.text.trim());
    if (parsed == null) return;
    final idempotencyKey = _idempotencyKey ??=
        RecordPaymentRules.newIdempotencyKey();
    setState(() {
      _submitting = true;
    });
    final state = AppScope.of(context);
    final result = await state.recordPayment(
      RecordPaymentRequest(
        invoiceId: widget.invoiceId,
        customerId: detail.invoice.customerId,
        amount: parsed,
        amountText: _amountController.text,
        method: _method,
        transactionId: _referenceController.text,
        paidAt: _paidAt,
        idempotencyKey: idempotencyKey,
      ),
    );
    if (!mounted) return;
    if (result.isSuccess) {
      // The attempt is consumed: anything later is a new collection.
      _idempotencyKey = null;
    }
    setState(() {
      _submitting = false;
      _submittedAmount = parsed;
      _result = result;
    });
    if (result.state == RecordPaymentState.phoneInUse) {
      await _showPhoneConflict(detail.invoice.customerId, result);
    }
  }

  /// Popup naming the customer who now uses this mobile number.
  Future<void> _showPhoneConflict(
    String customerId,
    RecordPaymentResult result,
  ) async {
    final holderId = result.holderCustomerId;
    final navigator = Navigator.of(context);
    final target = await showDialog<Widget>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          AppStrings.text(dialogContext, 'Change the mobile number first'),
        ),
        content: Text(AppStrings.text(dialogContext, result.message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(AppStrings.text(dialogContext, 'Close')),
          ),
          if (holderId != null)
            TextButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop(CustomerDetailScreen(customerId: holderId)),
              child: Text('View customer ${result.holderCustomerCode ?? ''}'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(
              dialogContext,
            ).pop(CustomerFormScreen(customerId: customerId)),
            child: Text(AppStrings.text(dialogContext, 'Change number')),
          ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    await navigator.push(MaterialPageRoute<void>(builder: (_) => target));
  }

  /// A failed/ conflicting attempt returns to the form with a FRESH
  /// canonical context, so the next validation uses the current due.
  void _retry() {
    setState(() {
      _result = null;
      _contextFuture = _loadContext();
    });
  }

  String _errorMessage(Object error) => error is PortalFailure
      ? error.message
      : error is ServiceUnavailable
      ? 'Your ISP has not connected this service yet. Please try again later.'
      : 'Unable to load data. Please try again.';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(AppStrings.text(context, 'Record Payment'))),
      body: !_allowed
          ? const PageBody(
              children: [
                ServiceState(
                  message:
                      'You do not have permission to record payments. '
                      'Contact your ISP administrator.',
                  empty: true,
                ),
              ],
            )
          : _result != null
          ? _buildResult(context, _result!)
          : FutureBuilder<IspInvoiceDetail>(
              future: _contextFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const PageBody(children: [LoadingCards()]);
                }
                if (snapshot.hasError) {
                  return PageBody(
                    children: [
                      ServiceState(
                        message: _errorMessage(snapshot.error!),
                        onRetry: () => setState(() {
                          _contextFuture = _loadContext();
                        }),
                      ),
                    ],
                  );
                }
                final detail = snapshot.data;
                if (detail == null) {
                  return const PageBody(
                    children: [
                      ServiceState(
                        message: 'Invoice not found or no longer available.',
                        empty: true,
                      ),
                    ],
                  );
                }
                return _buildForm(context, detail);
              },
            ),
    );
  }

  // ------------------------------------------------------------- result
  Widget _buildResult(BuildContext context, RecordPaymentResult result) {
    final success = result.isSuccess;
    final invoice = result.invoice;
    return PageBody(
      children: [
        InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    success ? Icons.check_circle_outline : Icons.error_outline,
                    color: success ? AppColors.green : AppColors.red,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      success
                          ? 'Payment recorded successfully'
                          : 'Payment not recorded',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                AppStrings.text(context, result.message),
                style: const TextStyle(fontSize: 13, color: AppColors.navy),
              ),
              if (success || invoice != null) ...[
                const SizedBox(height: 12),
                if (result.payment != null)
                  _kv(
                    'Amount received',
                    money(result.payment!.amount),
                    valueColor: AppColors.green,
                  )
                else if (success)
                  _kv('Amount received', money(_submittedAmount)),
                if (invoice != null) ...[
                  _kv(
                    'New remaining due',
                    money(invoice.remaining),
                    valueColor: invoice.remaining > 0
                        ? AppColors.red
                        : AppColors.green,
                  ),
                  _kv('Invoice state', invoice.statusLabel()),
                ],
              ],
              if (result.state == RecordPaymentState.partialFailure) ...[
                const SizedBox(height: 8),
                Text(
                  AppStrings.text(
                    context,
                    'This entry needs reconciliation by your ISP before it '
                    'is final — do not collect the amount again.',
                  ),
                  style: const TextStyle(fontSize: 12, color: AppColors.red),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            if (!success) ...[
              Expanded(
                child: PrimaryButton(
                  'Try again',
                  onPressed: _submitting ? null : _retry,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: PrimaryButton(
                'Done',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // -------------------------------------------------------------- form
  Widget _buildForm(BuildContext context, IspInvoiceDetail detail) {
    final invoice = detail.invoice;
    final totalCents = RecordPaymentRules.centsOf(invoice.amount);
    final paidCents = RecordPaymentRules.centsOf(invoice.paidAmount);
    final remainingCents = totalCents == null || paidCents == null
        ? null
        : totalCents - paidCents;
    return Form(
      key: _formKey,
      child: PageBody(
        children: [
          // ---------------------------------- authoritative context
          InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _kv('Customer', invoice.customerName ?? invoice.customerId),
                if (invoice.customerPhone != null)
                  _kv('Phone', invoice.customerPhone!),
                _kv('Invoice', invoice.id),
                _kv('Total bill', money(invoice.amount)),
                _kv('Already paid', money(invoice.paidAmount)),
                _kv(
                  'Remaining due',
                  money(invoice.remaining),
                  valueColor: invoice.remaining > 0
                      ? AppColors.red
                      : AppColors.green,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          // ------------------------------------------ payment fields
          TextFormField(
            controller: _amountController,
            enabled: !_submitting,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Payment amount',
              prefixText: '৳ ',
              isDense: true,
            ),
            validator: (raw) {
              final signed = MoneyInput.cents(raw ?? '', signed: true);
              if (signed != null && signed <= 0) {
                return 'Payment amount must be greater than zero.';
              }
              final amountError = MoneyInput.positiveError(raw ?? '');
              if (amountError != null) return amountError;
              final cents = MoneyInput.cents(raw ?? '')!;
              if (remainingCents == null) {
                return 'Invoice amount is invalid. Refresh and try again.';
              }
              if (cents > remainingCents) {
                return 'Amount exceeds the remaining due of '
                    '${RecordPaymentRules.moneyOf(remainingCents)}.';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<IspPaymentMethod>(
            initialValue: _method,
            isDense: true,
            decoration: const InputDecoration(
              labelText: 'Payment method',
              isDense: true,
            ),
            items: [
              for (final method in IspPaymentMethod.values)
                DropdownMenuItem(value: method, child: Text(method.label)),
            ],
            // `onChanged: null` disables the field while a submit is in
            // flight (DropdownButtonFormField has no `enabled` parameter).
            onChanged: _submitting
                ? null
                : (value) => setState(() {
                    _method = value ?? IspPaymentMethod.cash;
                    _invalidateAttemptKey();
                  }),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _referenceController,
            enabled: !_submitting,
            maxLength: 128,
            decoration: const InputDecoration(
              labelText: 'Reference / transaction ID',
              helperText: 'Optional — required only when your ISP asks for it.',
              isDense: true,
            ),
            validator: (raw) => (raw ?? '').trim().length > 128
                ? 'Reference is too long.'
                : null,
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _submitting
                  ? null
                  : () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _paidAt,
                        firstDate: DateTime(2000, 1, 1),
                        lastDate: DateTime.now(),
                      );
                      if (picked != null && mounted) {
                        setState(() {
                          _paidAt = picked;
                          _invalidateAttemptKey();
                        });
                      }
                    },
              icon: const Icon(Icons.calendar_today_outlined, size: 16),
              label: Text(
                AppStrings.text(context, 'Payment date: ${dateLabel(_paidAt)}'),
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            _submitting ? 'Recording payment…' : 'Record payment',
            onPressed: _submitting ? null : () => _submit(detail),
          ),
          if (_submitting) ...[
            const SizedBox(height: 12),
            const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kv(String label, String value, {Color? valueColor}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: valueColor ?? AppColors.navy,
            ),
          ),
        ),
      ],
    ),
  );
}
