import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../config/api_config.dart';
import '../../services/retailer_service.dart';
import '../../services/auth_service.dart';
import '../../models/user_model.dart';
import '../../utils/app_utils.dart';

class RetailerDetailPage extends StatefulWidget {
  const RetailerDetailPage({Key? key}) : super(key: key);

  @override
  State<RetailerDetailPage> createState() => _RetailerDetailPageState();
}

class _RetailerDetailPageState extends State<RetailerDetailPage> {
  final RetailerService _retailerService = RetailerService();
  final AuthService _authService = AuthService();
  final ImagePicker _imagePicker = ImagePicker();
  bool _isLoading = true;
  bool _isUploadingOwnerPhoto = false;
  String? _error;
  Map<String, dynamic>? _retailerData;
  User? _currentUser;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadRetailerDetails();
      _loadCurrentUser();
    });
  }

  Future<void> _loadCurrentUser() async {
    try {
      final user = await _authService.getUser();
      setState(() {
        _currentUser = user;
      });
    } catch (e) {
      debugPrint('Error loading current user: $e');
    }
  }

  Future<void> _editRetailer() async {
    if (_retailerData?['retailer'] == null) return;
    
    final result = await Navigator.pushNamed(
      context,
      '/admin-edit-retailer',
      arguments: _retailerData!['retailer'],
    );
    
    // If the edit was successful, refresh the retailer data
    if (result == true) {
      _loadRetailerDetails();
    }
  }

  Future<void> _uploadOwnerPhoto() async {
    final retailer = _retailerData?['retailer'];
    final retailerId = retailer?['RET_ID'];
    if (retailerId == null) return;

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    final picked = await _imagePicker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1200,
      requestFullMetadata: false,
    );
    if (picked == null) return;

    try {
      setState(() => _isUploadingOwnerPhoto = true);
      final token = await _authService.getToken();
      if (token == null) throw Exception('No authentication token found');

      final role = _currentUser?.role.toLowerCase() ?? 'admin';
      final endpoint = role == 'employee'
          ? '${ApiConfig.baseUrl}/api/employee/retailers/$retailerId/edit'
          : '${ApiConfig.baseUrl}/api/admin/edit-retailer/$retailerId';

      final request = http.MultipartRequest('PUT', Uri.parse(endpoint));
      request.headers['Authorization'] = 'Bearer $token';

      final extension = picked.path.toLowerCase().split('.').last;
      final contentType = extension == 'png'
          ? 'image/png'
          : extension == 'gif'
              ? 'image/gif'
              : 'image/jpeg';

      request.files.add(
        await http.MultipartFile.fromPath(
          'ownerPhoto',
          picked.path,
          contentType: MediaType.parse(contentType),
        ),
      );

      final streamed = await request.send();
      final response = await http.Response.fromStream(streamed);
      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data['success'] == true) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Retail owner photo updated'),
            backgroundColor: Colors.green,
          ),
        );
        await _loadRetailerDetails();
      } else {
        throw Exception(data['message'] ?? 'Failed to upload owner photo');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isUploadingOwnerPhoto = false);
    }
  }

  bool _hasOwnerPhoto(Map<String, dynamic> retailer) {
    final photo = retailer['RET_OWNER_PHOTO']?.toString();
    return photo != null &&
        photo.isNotEmpty &&
        photo != 'null' &&
        photo != 'default-photo.jpg';
  }

  Future<void> _loadRetailerDetails() async {
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args == null) {
      setState(() {
        _error = 'No retailer ID provided';
        _isLoading = false;
      });
      return;
    }

    try {
      // Convert args to int if it's not already
      final retailerId = parseRouteId(args) ?? int.tryParse(args.toString());
      if (retailerId == null) {
        throw Exception('Invalid retailer ID');
      }
      final data = await _retailerService.getRetailerDetails(retailerId);
      setState(() {
        _retailerData = data;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  String _formatDate(dynamic dateStr) {
    if (dateStr == null || dateStr.toString().isEmpty) return '';
    try {
      final date = parseDateTime(dateStr);
      final formatter = DateFormat('dd MMM yyyy, hh:mm a');
      return formatter.format(date);
    } catch (_) {
      return dateStr.toString();
    }
  }

  String _formatCurrency(num amount) {
    return '₹${amount.toStringAsFixed(2)}';
  }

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
          'Retailer Details',
          style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        centerTitle: false,
        actions: [
          if (_currentUser != null && 
              (_currentUser!.role.toLowerCase() == 'admin' || 
               _currentUser!.role.toLowerCase() == 'employee'))
            IconButton(
              icon: const Icon(Icons.edit, color: Colors.black),
              onPressed: () => _editRetailer(),
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _error!,
                        style: const TextStyle(color: Colors.red),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _loadRetailerDetails,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadRetailerDetails,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
                          const SizedBox(height: 16),
                          // Retailer Basic Info
                          _buildRetailerInfo(),
                          const SizedBox(height: 16),
                          // Sales Summary
                          Container(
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
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                                    fontSize: 16,
                    ),
                  ),
                                const SizedBox(height: 16),
                                Builder(
                                  builder: (context) {
                                    final summary = Map<String, dynamic>.from(
                                      (_retailerData?['sales_summary'] as Map?) ??
                                          const {},
                                    );
                                    return Column(
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: _buildSummaryCard(
                                                'Total Orders',
                                                (summary['total_orders'] ?? 0).toString(),
                                                Icons.shopping_bag_outlined,
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: _buildSummaryCard(
                                                'Total Sales',
                                                _formatCurrency(
                                                  parseDouble(summary['total_sales_amount']),
                                                ),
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
                                                (summary['total_items_sold'] ?? 0).toString(),
                                                Icons.inventory_2_outlined,
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: _buildSummaryCard(
                                                'Avg. Order Value',
                                                _formatCurrency(
                                                  parseDouble(summary['average_order_value']),
                                                ),
                                                Icons.analytics_outlined,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          // Recent Orders
                          _buildRecentOrdersSection(),
                          const SizedBox(height: 24),
                        ],
                      ),
          ),
        ),
      ),
    );
  }

  Widget _buildOrderAvatar({double size = 40}) {
    final retailer = _retailerData?['retailer'];
    final photo = retailer?['RET_PHOTO']?.toString();
    final hasPhoto = photo != null && photo.isNotEmpty && photo != 'default-photo.jpg';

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
        size: size * 0.5,
      ),
    );
  }

  void _openAllOrders() {
    final retailer = _retailerData?['retailer'];
    final retailerId = parseInt(retailer?['RET_ID']);
    if (retailerId == null) return;
    Navigator.pushNamed(
      context,
      '/retailer-all-orders',
      arguments: {
        'retailerId': retailerId,
        'retailerName': retailer?['RET_SHOP_NAME'] ?? retailer?['RET_NAME'],
        'retailerPhoto': retailer?['RET_PHOTO'],
      },
    );
  }

  Widget _buildRecentOrdersSection() {
    final recentOrders = List<Map<String, dynamic>>.from(
      (_retailerData?['recent_orders'] as List? ?? const []).map(
        (item) => Map<String, dynamic>.from(item as Map),
      ),
    );
    final orders = recentOrders.take(6).toList();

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
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 8),
          if (orders.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No delivered orders',
                style: TextStyle(color: Colors.grey),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: orders.length,
              separatorBuilder: (_, __) => const Divider(height: 24),
              itemBuilder: (context, index) {
                final order = orders[index];
                return GestureDetector(
                  onTap: () {
                    Navigator.pushNamed(
                      context,
                      '/order-details',
                      arguments: order['order_id'],
                    );
                  },
                  child: Row(
                    children: [
                      _buildOrderAvatar(),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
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
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _formatCurrency(
                              parseDouble(order['total_amount']),
                            ),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _getStatusColor(order['status']?.toString() ?? '')
                                  .withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              (order['status']?.toString() ?? '').toUpperCase(),
                              style: TextStyle(
                                color: _getStatusColor(order['status']?.toString() ?? ''),
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _openAllOrders,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF9B1B1B),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'Show All Orders',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRetailerInfo() {
    final retailer = _retailerData?['retailer'];
    if (retailer == null) return const SizedBox();

    final shopName =
        retailer['RET_SHOP_NAME'] ?? retailer['RET_NAME'] ?? 'Retailer';
    final hasQr = _shopQrData(retailer).isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Retailer photo on top
        Container(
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
                        Container(
                          width: double.infinity,
                          height: 200,
                          color: Colors.grey.shade200,
                          child: const Icon(Icons.store, size: 80, color: Colors.grey),
                        ),
                  )
                : Container(
                    width: double.infinity,
                    height: 200,
                    color: Colors.grey.shade200,
                    child: const Icon(Icons.store, size: 80, color: Colors.grey),
                  ),
          ),
        ),
        const SizedBox(height: 16),

        // Retail store name with small QR icon on the right
        Row(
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
        const SizedBox(height: 16),

        // Retailer details card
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Retail owner photo beside retailer name
              Row(
                children: [
                  Stack(
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF9B1B1B).withValues(alpha: 0.2),
                            width: 2,
                          ),
                        ),
                        child: ClipOval(
                          child: _hasOwnerPhoto(retailer)
                              ? Image.network(
                                  mediaUrl(
                                    retailer['RET_OWNER_PHOTO'],
                                    folder: 'retailers/profiles',
                                  ),
                                  width: 64,
                                  height: 64,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      _ownerPhotoFallback(),
                                )
                              : _ownerPhotoFallback(),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Material(
                          color: const Color(0xFF9B1B1B),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: _isUploadingOwnerPhoto
                                ? null
                                : _uploadOwnerPhoto,
                            child: Padding(
                              padding: const EdgeInsets.all(5),
                              child: _isUploadingOwnerPhoto
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.camera_alt,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          retailer['RET_NAME'] ?? 'N/A',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _hasOwnerPhoto(retailer)
                              ? 'Retail owner photo'
                              : 'Tap camera to upload owner photo',
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 16),
              
              // Location
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.location_on, size: 18, color: Color(0xFF9B1B1B)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${retailer['RET_ADDRESS']}, ${retailer['RET_CITY']}, ${retailer['RET_STATE']}, ${retailer['RET_COUNTRY']} - ${retailer['RET_PIN_CODE']}',
                      style: const TextStyle(
                        color: Colors.black87,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              
              // Phone number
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
              
              // Email (if available)
              if (retailer['RET_EMAIL_ID'] != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.email, size: 18, color: Color(0xFF9B1B1B)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        retailer['RET_EMAIL_ID'],
                        style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              
              // GST number (if available)
              if (retailer['RET_GST_NO'] != null && retailer['RET_GST_NO'].toString().isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.receipt, size: 18, color: Color(0xFF9B1B1B)),
                    const SizedBox(width: 8),
                    Text(
                      'GST: ${retailer['RET_GST_NO']}',
                      style: const TextStyle(
                        color: Colors.black87,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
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
              Text(
                title,
                style: const TextStyle(
                  color: Colors.grey,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
        ],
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

  Widget _buildShopQrImage({
    required String data,
    required double size,
  }) {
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

  Widget _ownerPhotoFallback() {
    return Container(
      width: 64,
      height: 64,
      color: const Color(0xFF9B1B1B).withValues(alpha: 0.08),
      child: const Icon(Icons.person, color: Color(0xFF9B1B1B), size: 30),
    );
  }

  Widget _buildRetailerAvatar(Map<String, dynamic> retailer, {double size = 48}) {
    final ownerPhoto = retailer['RET_OWNER_PHOTO']?.toString();
    final shopPhoto = retailer['RET_PHOTO']?.toString();
    final photo = (_hasOwnerPhoto(retailer) ? ownerPhoto : shopPhoto) ?? '';
    final hasPhoto =
        photo.isNotEmpty && photo != 'null' && photo != 'default-photo.jpg';

    return ClipOval(
      child: hasPhoto
          ? Image.network(
              mediaUrl(photo, folder: 'retailers/profiles'),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _avatarFallback(size),
            )
          : _avatarFallback(size),
    );
  }

  Widget _avatarFallback(double size) {
    return Container(
      width: size,
      height: size,
      color: const Color(0xFF9B1B1B).withValues(alpha: 0.1),
      child: Icon(Icons.person, size: size * 0.5, color: const Color(0xFF9B1B1B)),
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
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                      child: Row(
                        children: [
                          _buildRetailerAvatar(retailer, size: 52),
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
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close),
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
                            const Text(
                              'Shop QR Code',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF9B1B1B),
                              ),
                            ),
                            const SizedBox(height: 20),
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
                                child: _buildShopQrImage(
                                  data: qrData,
                                  size: 220,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8F6F9),
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(color: Colors.grey.shade200),
                              ),
                              child: Text(
                                mobileLabel,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF9B1B1B),
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _shareQRCode(retailer),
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
                                            'QR ready to scan from this panel',
                                          ),
                                          backgroundColor: Colors.green,
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.qr_code_scanner,
                                        size: 18),
                                    label: const Text('Scan View'),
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

  void _shareQRCode(Map<String, dynamic> retailer) {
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
} 