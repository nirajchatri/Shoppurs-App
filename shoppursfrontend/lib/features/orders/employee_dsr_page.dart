import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../../config/api_config.dart';
import '../../services/auth_service.dart';

class EmployeeDsrPage extends StatefulWidget {
  const EmployeeDsrPage({Key? key}) : super(key: key);

  @override
  State<EmployeeDsrPage> createState() => _EmployeeDsrPageState();
}

class _EmployeeDsrPageState extends State<EmployeeDsrPage> {
  final AuthService _authService = AuthService();

  String _period = 'monthly';
  DateTime? _rangeStart;
  DateTime? _rangeEnd;

  bool _isLoading = true;
  String _error = '';
  Map<String, dynamic>? _consolidated;
  List<Map<String, dynamic>> _records = [];

  @override
  void initState() {
    super.initState();
    _loadDsrList();
  }

  Future<void> _loadDsrList() async {
    try {
      setState(() {
        _isLoading = true;
        _error = '';
      });

      final token = await _authService.getToken();
      if (token == null) throw Exception('No authentication token found');

      final query = <String, String>{'period': _period};
      if (_period == 'range') {
        if (_rangeStart == null || _rangeEnd == null) {
          setState(() {
            _isLoading = false;
            _error = 'Select a start and end date for the range filter';
          });
          return;
        }
        query['startDate'] = DateFormat('yyyy-MM-dd').format(_rangeStart!);
        query['endDate'] = DateFormat('yyyy-MM-dd').format(_rangeEnd!);
      }

      final uri = Uri.parse(ApiConfig.employeeDwrList)
          .replace(queryParameters: query);
      final response = await http.get(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );

      final data = jsonDecode(response.body);
      if (data['success'] != true) {
        throw Exception(data['message'] ?? 'Failed to load DSR list');
      }

      final payload = Map<String, dynamic>.from(data['data'] as Map);
      setState(() {
        _consolidated = payload['consolidated'] is Map
            ? Map<String, dynamic>.from(payload['consolidated'] as Map)
            : null;
        _records = List<Map<String, dynamic>>.from(
          (payload['dsr_records'] as List? ?? []).map(
            (e) => Map<String, dynamic>.from(e as Map),
          ),
        );
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: now,
      initialDateRange: _rangeStart != null && _rangeEnd != null
          ? DateTimeRange(start: _rangeStart!, end: _rangeEnd!)
          : DateTimeRange(
              start: now.subtract(const Duration(days: 7)),
              end: now,
            ),
    );
    if (picked == null) return;
    setState(() {
      _period = 'range';
      _rangeStart = picked.start;
      _rangeEnd = picked.end;
    });
    await _loadDsrList();
  }

  String _formatWorkDate(dynamic value) {
    final raw = value?.toString() ?? '';
    if (raw.isEmpty) return '';
    final date = DateTime.tryParse(raw)?.toLocal();
    if (date == null) return raw;
    return DateFormat('EEE, d MMM yyyy').format(date);
  }

  String _formatMoney(dynamic value) {
    final amount = double.tryParse(value?.toString() ?? '0') ?? 0;
    return '₹${amount.toStringAsFixed(2)}';
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
        return Colors.green;
      case 'pending':
        return Colors.orange;
      case 'rejected':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  String _periodLabel() {
    switch (_period) {
      case 'daily':
        return 'Today';
      case 'monthly':
        return 'This Month';
      case 'annual':
        return 'This Year';
      case 'range':
        if (_rangeStart != null && _rangeEnd != null) {
          final fmt = DateFormat('d MMM yyyy');
          return '${fmt.format(_rangeStart!)} - ${fmt.format(_rangeEnd!)}';
        }
        return 'Date Range';
      default:
        return 'All';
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
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Daily Sales Report',
          style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
        ),
      ),
      body: Column(
        children: [
          _buildFilterBar(),
          Expanded(
            child: _isLoading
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
                                onPressed: _loadDsrList,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadDsrList,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          children: [
                            _buildConsolidatedCard(),
                            const SizedBox(height: 16),
                            Text(
                              'Submitted DSRs',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: Colors.grey.shade800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (_records.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 40),
                                child: Column(
                                  children: [
                                    Icon(Icons.assignment_outlined,
                                        size: 56, color: Colors.grey.shade400),
                                    const SizedBox(height: 12),
                                    Text(
                                      'No submitted DSRs for ${_periodLabel()}',
                                      style: TextStyle(color: Colors.grey.shade600),
                                    ),
                                  ],
                                ),
                              )
                            else
                              ..._records.map(_buildDsrCard),
                          ],
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    final filters = <Map<String, String>>[
      {'key': 'daily', 'label': 'Daily'},
      {'key': 'monthly', 'label': 'Monthly'},
      {'key': 'annual', 'label': 'Annual'},
      {'key': 'range', 'label': 'Date Range'},
    ];

    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: filters.map((filter) {
                final selected = _period == filter['key'];
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(filter['label']!),
                    selected: selected,
                    selectedColor: const Color(0xFF9B1B1B).withValues(alpha: 0.15),
                    labelStyle: TextStyle(
                      color: selected ? const Color(0xFF9B1B1B) : Colors.black87,
                      fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                    ),
                    onSelected: (_) async {
                      if (filter['key'] == 'range') {
                        await _pickRange();
                        return;
                      }
                      setState(() {
                        _period = filter['key']!;
                      });
                      await _loadDsrList();
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          if (_period == 'range' && _rangeStart != null && _rangeEnd != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _periodLabel(),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildConsolidatedCard() {
    final summary = _consolidated ?? {};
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
            'Consolidated DSR · ${_periodLabel()}',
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
                child: _metric('Total Sales', _formatMoney(summary['total_sales'])),
              ),
              Expanded(
                child: _metric('Expenses', _formatMoney(summary['total_expenses'])),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _metric('DSRs', '${summary['total_dsr_entries'] ?? 0}'),
              ),
              Expanded(
                child: _metric('Orders', '${summary['total_orders'] ?? 0}'),
              ),
              Expanded(
                child: _metric('Approved', '${summary['approved_days'] ?? 0}'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value) {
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

  Widget _buildDsrCard(Map<String, dynamic> dsr) {
    final status = dsr['status']?.toString() ?? '';
    return InkWell(
      onTap: () {
        final id = dsr['dwr_id'];
        if (id == null) return;
        Navigator.pushNamed(
          context,
          '/dsr-detail',
          arguments: {
            'dwrId': id is int ? id : int.tryParse(id.toString()),
            'readOnly': true,
          },
        ).then((_) => _loadDsrList());
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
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
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      if (dsr['dwr_number'] != null)
                        Text(
                          'DSR #${dsr['dwr_number']}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade600,
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _statusColor(status).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    status.toUpperCase(),
                    style: TextStyle(
                      color: _statusColor(status),
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Expense: ${_formatMoney(dsr['expenses'])}',
              style: const TextStyle(
                color: Color(0xFF9B1B1B),
                fontWeight: FontWeight.w600,
              ),
            ),
            if ((dsr['remarks']?.toString() ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                dsr['remarks'].toString(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                'View details',
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
