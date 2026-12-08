import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../services/auth_service.dart';
import '../../config/api_config.dart';
import '../../widgets/common_bottom_navbar.dart';
import '../../models/user_model.dart';
import '../../utils/app_utils.dart';

class SelfRetailerDetailPage extends StatefulWidget {
  const SelfRetailerDetailPage({Key? key}) : super(key: key);

  @override
  State<SelfRetailerDetailPage> createState() => _SelfRetailerDetailPageState();
}

class _SelfRetailerDetailPageState extends State<SelfRetailerDetailPage> {
  final AuthService _authService = AuthService();
  Map<String, dynamic>? retailerData;
  bool isLoading = true;
  String? error;
  bool isLocationLoading = false;
  double? currentLat;
  double? currentLong;
  User? _user;
  String _period = 'daily'; // daily | monthly | annual | range
  DateTimeRange? _dateRange;

  @override
  void initState() {
    super.initState();
    _loadUser();
    _fetchRetailerData();
  }

  Future<void> _loadUser() async {
    final user = await _authService.getUser();
    if (mounted) {
      setState(() {
        _user = user;
      });
    }
  }

  Future<Map<String, double?>> _getCurrentLocation() async {
    try {
      // Check if location services are enabled
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        debugPrint('Location services are disabled.');
        return {'lat': null, 'long': null};
      }

      // Check location permissions
      var status = await Permission.location.status;
      if (status.isDenied) {
        status = await Permission.location.request();
        if (status.isDenied) {
          debugPrint('Location permission denied');
          return {'lat': null, 'long': null};
        }
      }

      if (status.isPermanentlyDenied) {
        debugPrint('Location permission permanently denied');
        return {'lat': null, 'long': null};
      }

      // Get current position
      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 10),
      );

      return {
        'lat': position.latitude,
        'long': position.longitude,
      };
    } catch (e) {
      debugPrint('Error getting location: $e');
      return {'lat': null, 'long': null};
    }
  }

  Future<void> _useMapLocation() async {
    setState(() {
      isLocationLoading = true;
    });

    try {
      final location = await _getCurrentLocation();
      
      if (location['lat'] != null && location['long'] != null) {
        setState(() {
          currentLat = location['lat'];
          currentLong = location['long'];
        });

        // Show success message
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Location updated successfully'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );

        // Refresh data with new location
        _fetchRetailerData();
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not get location. Please try again.'),
            backgroundColor: Colors.orange,
            duration: Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Error getting location. Please try again.'),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 3),
        ),
      );
    } finally {
      setState(() {
        isLocationLoading = false;
      });
    }
  }

  String _formatDateParam(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _selectPeriod(String period) async {
    if (period == 'range') {
      final now = DateTime.now();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(now.year - 5),
        lastDate: now,
        initialDateRange: _dateRange ??
            DateTimeRange(
              start: now.subtract(const Duration(days: 7)),
              end: now,
            ),
      );
      if (picked == null) return;
      setState(() {
        _period = 'range';
        _dateRange = picked;
      });
    } else {
      setState(() {
        _period = period;
        if (period != 'range') _dateRange = null;
      });
    }
    await _fetchRetailerData();
  }

  Future<void> _fetchRetailerData() async {
    setState(() {
      isLoading = true;
      error = null;
    });

    try {
      final token = await _authService.getToken();
      if (token == null) throw Exception('No authentication token found');

      // Build URL with location + purchase analytics filters
      String url = ApiConfig.retailersMyRetailer;
      final Map<String, String> queryParams = {
        'period': _period,
      };
      
      if (currentLat != null && currentLong != null) {
        queryParams['lat'] = currentLat.toString();
        queryParams['long'] = currentLong.toString();
      }
      if (_period == 'range' && _dateRange != null) {
        queryParams['startDate'] = _formatDateParam(_dateRange!.start);
        queryParams['endDate'] = _formatDateParam(_dateRange!.end);
      }
      
      final uri = Uri.parse(url).replace(queryParameters: queryParams);
      url = uri.toString();

      final response = await http.get(
        Uri.parse(url),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );

      final data = jsonDecode(response.body);
      if (data['success'] == true) {
        setState(() {
          retailerData = data['data'];
          isLoading = false;
        });
      } else {
        throw Exception(data['message'] ?? 'Failed to fetch retailer data');
      }
    } catch (e) {
      setState(() {
        error = e.toString();
        isLoading = false;
      });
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
          'My Retailer Details',
          style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        centerTitle: false,
        actions: [
          IconButton(
            icon: Icon(
              Icons.my_location,
              color: currentLat != null && currentLong != null ? Colors.green : Colors.black,
            ),
            onPressed: isLocationLoading ? null : _useMapLocation,
          ),
          IconButton(
            icon: const Icon(Icons.edit, color: Colors.black),
            onPressed: () => Navigator.pushNamed(
              context, 
              '/edit-retailer',
              arguments: retailerData?['retailer']
            ).then((_) => _fetchRetailerData()),
          ),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(error!, style: const TextStyle(color: Colors.red)),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _fetchRetailerData,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 8),
                        if (isLocationLoading)
                          Container(
                            margin: const EdgeInsets.symmetric(horizontal: 16),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade50,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.blue.shade200),
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation<Color>(Colors.blue.shade600),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Getting location...',
                                  style: TextStyle(
                                    color: Colors.blue.shade700,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (currentLat != null && currentLong != null)
                          Container(
                            margin: const EdgeInsets.symmetric(horizontal: 16),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.green.shade50,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.green.shade200),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.location_on,
                                  color: Colors.green.shade600,
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Location: ${currentLat!.toStringAsFixed(4)}, ${currentLong!.toStringAsFixed(4)}',
                                    style: TextStyle(
                                      color: Colors.green.shade700,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (isLocationLoading || (currentLat != null && currentLong != null))
                          const SizedBox(height: 8),
                        _buildShopInfo(),
                        const SizedBox(height: 16),
                        _buildPeriodFilters(),
                        const SizedBox(height: 12),
                        _buildSalesSummary(),
                        const SizedBox(height: 18),
                        _buildSalesChart(),
                        const SizedBox(height: 18),
                        _buildTopProducts(),
                        const SizedBox(height: 18),
                        _buildRecentOrders(),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
      bottomNavigationBar: CommonBottomNavBar(
        currentIndex: 2,
        user: _user,
      ),
    );
  }

  String _shopQrData(Map<String, dynamic> retailer) {
    final mobile = retailer['RET_MOBILE_NO']?.toString().trim() ?? '';
    final digits = mobile.replaceAll(RegExp(r'[^\d]'), '');
    if (digits.isEmpty) return '';
    // Match backend QR payload so scanners resolve via get-retailer-by-phone
    if (digits.length == 10) return '+91$digits';
    if (digits.startsWith('91') && digits.length == 12) return '+$digits';
    return mobile.startsWith('+') ? mobile : '+91$digits';
  }

  Widget _buildShopQrImage({required String data, required double size}) {
    return QrImageView(
      data: data,
      version: QrVersions.auto,
      size: size,
      padding: EdgeInsets.zero,
      backgroundColor: Colors.white,
      eyeStyle: const QrEyeStyle(
        eyeShape: QrEyeShape.square,
        color: Color(0xFF000000),
      ),
      dataModuleStyle: const QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square,
        color: Color(0xFF000000),
      ),
      errorStateBuilder: (context, error) => SizedBox(
        width: size,
        height: size,
        child: const Center(
          child: Icon(Icons.qr_code, size: 64, color: Colors.grey),
        ),
      ),
    );
  }

  Widget _buildShopAvatar(Map<String, dynamic> retailer, {double size = 52}) {
    final photo = retailer['RET_PHOTO']?.toString() ?? '';
    final hasPhoto =
        photo.isNotEmpty && photo != 'null' && photo != 'default-photo.jpg';
    return ClipOval(
      child: hasPhoto
          ? Image.network(
              mediaUrl(photo, folder: 'retailers/profiles'),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _shopAvatarFallback(size),
            )
          : _shopAvatarFallback(size),
    );
  }

  Widget _shopAvatarFallback(double size) {
    return Container(
      width: size,
      height: size,
      color: const Color(0xFF9B1B1B).withValues(alpha: 0.1),
      child: Icon(Icons.store, size: size * 0.5, color: const Color(0xFF9B1B1B)),
    );
  }

  void _shareShopQr(Map<String, dynamic> retailer) {
    final qrData = _shopQrData(retailer);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Shop QR for ${retailer['RET_SHOP_NAME'] ?? retailer['RET_NAME']} ($qrData)',
        ),
        backgroundColor: Colors.green,
      ),
    );
  }

  void _showShopQrSidePanel(Map<String, dynamic> retailer) {
    final qrData = _shopQrData(retailer);
    if (qrData.isEmpty) return;

    final shopName =
        retailer['RET_SHOP_NAME'] ?? retailer['RET_NAME'] ?? 'Shop';
    final mobileLabel = retailer['RET_MOBILE_NO']?.toString() ?? 'N/A';
    final screen = MediaQuery.of(context).size;

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Shop QR Code',
      barrierColor: Colors.black.withValues(alpha: 0.45),
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: screen.width * 0.92,
              height: screen.height * 0.94,
              margin: EdgeInsets.only(
                top: screen.height * 0.03,
                bottom: screen.height * 0.03,
                right: 8,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 24,
                    offset: const Offset(-4, 0),
                  ),
                ],
              ),
              child: SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                      child: Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.arrow_back),
                          ),
                          const Expanded(
                            child: Text(
                              'Shop QR',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                                color: Color(0xFF9B1B1B),
                              ),
                            ),
                          ),
                          const SizedBox(width: 48),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: Row(
                        children: [
                          _buildShopAvatar(retailer, size: 56),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  shopName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  mobileLabel,
                                  style: TextStyle(
                                    color: Colors.grey.shade700,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xFFE8B4B4),
                                    Color(0xFF9B1B1B),
                                  ],
                                ),
                              ),
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  children: [
                                    _buildShopQrImage(data: qrData, size: 220),
                                    const SizedBox(height: 12),
                                    Text(
                                      mobileLabel,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF9B1B1B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _shareShopQr(retailer),
                                    icon: const Icon(Icons.share, size: 18),
                                    label: const Text('Share QR'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF9B1B1B),
                                      side: BorderSide(
                                        color: Colors.grey.shade300,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () {
                                      ScaffoldMessenger.of(this.context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'QR ready — long-press or screenshot to save',
                                          ),
                                          backgroundColor: Colors.green,
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.download, size: 18),
                                    label: const Text('Download'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF9B1B1B),
                                      side: BorderSide(
                                        color: Colors.grey.shade300,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade50,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                'Scan this QR code to open the shop using mobile number $mobileLabel',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.blue.shade700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  }

  Widget _buildShopInfo() {
    final retailer = retailerData?['retailer'];
    if (retailer == null) return const SizedBox();
    final hasQr = _shopQrData(retailer).isNotEmpty;
    final shopName = retailer['RET_SHOP_NAME'] ?? 'Shop Name';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  shopName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                  ),
                ),
              ),
              if (hasQr)
                Material(
                  color: const Color(0xFF9B1B1B).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    onTap: () => _showShopQrSidePanel(retailer),
                    borderRadius: BorderRadius.circular(10),
                    child: const Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(
                        Icons.qr_code_2,
                        color: Color(0xFF9B1B1B),
                        size: 22,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.grey.withValues(alpha: 0.1),
                spreadRadius: 1,
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: retailer['RET_PHOTO'] != null
                ? Image.network(
                    mediaUrl(retailer['RET_PHOTO'], folder: 'retailers/profiles'),
                    width: double.infinity,
                    height: 200,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) =>
                        Image.asset(
                          'assets/images/user2.png',
                          width: double.infinity,
                          height: 200,
                          fit: BoxFit.cover,
                        ),
                  )
                : Image.asset(
                    'assets/images/user2.png',
                    width: double.infinity,
                    height: 200,
                    fit: BoxFit.cover,
                  ),
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.grey.withValues(alpha: 0.1),
                      spreadRadius: 1,
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.location_on, size: 18, color: Color(0xFF9B1B1B)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${retailer['RET_ADDRESS']}, ${retailer['RET_CITY']}, ${retailer['RET_STATE']} - ${retailer['RET_PIN_CODE']}',
                            style: const TextStyle(
                              color: Colors.black87,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(Icons.phone, size: 18, color: Color(0xFF9B1B1B)),
                        const SizedBox(width: 8),
                        Text(
                          retailer['RET_MOBILE_NO']?.toString() ?? 'N/A',
                          style: const TextStyle(
                            color: Colors.black87,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(Icons.email, size: 18, color: Color(0xFF9B1B1B)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            retailer['RET_EMAIL_ID'] ?? 'N/A',
                            style: const TextStyle(
                              color: Colors.black87,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPeriodFilters() {
    Widget chip(String label, String value) {
      final selected = _period == value;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => _selectPeriod(value),
          selectedColor: const Color(0xFF9B1B1B).withValues(alpha: 0.15),
          labelStyle: TextStyle(
            color: selected ? const Color(0xFF9B1B1B) : Colors.black87,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            fontSize: 13,
          ),
          side: BorderSide(
            color: selected ? const Color(0xFF9B1B1B) : Colors.grey.shade300,
          ),
        ),
      );
    }

    String rangeLabel = 'Date Range';
    if (_period == 'range' && _dateRange != null) {
      rangeLabel =
          '${_formatDateParam(_dateRange!.start)} → ${_formatDateParam(_dateRange!.end)}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              chip('Day', 'daily'),
              chip('Month', 'monthly'),
              chip('Annual', 'annual'),
              chip(rangeLabel, 'range'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSalesSummary() {
    final salesSummary = retailerData?['sales_summary'];
    if (salesSummary == null) return const SizedBox();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Purchase Summary',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSummaryItem(
                'Total Orders',
                salesSummary['total_orders']?.toString() ?? '0',
                Icons.shopping_cart,
                Colors.blue,
              ),
              _buildSummaryItem(
                'Total Purchase',
                'Rs. ${salesSummary['total_sales_amount']?.toString() ?? '0'}',
                Icons.currency_rupee,
                Colors.green,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSummaryItem(
                'Items Bought',
                salesSummary['total_items_sold']?.toString() ?? '0',
                Icons.inventory,
                Colors.orange,
              ),
              _buildSummaryItem(
                'Avg Order',
                'Rs. ${salesSummary['average_order_value']?.toString() ?? '0'}',
                Icons.analytics,
                Colors.purple,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryItem(String title, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: color,
              ),
            ),
            Text(
              title,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.grey,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  String _trendTitle() {
    switch (_period) {
      case 'monthly':
        return 'Purchase Trend (This Month)';
      case 'annual':
        return 'Purchase Trend (This Year)';
      case 'range':
        if (_dateRange != null) {
          return 'Purchase Trend (${_formatDateParam(_dateRange!.start)} → ${_formatDateParam(_dateRange!.end)})';
        }
        return 'Purchase Trend (Date Range)';
      case 'daily':
      default:
        return 'Purchase Trend (Last 7 Days)';
    }
  }

  String _formatTrendLabel(dynamic rawLabel, {required bool monthlyMode}) {
    final text = rawLabel?.toString() ?? '';
    if (text.isEmpty) return '';
    if (monthlyMode || RegExp(r'^\d{4}-\d{2}$').hasMatch(text)) {
      try {
        final parts = text.split('-');
        final month = int.parse(parts[1]);
        const names = [
          'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
          'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
        ];
        return names[(month - 1).clamp(0, 11)];
      } catch (_) {
        return text;
      }
    }
    try {
      final date = DateTime.parse(text).toLocal();
      if (_period == 'monthly' || _period == 'range') {
        return '${date.day}/${date.month}';
      }
      return ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][date.weekday % 7];
    } catch (_) {
      return text;
    }
  }

  Widget _buildSalesChart() {
    final graphData = retailerData?['graph_data'];
    if (graphData == null) return const SizedBox();

    final filterMeta = retailerData?['filter'] as Map?;
    final chartMode = (filterMeta?['chart_mode'] ?? 'daily').toString();
    final monthlyMode = chartMode == 'monthly';

    List trend = graphData['trend'] as List? ?? [];
    if (trend.isEmpty) {
      if (monthlyMode) {
        trend = (graphData['monthly_sales'] as List? ?? [])
            .map((item) => {
                  'label': item['month'],
                  'sales_amount': item['sales_amount'],
                })
            .toList();
      } else {
        trend = (graphData['daily_sales'] as List? ?? [])
            .map((item) => {
                  'label': item['date'],
                  'sales_amount': item['sales_amount'],
                })
            .toList();
      }
    }

    if (trend.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _trendTitle(),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 16),
            const Center(
              child: Text(
                'No purchase data available',
                style: TextStyle(color: Colors.grey),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      );
    }

    final points = trend.length > 12 ? trend.sublist(trend.length - 12) : trend;
    final maxValue = points.fold<double>(0, (max, item) {
      final amount = (item['sales_amount'] as num?)?.toDouble() ?? 0;
      return amount > max ? amount : max;
    });

    const colors = [
      Colors.orange,
      Colors.cyan,
      Colors.purple,
      Colors.amber,
      Colors.pink,
      Colors.blue,
      Colors.red,
      Colors.teal,
      Colors.indigo,
      Colors.brown,
      Colors.deepOrange,
      Colors.green,
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _trendTitle(),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 140,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(points.length, (index) {
                final item = points[index];
                final amount = (item['sales_amount'] as num?)?.toDouble() ?? 0;
                final height = maxValue > 0 ? (amount / maxValue) * 110 : 0.0;
                return Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    height: height.clamp(8.0, 110.0),
                    decoration: BoxDecoration(
                      color: colors[index % colors.length],
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: amount > 0
                        ? Center(
                            child: Text(
                              '₹${amount.toInt()}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          )
                        : null,
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: List.generate(points.length, (index) {
              final item = points[index];
              final label = _formatTrendLabel(
                item['label'] ?? item['date'] ?? item['month'],
                monthlyMode: monthlyMode,
              );
              return Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Colors.grey,
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildTopProducts() {
    final topProducts = retailerData?['top_products'] as List? ?? [];
    
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Top Products',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 12),
          if (topProducts.isEmpty)
            const Center(
              child: Text(
                'No top products data available',
                style: TextStyle(color: Colors.grey),
              ),
            )
          else
            ...topProducts.take(5).map((product) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.shopping_bag, color: Colors.grey, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product['product_name'] ?? 'Product',
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        Text(
                          'Bought: ${product['total_quantity']} units',
                          style: const TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '₹${product['total_amount']}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.green,
                    ),
                  ),
                ],
              ),
            )).toList(),
        ],
      ),
    );
  }

  Widget _buildRecentOrders() {
    final recentOrders = retailerData?['recent_orders'] as List? ?? [];
    
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Recent Orders',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 12),
          if (recentOrders.isEmpty)
            const Center(
              child: Text(
                'No recent orders',
                style: TextStyle(color: Colors.grey),
              ),
            )
          else
            ...recentOrders.take(5).map((order) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.shopping_bag, color: Colors.blue, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Order #${formatOrderNumber(order['order_number'])}',
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        Text(
                          '${order['total_quantity']} items • ${order['customer_name']}',
                          style: const TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '₹${order['total_amount']}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.green,
                        ),
                      ),
                      Text(
                        order['status']?.toString().toUpperCase() ?? 'PENDING',
                        style: TextStyle(
                          fontSize: 12,
                          color: order['status'] == 'completed' ? Colors.green : Colors.orange,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            )).toList(),
        ],
      ),
    );
  }
} 
