import 'package:flutter/material.dart';
import '../../services/order_service.dart';
import '../../services/address_service.dart';
import '../../models/address_model.dart';
import 'package:intl/intl.dart';
import 'dart:async';
import '../../services/auth_service.dart';
import '../../models/user_model.dart';
import 'package:mobile_scanner/mobile_scanner.dart' hide Address;
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../config/api_config.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../widgets/common_bottom_navbar.dart';
import '../../utils/app_utils.dart';

class OrdersPage extends StatefulWidget {
  final bool showAllOrders;

  const OrdersPage({Key? key, this.showAllOrders = false}) : super(key: key);

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  final OrderService _orderService = OrderService();
  final AddressService _addressService = AddressService();
  final AuthService _authService = AuthService();
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearching = false;
  String _searchError = '';
  bool _showSearchDropdown = false;
  bool _isLoading = true;
  bool _isAddressLoading = true;
  String _error = '';
  String? _addressError;
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _sourceOrders = [];
  String _statusFilter = 'all';
  Map<String, dynamic>? _retailerInfo;
  Address? _defaultAddress;
  User? _user;
  bool _isInitialized = false;

  static const List<Map<String, String>> _allStatusOptions = [
    {'value': 'all', 'label': 'All'},
    {'value': 'pending', 'label': 'Pending'},
    {'value': 'confirmed', 'label': 'Confirmed'},
    {'value': 'cancelled', 'label': 'Cancelled'},
    {'value': 'delivered', 'label': 'Delivered'},
  ];

  static const List<Map<String, String>> _activeStatusOptions = [
    {'value': 'all', 'label': 'All'},
    {'value': 'pending', 'label': 'Pending'},
    {'value': 'confirmed', 'label': 'Confirmed'},
  ];

  List<Map<String, String>> get _statusOptions =>
      widget.showAllOrders ? _allStatusOptions : _activeStatusOptions;

  @override
  void initState() {
    super.initState();
    _loadUserAndData();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Check if this is a return navigation from another page
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isInitialized) {
        _fetchOrders();
      }
    });
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _loadUserAndData() async {
    try {
      final user = await _authService.getUser();
      if (mounted) {
        setState(() {
          _user = user;
          _isInitialized = true;
        });
        _fetchOrders();
        if (_user?.role.toLowerCase() == 'customer') {
          _loadDefaultAddress();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isInitialized = true;
        });
      }
    }
  }

  void _onSearchChanged() {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      final query = _searchController.text.trim();
      if (query.isNotEmpty) {
        _searchOrders(query);
      } else {
        setState(() {
          _searchResults = [];
          _showSearchDropdown = false;
          _fetchOrders(); // Reset to show all orders
        });
      }
    });
  }

  Future<void> _searchOrders(String query, {bool applyStatusFilter = true}) async {
    setState(() {
      _isSearching = true;
      _searchError = '';
      _showSearchDropdown = true;
    });
    try {
      final results = _user?.role.toLowerCase() == 'admin'
          ? await _orderService.adminSearchOrders(query)
          : _user?.role.toLowerCase() == 'employee'
          ? await _orderService.employeeSearchOrders(query)
          : await _orderService.searchOrders(query);
      setState(() {
        _searchResults = applyStatusFilter ? _filterOrdersByStatus(results) : results;
        _isSearching = false;
        _showSearchDropdown = true;
      });
    } catch (e) {
      setState(() {
        _searchError = e.toString();
        _isSearching = false;
        _showSearchDropdown = true;
      });
    }
  }

  void _onSearchResultTap(Map<String, dynamic> order) {
    setState(() {
      _showSearchDropdown = false;
      _searchController.text = '';
    });
    Navigator.pushNamed(
      context,
      '/order-details',
      arguments: order['ORDER_ID'],
    );
  }

  void _onShowAllResults() {
    setState(() {
      _showSearchDropdown = false;
      if (_searchResults.isNotEmpty) {
        _sourceOrders = List<Map<String, dynamic>>.from(_searchResults);
        _orders = _filterOrdersByStatus(_sourceOrders);
      }
    });
  }

  Future<void> _fetchOrders() async {
    try {
      setState(() {
        _isLoading = true;
        _error = '';
      });

      final token = await _authService.getToken();
      if (token == null) throw Exception('No authentication token found');
      
      Map<String, dynamic> response;
      http.Response apiResponse;
      
      if (_user?.role.toLowerCase() == 'admin') {
        // Admin: fetch all orders with pending status
        apiResponse = await http.get(
          Uri.parse('${ApiConfig.baseUrl}/api/admin/fetch-all-orders?limit=50'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
        );
      } else if (_user?.role.toLowerCase() == 'employee') {
        // Employee: fetch orders with confirmed status and limit of 5
        apiResponse = await http.get(
          Uri.parse('${ApiConfig.baseUrl}/api/employee/orders?limit=50'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
        );
      } else {
        // Customer: fetch customer orders
        apiResponse = await http.get(
          Uri.parse('${ApiConfig.baseUrl}/api/orders/list'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
        );
      }
      
      if (apiResponse.statusCode == 200) {
        response = jsonDecode(apiResponse.body);
      } else {
        throw Exception('Failed to load orders: ${apiResponse.statusCode}');
      }

      setState(() {
        if (_user?.role.toLowerCase() == 'employee') {
          _sourceOrders = (response['data']['orders'] as List).cast<Map<String, dynamic>>();
        } else if (_user?.role.toLowerCase() == 'admin') {
          _sourceOrders = (response['data']['orders'] as List).cast<Map<String, dynamic>>();
          _retailerInfo = null;
        } else {
          _sourceOrders = (response['data']['orders'] as List).cast<Map<String, dynamic>>();
          _retailerInfo = response['data']['retailer_info'] as Map<String, dynamic>?;
        }
        _orders = _filterOrdersByStatus(_sourceOrders);
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _loadDefaultAddress() async {
    setState(() {
      _isAddressLoading = true;
      _addressError = null;
    });
    try {
      final address = await _addressService.getDefaultAddress();
      setState(() {
        _defaultAddress = address;
        _isAddressLoading = false;
      });
    } catch (e) {
      setState(() {
        _addressError = e.toString();
        _isAddressLoading = false;
      });
    }
  }

  String _formatDate(dynamic dateStr) {
    if (dateStr == null || dateStr.toString().isEmpty) return '';
    try {
      final date = parseDateTime(dateStr);
      final formatter = DateFormat('hh:mm a, d MMM yyyy');
      return formatter.format(date);
    } catch (_) {
      return dateStr.toString();
    }
  }

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return Colors.orange;
      case 'confirmed':
        return Colors.blue;
      case 'delivered':
        return Colors.green;
      case 'cancelled':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  List<Map<String, dynamic>> _filterOrdersByStatus(List<Map<String, dynamic>> orders) {
    Iterable<Map<String, dynamic>> filtered = orders;
    if (!widget.showAllOrders) {
      filtered = filtered.where((order) {
        final status = (order['ORDER_STATUS'] ?? '').toString().toLowerCase();
        return status == 'pending' || status == 'confirmed';
      });
    }
    if (_statusFilter != 'all') {
      filtered = filtered.where((order) {
        return (order['ORDER_STATUS'] ?? '').toString().toLowerCase() == _statusFilter;
      });
    }
    return filtered.toList();
  }

  void _onStatusFilterChanged(String? value) {
    if (value == null) return;
    setState(() {
      _statusFilter = value;
      _orders = _filterOrdersByStatus(_sourceOrders);
    });
    final query = _searchController.text.trim();
    if (query.isNotEmpty) {
      _searchOrders(query);
    }
  }

  Future<void> _openRetailerSelection() async {
    final result = await Navigator.pushNamed(context, '/retailer-selection');
    if (result == true) {
      // Refresh orders if a retailer was selected
      _fetchOrders();
    }
  }

  String? _orderRetailerPhoto(Map<String, dynamic> order) {
    final candidates = [
      order['RET_PHOTO'],
      order['retailer_photo'],
      if (order['RETAILER_INFO'] is Map) (order['RETAILER_INFO'] as Map)['RET_PHOTO'],
      _retailerInfo?['RET_PHOTO'],
    ];
    for (final candidate in candidates) {
      final photo = candidate?.toString().trim() ?? '';
      if (photo.isNotEmpty && photo != 'default-photo.jpg') {
        return photo;
      }
    }
    return null;
  }

  Widget _buildOrderListAvatar(Map<String, dynamic> order, {double size = 48}) {
    final photo = _orderRetailerPhoto(order);
    if (photo != null) {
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
        size: size * 0.5,
      ),
    );
  }

  Future<void> _openQRCodeScanner() async {
    // Check camera permission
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

    // Navigate to QR scanner
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => QRCodeScannerPage(
          onQRCodeScanned: _onOrderQrScanned,
          title: 'Scan Order QR Code',
        ),
      ),
    );
  }

  Future<void> _onOrderQrScanned(String qrCode) async {
    final query = qrCode.trim();
    if (query.isEmpty) return;
    _searchController.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    await _searchOrders(query, applyStatusFilter: false);
    if (!mounted) return;
    if (_searchResults.length == 1) {
      _onSearchResultTap(_searchResults.first);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F6F9),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF8F6F9),
        elevation: 0,
        title: _user?.role.toLowerCase() == 'admin' || _user?.role.toLowerCase() == 'employee'
          ? Text(
              widget.showAllOrders ? 'All Orders' : 'Orders',
              style: const TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            )
          : Row(
          children: [
            const Icon(Icons.location_on, color: Colors.black, size: 22),
            const SizedBox(width: 6),
            Expanded(
              child: GestureDetector(
                onTap: () {
                  Navigator.pushNamed(context, '/address-list');
                },
                child: _isAddressLoading
                    ? const SizedBox(
                        height: 18,
                        child: LinearProgressIndicator(minHeight: 2),
                      )
                    : _defaultAddress != null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _defaultAddress!.addressType.isNotEmpty
                                    ? _defaultAddress!.addressType
                                    : 'Default Address',
                                style: const TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                '${_defaultAddress!.address}, ${_defaultAddress!.city}, ${_defaultAddress!.state}',
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          )
                        : Text(
                            _addressError != null
                                ? 'No address found'
                                : 'No address set',
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 12,
                            ),
                          ),
              ),
            ),
          ],
        ),
        toolbarHeight: _user?.role.toLowerCase() == 'admin' || _user?.role.toLowerCase() == 'employee' ? 56 : 60,
      ),
      body: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: 'Search your orders',
                          prefixIcon: const Icon(Icons.search),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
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
                        onTap: _openQRCodeScanner,
                        borderRadius: BorderRadius.circular(12),
                        child: const SizedBox(
                          width: 48,
                          height: 48,
                          child: Icon(Icons.camera_alt_outlined, color: Color(0xFF9B1B1B)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Review Orders',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    Container(
                      width: 132,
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
              ),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _error.isNotEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  _error,
                                  style: const TextStyle(color: Colors.red),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 16),
                                ElevatedButton(
                                  onPressed: _fetchOrders,
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          )
                        : _orders.isEmpty
                            ? Center(
                                child: Text(
                                  _statusFilter == 'all'
                                      ? (widget.showAllOrders
                                          ? 'No orders found'
                                          : 'No pending or confirmed orders found')
                                      : 'No ${_statusOptions.firstWhere((option) => option['value'] == _statusFilter)['label']} orders found',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    color: Colors.grey,
                                  ),
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: () async {
                                  // Clear search results when refreshing
                                  setState(() {
                                    _searchController.clear();
                                    _searchResults = [];
                                    _showSearchDropdown = false;
                                  });
                                  await _fetchOrders();
                                },
                                color: const Color(0xFF9B1B1B),
                                backgroundColor: Colors.white,
                                strokeWidth: 2.5,
                                displacement: 40,
                                child: ListView.separated(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.only(top: 8, bottom: 16),
                                  itemCount: _orders.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1, color: Colors.transparent),
                                  itemBuilder: (context, index) {
                                    final order = _orders[index];
                                    return GestureDetector(
                                      onTap: () {
                                        Navigator.pushNamed(context, '/order-details', arguments: order);
                                      },
                                      child: Container(
                                        color: Colors.white,
                                        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                                        padding: const EdgeInsets.all(12),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            _buildOrderListAvatar(order),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Order No - ${formatOrderNumber(order['ORDER_NUMBER'])}',
                                                    style: const TextStyle(
                                                      fontWeight: FontWeight.bold,
                                                      fontSize: 15,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    _formatDate(order['CREATED_DATE']),
                                                    style: const TextStyle(
                                                      color: Colors.grey,
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    '₹${parseDouble(order['ORDER_TOTAL']).toStringAsFixed(2)}',
                                                    style: const TextStyle(
                                                      color: Color(0xFFFE6A00),
                                                      fontWeight: FontWeight.bold,
                                                      fontSize: 16,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    order['ORDER_STATUS'].toString().toUpperCase(),
                                                    style: TextStyle(
                                                      color: _getStatusColor((order['ORDER_STATUS'] ?? '').toString()),
                                                      fontWeight: FontWeight.bold,
                                                      fontSize: 14,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
              ),
            ],
          ),
          if (_showSearchDropdown && _searchController.text.trim().isNotEmpty)
            Positioned(
              left: 16,
              right: 16,
              top: 60,
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  constraints: const BoxConstraints(maxHeight: 400),
                  child: _isSearching
                      ? const Padding(
                          padding: EdgeInsets.all(24.0),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : _searchError.isNotEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Text(_searchError, style: const TextStyle(color: Colors.red)),
                            )
                          : _searchResults.isEmpty
                              ? const Padding(
                                  padding: EdgeInsets.all(16.0),
                                  child: Text('No orders found'),
                                )
                              : ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: _searchResults.length + 1,
                                  separatorBuilder: (_, __) => const Divider(height: 1),
                                  itemBuilder: (context, index) {
                                    if (index == _searchResults.length) {
                                      return ListTile(
                                        title: Text.rich(
                                          TextSpan(
                                            text: 'Show all results for ',
                                            style: const TextStyle(color: Colors.black),
                                            children: [
                                              TextSpan(
                                                text: _searchController.text.trim(),
                                                style: const TextStyle(color: Color(0xFF9B1B1B), fontWeight: FontWeight.bold),
                                              ),
                                            ],
                                          ),
                                        ),
                                        onTap: _onShowAllResults,
                                      );
                                    }
                                    final order = _searchResults[index];
                                    return ListTile(
                                      title: Text(
                                        'Order ${formatOrderNumber(order['ORDER_NUMBER'])}',
                                        style: const TextStyle(fontWeight: FontWeight.bold),
                                      ),
                                      subtitle: Text(
                                        _formatDate(order['CREATED_DATE']),
                                        style: const TextStyle(color: Colors.grey),
                                      ),
                                      trailing: Text(
                                        '₹${formatMoney(order['ORDER_TOTAL'])}',
                                        style: const TextStyle(
                                          color: Color(0xFFFE6A00),
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      onTap: () => _onSearchResultTap(order),
                                    );
                                  },
                                ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: CommonBottomNavBar(
        currentIndex: 0, // Orders page is the ORDERS tab
        user: _user,
      ),
      floatingActionButton: _user?.role.toLowerCase() == 'employee'
          ? FloatingActionButton(
              backgroundColor: const Color(0xFF9B1B1B),
              onPressed: _openRetailerSelection,
              child: const Icon(Icons.store, color: Colors.white),
            )
          : null,
    );
  }
}

class QRCodeScannerPage extends StatefulWidget {
  final Future<void> Function(String) onQRCodeScanned;
  final String title;
  
  const QRCodeScannerPage({
    Key? key,
    required this.onQRCodeScanned,
    this.title = 'Scan QR Code',
  }) : super(key: key);

  @override
  State<QRCodeScannerPage> createState() => _QRCodeScannerPageState();
}

class _QRCodeScannerPageState extends State<QRCodeScannerPage> {
  final MobileScannerController cameraController = MobileScannerController(
    detectionSpeed: DetectionSpeed.unrestricted,
    facing: CameraFacing.back,
  );
  bool isProcessing = false;

  @override
  void dispose() {
    cameraController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.title,
          style: const TextStyle(color: Colors.white),
        ),
        actions: [
          IconButton(
            icon: ValueListenableBuilder(
              valueListenable: cameraController.torchState,
              builder: (context, state, child) {
                switch (state) {
                  case TorchState.off:
                    return const Icon(Icons.flash_off, color: Colors.white);
                  case TorchState.on:
                    return const Icon(Icons.flash_on, color: Colors.yellow);
                }
              },
            ),
            onPressed: () => cameraController.toggleTorch(),
          ),
          IconButton(
            icon: ValueListenableBuilder(
              valueListenable: cameraController.cameraFacingState,
              builder: (context, state, child) {
                return const Icon(Icons.camera_front, color: Colors.white);
              },
            ),
            onPressed: () => cameraController.switchCamera(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: cameraController,
            fit: BoxFit.cover,
            onDetect: (capture) async {
              if (!isProcessing) {
                final List<Barcode> barcodes = capture.barcodes;
                if (barcodes.isNotEmpty) {
                  final barcode = barcodes.first;
                  if (barcode.rawValue != null) {
                    setState(() {
                      isProcessing = true;
                    });
                    
                    try {
                      debugPrint('QR Code detected: ${barcode.rawValue!}');
                      
                      // Close the scanner first
                      Navigator.pop(context);
                      
                      // Then call the callback function
                      await widget.onQRCodeScanned(barcode.rawValue!);
                    } catch (e) {
                      debugPrint('Error processing QR code: $e');
                      // Reset processing state on error
                      if (mounted) {
                        setState(() {
                          isProcessing = false;
                        });
                      }
                    }
                  }
                }
              }
            },
          ),
          // Full-frame guides — scan anywhere in the camera view
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _FullFrameCornerPainter()),
            ),
          ),
          Positioned(
            bottom: 100,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.all(16),
              child: Text(
                isProcessing
                    ? 'Processing...'
                    : 'Point the camera at a QR code to scan',
                style: TextStyle(
                  color: isProcessing ? Colors.yellow : Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  shadows: const [
                    Shadow(color: Colors.black54, blurRadius: 6),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FullFrameCornerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF9B1B1B)
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const inset = 24.0;
    const len = 36.0;
    const left = inset;
    const top = inset + 40;
    final right = size.width - inset;
    final bottom = size.height - inset - 80;

    canvas.drawLine(const Offset(left, top), const Offset(left + len, top), paint);
    canvas.drawLine(const Offset(left, top), const Offset(left, top + len), paint);
    canvas.drawLine(Offset(right, top), Offset(right - len, top), paint);
    canvas.drawLine(Offset(right, top), Offset(right, top + len), paint);
    canvas.drawLine(Offset(left, bottom), Offset(left + len, bottom), paint);
    canvas.drawLine(Offset(left, bottom), Offset(left, bottom - len), paint);
    canvas.drawLine(Offset(right, bottom), Offset(right - len, bottom), paint);
    canvas.drawLine(Offset(right, bottom), Offset(right, bottom - len), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

 
