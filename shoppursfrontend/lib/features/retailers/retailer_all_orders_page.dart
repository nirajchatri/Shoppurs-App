import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../services/retailer_service.dart';
import '../../utils/app_utils.dart';
import '../orders/orders_page.dart';

class RetailerAllOrdersPage extends StatefulWidget {
  const RetailerAllOrdersPage({Key? key}) : super(key: key);

  @override
  State<RetailerAllOrdersPage> createState() => _RetailerAllOrdersPageState();
}

class _RetailerAllOrdersPageState extends State<RetailerAllOrdersPage> {
  final RetailerService _retailerService = RetailerService();
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  int? _retailerId;
  String _retailerName = 'Retailer Orders';
  String? _retailerPhoto;

  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _orders = [];
  Map<String, dynamic> _salesSummary = {
    'total_orders': 0,
    'total_sales_amount': 0,
    'total_items_sold': 0,
    'average_order_value': 0,
  };

  DateTime? _startDate;
  DateTime? _endDate;
  String _statusFilter = 'all';

  static const List<Map<String, String>> _statusOptions = [
    {'value': 'all', 'label': 'All'},
    {'value': 'pending', 'label': 'Pending'},
    {'value': 'confirmed', 'label': 'Confirmed'},
    {'value': 'delivered', 'label': 'Delivered'},
    {'value': 'cancelled', 'label': 'Cancelled'},
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_retailerId != null) return;

    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      final map = Map<String, dynamic>.from(args);
      _retailerId = parseInt(map['retailerId']);
      _retailerName = map['retailerName']?.toString() ?? _retailerName;
      _retailerPhoto = map['retailerPhoto']?.toString();
    } else {
      _retailerId = parseRouteId(args);
    }

    if (_retailerId == null) {
      setState(() {
        _error = 'Retailer ID not found';
        _isLoading = false;
      });
      return;
    }

    _searchController.addListener(_onSearchChanged);
    _loadOrders();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _loadOrders();
    });
  }

  String? _formatApiDate(DateTime? date) {
    if (date == null) return null;
    return DateFormat('yyyy-MM-dd').format(date);
  }

  Future<void> _pickDate({required bool isStart}) async {
    final initial = isStart
        ? (_startDate ?? DateTime.now().subtract(const Duration(days: 30)))
        : (_endDate ?? DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
        if (_endDate != null && _endDate!.isBefore(_startDate!)) {
          _endDate = _startDate;
        }
      } else {
        _endDate = picked;
        if (_startDate != null && _startDate!.isAfter(_endDate!)) {
          _startDate = _endDate;
        }
      }
    });
    _loadOrders();
  }

  Future<void> _loadOrders({bool openSingleMatch = false}) async {
    if (_retailerId == null) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final data = await _retailerService.getRetailerOrders(
        _retailerId!,
        query: _searchController.text.trim(),
        startDate: _formatApiDate(_startDate),
        endDate: _formatApiDate(_endDate),
        status: _statusFilter,
      );

      if (!mounted) return;

      final retailer = data['retailer'] is Map
          ? Map<String, dynamic>.from(data['retailer'] as Map)
          : null;
      final orders = List<Map<String, dynamic>>.from(
        (data['orders'] as List? ?? const []).map(
          (item) => Map<String, dynamic>.from(item as Map),
        ),
      );
      setState(() {
        _orders = orders;
        _salesSummary = Map<String, dynamic>.from(
          data['sales_summary'] as Map? ?? _salesSummary,
        );
        if (retailer != null) {
          _retailerName =
              retailer['RET_SHOP_NAME']?.toString() ??
              retailer['RET_NAME']?.toString() ??
              _retailerName;
          _retailerPhoto = retailer['RET_PHOTO']?.toString() ?? _retailerPhoto;
        }
        _isLoading = false;
      });

      if (openSingleMatch && orders.length == 1 && mounted) {
        Navigator.pushNamed(
          context,
          '/order-details',
          arguments: orders.first['order_id'],
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  void _onStatusFilterChanged(String? value) {
    if (value == null) return;
    setState(() => _statusFilter = value);
    _loadOrders();
  }

  Future<void> _openInvoiceQrScanner() async {
    final status = await Permission.camera.status;
    if (!status.isGranted) {
      final result = await Permission.camera.request();
      if (!result.isGranted) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Camera permission is required for QR code scanning'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
    }

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => QRCodeScannerPage(
          onQRCodeScanned: _onInvoiceQrScanned,
          title: 'Scan Invoice QR Code',
        ),
      ),
    );
  }

  Future<void> _onInvoiceQrScanned(String qrCode) async {
    final query = qrCode.trim();
    if (query.isEmpty) return;

    _debounce?.cancel();
    _searchController.removeListener(_onSearchChanged);
    setState(() {
      _statusFilter = 'all';
      _startDate = null;
      _endDate = null;
      _searchController.text = query;
    });
    _searchController.addListener(_onSearchChanged);
    await _loadOrders(openSingleMatch: true);
  }

  String _formatDate(dynamic dateStr) {
    if (dateStr == null || dateStr.toString().isEmpty) return '';
    try {
      return DateFormat('dd MMM yyyy, hh:mm a').format(parseDateTime(dateStr));
    } catch (_) {
      return dateStr.toString();
    }
  }

  String _formatCurrency(num amount) => '₹${amount.toStringAsFixed(2)}';

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return Colors.orange;
      case 'delivered':
        return Colors.green;
      case 'cancelled':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  Widget _buildOrderAvatar({double size = 48}) {
    final photo = _retailerPhoto;
    final hasPhoto =
        photo != null && photo.isNotEmpty && photo != 'default-photo.jpg';

    if (hasPhoto) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          mediaUrl(photo, folder: 'retailers/profiles'),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _buildBagFallback(size),
        ),
      );
    }
    return _buildBagFallback(size);
  }

  Widget _buildBagFallback(double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF9B1B1B).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(
        Icons.shopping_bag_outlined,
        color: const Color(0xFF9B1B1B),
        size: size * 0.45,
      ),
    );
  }

  Widget _buildSummaryCard(String title, String value, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: Colors.grey),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ],
      ),
    );
  }

  Widget _buildSalesSummaryCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Sales Summary',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildSummaryCard(
                  'Total Orders',
                  (_salesSummary['total_orders'] ?? 0).toString(),
                  Icons.shopping_bag_outlined,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildSummaryCard(
                  'Total Sales',
                  _formatCurrency(parseDouble(_salesSummary['total_sales_amount'])),
                  Icons.payments_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildSummaryCard(
                  'Items Sold',
                  (_salesSummary['total_items_sold'] ?? 0).toString(),
                  Icons.inventory_2_outlined,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildSummaryCard(
                  'Avg. Order Value',
                  _formatCurrency(parseDouble(_salesSummary['average_order_value'])),
                  Icons.analytics_outlined,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDateChip({
    required String label,
    required DateTime? value,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) {
    final hasValue = value != null;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: Row(
            children: [
              const Icon(Icons.calendar_today, size: 16, color: Color(0xFF9B1B1B)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value != null
                      ? DateFormat('dd MMM yyyy').format(value)
                      : label,
                  style: TextStyle(
                    color: hasValue ? Colors.black87 : Colors.grey.shade600,
                    fontSize: 13,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (hasValue && onClear != null)
                GestureDetector(
                  onTap: onClear,
                  child: const Icon(Icons.clear, size: 16, color: Colors.grey),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F6F9),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF8F6F9),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        title: Text(
          _retailerName,
          style: const TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Column(
        children: [
          Container(
            color: const Color(0xFF9B1B1B),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: 'Search orders by number, customer...',
                          hintStyle: TextStyle(color: Colors.grey.shade400),
                          prefixIcon: const Icon(Icons.search, color: Colors.grey),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, color: Colors.grey),
                                  onPressed: () {
                                    _searchController.clear();
                                    _loadOrders();
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        onTap: _openInvoiceQrScanner,
                        borderRadius: BorderRadius.circular(12),
                        child: const SizedBox(
                          width: 48,
                          height: 48,
                          child: Icon(
                            Icons.qr_code_scanner,
                            color: Color(0xFF9B1B1B),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _buildDateChip(
                      label: 'From date',
                      value: _startDate,
                      onTap: () => _pickDate(isStart: true),
                      onClear: () {
                        setState(() => _startDate = null);
                        _loadOrders();
                      },
                    ),
                    const SizedBox(width: 12),
                    _buildDateChip(
                      label: 'To date',
                      value: _endDate,
                      onTap: () => _pickDate(isStart: false),
                      onClear: () {
                        setState(() => _endDate = null);
                        _loadOrders();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _error != null
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(_error!, style: const TextStyle(color: Colors.red)),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: _loadOrders,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _loadOrders,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        _buildSalesSummaryCard(),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Orders',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            Container(
                              width: 140,
                              height: 40,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: _statusFilter,
                                  isExpanded: true,
                                  icon: const Icon(Icons.keyboard_arrow_down),
                                  items: _statusOptions
                                      .map(
                                        (option) => DropdownMenuItem<String>(
                                          value: option['value'],
                                          child: Text(
                                            option['label']!,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: _onStatusFilterChanged,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (_isLoading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (_orders.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: Text(
                                'No orders found for selected filters',
                                style: TextStyle(color: Colors.grey),
                              ),
                            ),
                          )
                        else
                          ..._orders.map((order) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Material(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () {
                                    Navigator.pushNamed(
                                      context,
                                      '/order-details',
                                      arguments: order['order_id'],
                                    );
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      children: [
                                        _buildOrderAvatar(),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                formatOrderNumber(order['order_number']),
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 14,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                _formatDate(order['order_date']),
                                                style: const TextStyle(
                                                  color: Colors.grey,
                                                  fontSize: 12,
                                                ),
                                              ),
                                              if ((order['customer_name']
                                                          ?.toString() ??
                                                      '')
                                                  .isNotEmpty) ...[
                                                const SizedBox(height: 2),
                                                Text(
                                                  order['customer_name']
                                                      .toString(),
                                                  style: TextStyle(
                                                    color: Colors.grey.shade700,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              _formatCurrency(
                                                parseDouble(
                                                  order['total_amount'],
                                                ),
                                              ),
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: _getStatusColor(
                                                  order['status']?.toString() ??
                                                      '',
                                                ).withValues(alpha: 0.1),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                (order['status']?.toString() ??
                                                        '')
                                                    .toUpperCase(),
                                                style: TextStyle(
                                                  color: _getStatusColor(
                                                    order['status']
                                                            ?.toString() ??
                                                        '',
                                                  ),
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
