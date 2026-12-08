import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../../config/api_config.dart';
import '../../services/auth_service.dart';
import '../../utils/app_utils.dart';

class DsrDetailPage extends StatefulWidget {
  const DsrDetailPage({Key? key}) : super(key: key);

  @override
  State<DsrDetailPage> createState() => _DsrDetailPageState();
}

class _DsrDetailPageState extends State<DsrDetailPage> {
  final AuthService _authService = AuthService();
  final TextEditingController _expenseController = TextEditingController();
  final TextEditingController _adminRemarkController = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _readOnly = false;
  String _error = '';
  int? _dwrId;

  Map<String, dynamic>? _dsr;
  Map<String, dynamic>? _employee;
  Map<String, dynamic>? _salesSummary;
  List<Map<String, dynamic>> _orders = [];

  bool _ordersApproved = false;
  bool _expenseApproved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    int? nextId;
    var nextReadOnly = false;

    if (args is Map) {
      final map = Map<String, dynamic>.from(args);
      final rawId = map['dwrId'] ?? map['dwr_id'];
      nextId = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
      nextReadOnly = map['readOnly'] == true;
    } else if (args is int) {
      nextId = args;
    } else {
      nextId = int.tryParse(args?.toString() ?? '');
    }

    if (nextId != null && (nextId != _dwrId || nextReadOnly != _readOnly)) {
      _dwrId = nextId;
      _readOnly = nextReadOnly;
      _loadDsrDetails();
    }
  }

  @override
  void dispose() {
    _expenseController.dispose();
    _adminRemarkController.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _authService.getToken();
    if (token == null) throw Exception('No authentication token found');
    return token;
  }

  Future<void> _loadDsrDetails() async {
    if (_dwrId == null) return;
    try {
      setState(() {
        _isLoading = true;
        _error = '';
      });

      final token = await _token();
      final endpoint = _readOnly
          ? ApiConfig.employeeDwrRecord(_dwrId!)
          : ApiConfig.adminEmployeeDwrRecord(_dwrId!);
      final response = await http.get(
        Uri.parse(endpoint),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );

      final data = jsonDecode(response.body);
      if (data['success'] != true) {
        throw Exception(data['message'] ?? 'Failed to load DSR details');
      }

      final payload = Map<String, dynamic>.from(data['data'] as Map);
      final dsr = Map<String, dynamic>.from(payload['dsr'] as Map);
      final orders = List<Map<String, dynamic>>.from(
        (payload['orders'] as List? ?? []).map(
          (e) => Map<String, dynamic>.from(e as Map),
        ),
      );

      final allApproved = orders.isNotEmpty &&
          orders.every((order) {
            final status = order['ORDER_STATUS']?.toString().toLowerCase() ?? '';
            return ['confirmed', 'processing', 'shipped', 'delivered']
                .contains(status);
          });

      setState(() {
        _dsr = dsr;
        _employee = payload['employee'] is Map
            ? Map<String, dynamic>.from(payload['employee'] as Map)
            : null;
        _salesSummary = payload['sales_summary'] is Map
            ? Map<String, dynamic>.from(payload['sales_summary'] as Map)
            : null;
        _orders = orders;
        _expenseController.text =
            (double.tryParse(dsr['expenses']?.toString() ?? '0') ?? 0)
                .toStringAsFixed(2);
        _adminRemarkController.text = dsr['admin_remarks']?.toString() ?? '';
        _ordersApproved = allApproved;
        _expenseApproved =
            (dsr['expense_status']?.toString().toLowerCase() ?? '') ==
                'approved';
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _updateDsr({
    String? status,
    String? expenseStatus,
    double? expenses,
    String? adminRemarks,
    String successMessage = 'Updated successfully',
  }) async {
    if (_dwrId == null || _readOnly) return;
    try {
      setState(() => _isSaving = true);
      final token = await _token();
      final body = <String, dynamic>{};
      if (status != null) body['status'] = status;
      if (expenseStatus != null) body['expense_status'] = expenseStatus;
      if (expenses != null) body['expenses'] = expenses;
      if (adminRemarks != null) body['admin_remarks'] = adminRemarks;

      final response = await http.put(
        Uri.parse(ApiConfig.adminEmployeeDwrRecord(_dwrId!)),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(body),
      );

      final data = jsonDecode(response.body);
      if (data['success'] != true) {
        throw Exception(data['message'] ?? 'Failed to update DSR');
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(successMessage),
          backgroundColor: Colors.green,
        ),
      );
      await _loadDsrDetails();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _toggleOrders(bool approve) async {
    if (_dwrId == null || _readOnly) return;
    if (_orders.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No orders to update'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(approve ? 'Approve Orders' : 'Reject Orders'),
        content: Text(
          approve
              ? 'Mark all booked orders as confirmed?'
              : 'Cancel all booked orders for this DSR?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(approve ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      setState(() => _isSaving = true);
      final token = await _token();
      final response = await http.put(
        Uri.parse(ApiConfig.adminEmployeeDwrOrdersStatus(_dwrId!)),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'action': approve ? 'approve' : 'reject'}),
      );
      final data = jsonDecode(response.body);
      if (data['success'] != true) {
        throw Exception(data['message'] ?? 'Failed to update orders');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(approve ? 'Orders approved' : 'Orders rejected'),
          backgroundColor: Colors.green,
        ),
      );
      await _loadDsrDetails();
    } catch (e) {
      if (!mounted) return;
      setState(() => _ordersApproved = !approve);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _saveExpense() async {
    final amount = double.tryParse(_expenseController.text.trim());
    if (amount == null || amount < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid expense amount'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    await _updateDsr(
      expenses: amount,
      successMessage: 'Expense updated',
    );
  }

  Future<void> _submitDsrDecision(String status) async {
    final remarks = _adminRemarkController.text.trim();
    if (status == 'rejected' && remarks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add a comment when rejecting the DSR'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (status == 'approved') {
      final expenseStatus =
          _dsr?['expense_status']?.toString().toLowerCase() ?? '';
      if (expenseStatus != 'approved' && !_expenseApproved) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Approve the daily expenses before approving the DSR',
            ),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(status == 'approved' ? 'Approve DSR' : 'Reject DSR'),
        content: Text(
          status == 'approved'
              ? 'Approve this Daily Sales Report? Expenses will remain approved.'
              : 'Reject this Daily Sales Report?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(status == 'approved' ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await _updateDsr(
      status: status,
      expenseStatus: status == 'approved' ? 'approved' : null,
      adminRemarks: remarks,
      successMessage: status == 'approved' ? 'DSR approved' : 'DSR rejected',
    );
  }

  String _formatWorkDate(dynamic value) {
    final raw = value?.toString() ?? '';
    if (raw.isEmpty) return '';
    final date = DateTime.tryParse(raw)?.toLocal();
    if (date == null) return raw;
    return DateFormat('EEE, d MMM yyyy').format(date);
  }

  String _formatDateTime(dynamic value) {
    final raw = value?.toString() ?? '';
    if (raw.isEmpty) return '';
    final date = DateTime.tryParse(raw)?.toLocal();
    if (date == null) return raw;
    return DateFormat('hh:mm a, d MMM yyyy').format(date);
  }

  String _formatMoney(dynamic value) {
    final amount = double.tryParse(value?.toString() ?? '0') ?? 0;
    return '₹${amount.toStringAsFixed(2)}';
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
      case 'confirmed':
      case 'delivered':
        return Colors.green;
      case 'pending':
      case 'processing':
      case 'shipped':
        return Colors.orange;
      case 'rejected':
      case 'cancelled':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F6F9),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF8F6F9),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context, true),
        ),
        title: const Text(
          'DSR Details',
          style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error.isNotEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: _loadDsrDetails,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : Stack(
                  children: [
                    RefreshIndicator(
                      onRefresh: _loadDsrDetails,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        children: [
                          _buildHeaderCard(),
                          const SizedBox(height: 12),
                          _buildSalesSummaryCard(),
                          if (!_readOnly) ...[
                            const SizedBox(height: 12),
                            _buildCommentCard(),
                            if ((_dsr?['admin_remarks']?.toString() ?? '')
                                .trim()
                                .isNotEmpty) ...[
                              const SizedBox(height: 12),
                              _buildAdminRemarksCard(),
                            ],
                          ],
                          const SizedBox(height: 12),
                          _buildOrdersSection(),
                          const SizedBox(height: 12),
                          _buildExpenseCard(),
                          if (_readOnly) ...[
                            const SizedBox(height: 12),
                            _buildCommentCard(),
                            const SizedBox(height: 12),
                            _buildAdminRemarksCard(),
                          ],
                          if (!_readOnly) ...[
                            const SizedBox(height: 12),
                            _buildDsrDecisionCard(),
                          ],
                        ],
                      ),
                    ),
                    if (_isSaving)
                      Container(
                        color: Colors.black26,
                        child: const Center(child: CircularProgressIndicator()),
                      ),
                  ],
                ),
    );
  }

  Widget _buildHeaderCard() {
    final dsr = _dsr ?? {};
    final employee = _employee ?? {};
    final status = dsr['status']?.toString() ?? '';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _formatWorkDate(dsr['work_date']),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (dsr['dwr_number'] != null)
                      Text(
                        'DSR #${dsr['dwr_number']}',
                        style: TextStyle(color: Colors.grey.shade600),
                      ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: _statusColor(status).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status.toUpperCase(),
                  style: TextStyle(
                    color: _statusColor(status),
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          if (employee['username'] != null) ...[
            const SizedBox(height: 12),
            Text(
              'Employee: ${employee['username']}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
          if ((dsr['approved_by']?.toString() ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Approved by: ${dsr['approved_by']}',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
            ),
            if ((dsr['approved_date']?.toString() ?? '').isNotEmpty)
              Text(
                'Approved on: ${_formatDateTime(dsr['approved_date'])}',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildSalesSummaryCard() {
    final summary = _salesSummary ?? {};
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF9B1B1B).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFF9B1B1B).withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Sales Summary · ${_formatWorkDate(_dsr?['work_date'])}',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: Color(0xFF9B1B1B),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _summaryTile(
                  'Total Sales',
                  _formatMoney(summary['total_sales']),
                ),
              ),
              Expanded(
                child: _summaryTile(
                  'Orders',
                  '${summary['total_orders'] ?? 0}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _summaryTile(
                  'Confirmed',
                  '${summary['confirmed_orders'] ?? 0}',
                ),
              ),
              Expanded(
                child: _summaryTile(
                  'Pending',
                  '${summary['pending_orders'] ?? 0}',
                ),
              ),
              Expanded(
                child: _summaryTile(
                  'Cancelled',
                  '${summary['cancelled_orders'] ?? 0}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryTile(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 16,
            color: Color(0xFF9B1B1B),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildCommentCard() {
    final remarks = _dsr?['remarks']?.toString().trim() ?? '';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'DSR Comment',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            remarks.isEmpty ? 'No comment provided by employee' : remarks,
            style: TextStyle(
              color: remarks.isEmpty ? Colors.grey.shade600 : Colors.black87,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdminRemarksCard() {
    final remarks = _dsr?['admin_remarks']?.toString().trim() ?? '';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "DSR Approval's Comment",
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            remarks.isEmpty
                ? 'No approval comment yet'
                : remarks,
            style: TextStyle(
              color: remarks.isEmpty ? Colors.grey.shade600 : Colors.black87,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Orders Booked',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
              if (!_readOnly) ...[
                Text(
                  _ordersApproved ? 'Approve' : 'Reject',
                  style: TextStyle(
                    color: _ordersApproved ? Colors.green : Colors.red,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                Switch(
                  value: _ordersApproved,
                  activeColor: const Color(0xFF9B1B1B),
                  onChanged: _isSaving
                      ? null
                      : (value) async {
                          setState(() => _ordersApproved = value);
                          await _toggleOrders(value);
                        },
                ),
              ],
            ],
          ),
          if (!_readOnly)
            Text(
              'Toggle to approve or reject all booked orders',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          const SizedBox(height: 12),
          if (_orders.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No orders found for this DSR',
                style: TextStyle(color: Colors.grey.shade600),
              ),
            )
          else
            ..._orders.map(_buildOrderTile),
        ],
      ),
    );
  }

  Widget _buildOrderTile(Map<String, dynamic> order) {
    final status = order['ORDER_STATUS']?.toString() ?? '';
    return InkWell(
      onTap: () {
        Navigator.pushNamed(
          context,
          '/order-details',
          arguments: order['ORDER_ID'],
        ).then((_) => _loadDsrDetails());
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F6F9),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatOrderNumber(order['ORDER_NUMBER']).isNotEmpty
                        ? formatOrderNumber(order['ORDER_NUMBER'])
                        : 'Order #${order['ORDER_ID']}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    order['CUSTOMER_NAME']?.toString() ?? 'Retailer',
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _formatMoney(order['ORDER_TOTAL']),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF9B1B1B),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  status.toUpperCase(),
                  style: TextStyle(
                    color: _statusColor(status),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  Widget _buildExpenseCard() {
    final expenseStatus = _dsr?['expense_status']?.toString() ?? 'pending';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Expense',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _statusColor(expenseStatus).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  expenseStatus.toUpperCase(),
                  style: TextStyle(
                    color: _statusColor(expenseStatus),
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Daily expense by employee: ${_formatMoney(_dsr?['expenses'])}',
            style: TextStyle(color: Colors.grey.shade700),
          ),
          if (!_readOnly) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _expenseController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Edit expense',
                      prefixText: '₹ ',
                      filled: true,
                      fillColor: const Color(0xFFF8F6F9),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _isSaving ? null : _saveExpense,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF9B1B1B),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(72, 48),
                  ),
                  child: const Text('Save'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Approve expense',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Switch(
                  value: _expenseApproved,
                  activeColor: const Color(0xFF9B1B1B),
                  onChanged: _isSaving ||
                          (_dsr?['status']?.toString().toLowerCase() ==
                              'approved')
                      ? null
                      : (value) async {
                          setState(() => _expenseApproved = value);
                          await _updateDsr(
                            expenseStatus: value ? 'approved' : 'rejected',
                            successMessage: value
                                ? 'Expense approved'
                                : 'Expense rejected',
                          );
                        },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDsrDecisionCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Approve / Reject DSR',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _adminRemarkController,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Comments (required for reject)',
              filled: true,
              fillColor: const Color(0xFFF8F6F9),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed:
                      _isSaving ? null : () => _submitDsrDecision('rejected'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.red),
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: const Text('Reject DSR'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed:
                      _isSaving ? null : () => _submitDsrDecision('approved'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF9B1B1B),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: const Text('Approve DSR'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
