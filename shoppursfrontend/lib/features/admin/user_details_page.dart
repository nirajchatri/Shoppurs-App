import 'package:flutter/material.dart';
import '../../services/user_management_service.dart';
import '../../models/user_management_model.dart';
import '../../utils/app_utils.dart';
import '../../widgets/error_message_widget.dart';
import 'edit_user_contact_page.dart';
import 'package:intl/intl.dart';

class UserDetailsPage extends StatefulWidget {
  final int userId;
  
  const UserDetailsPage({
    Key? key,
    required this.userId,
  }) : super(key: key);

  @override
  State<UserDetailsPage> createState() => _UserDetailsPageState();
}

class _UserDetailsPageState extends State<UserDetailsPage> {
  final UserManagementService _userService = UserManagementService();

  UserDetailsResponse? _userDetails;
  bool _isLoading = true;
  String? _error;
  bool _isTogglingStatus = false;
  bool _isPromoting = false;

  @override
  void initState() {
    super.initState();
    _loadUserDetails();
  }

  Future<void> _loadUserDetails() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final details = await _userService.getUserDetails(widget.userId);
      setState(() {
        _userDetails = details;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _toggleUserStatus() async {
    if (_userDetails == null) {
      return;
    }

    // Validate that this is an admin or employee user
    if (!['admin', 'employee'].contains(_userDetails!.user.userType.toLowerCase())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Error: Cannot toggle status for this user type'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() {
      _isTogglingStatus = true;
    });

    try {
      final newStatus = !_userDetails!.user.isActiveUser;
      
      // Add a small delay to ensure any previous operations have completed
      await Future.delayed(const Duration(milliseconds: 500));
      
      await _userService.updateUserStatus(_userDetails!.user.userId, newStatus);
      
      // Update the local state immediately instead of reloading from server
      setState(() {
        _userDetails = UserDetailsResponse(
          user: UserManagementUser(
            userId: _userDetails!.user.userId,
            ulId: _userDetails!.user.ulId,
            username: _userDetails!.user.username,
            email: _userDetails!.user.email,
            mobile: _userDetails!.user.mobile,
            city: _userDetails!.user.city,
            province: _userDetails!.user.province,
            zip: _userDetails!.user.zip,
            address: _userDetails!.user.address,
            photo: _userDetails!.user.photo,
            fcmToken: _userDetails!.user.fcmToken,
            createdDate: _userDetails!.user.createdDate,
            createdBy: _userDetails!.user.createdBy,
            updatedDate: DateTime.now(),
            updatedBy: _userDetails!.user.updatedBy,
            userType: _userDetails!.user.userType,
            isActive: newStatus ? 'Y' : 'N',
            isOtpVerify: _userDetails!.user.isOtpVerify,
          ),
          employeeStats: _userDetails!.employeeStats,
        );
      });
      
      // Show success message
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('User ${newStatus ? 'activated' : 'deactivated'} successfully'),
          backgroundColor: Colors.green,
        ),
      );
      
    } catch (e) {
      String errorMessage = 'Error: $e';
      
      // Handle specific error cases
      if (e.toString().contains('User not found or not an admin/employee')) {
        errorMessage = 'Error: User not found or invalid user type. Please refresh and try again.';
        // Reload user details if this specific error occurs
        Future.delayed(const Duration(milliseconds: 1000), () {
          _loadUserDetails();
        });
      } else if (e.toString().contains('Authentication token not found')) {
        errorMessage = 'Error: Session expired. Please login again.';
      } else if (e.toString().contains('timeout')) {
        errorMessage = 'Error: Request timed out. Please check your connection and try again.';
      }
      
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMessage),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 5),
        ),
      );
    } finally {
      setState(() {
        _isTogglingStatus = false;
      });
    }
  }

  Future<void> _promoteEmployeeToAdmin() async {
    if (_userDetails == null) {
      return;
    }

    // Validate that this is an employee user
    if (_userDetails!.user.userType.toLowerCase() != 'employee') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: Cannot promote user. Current role is \'${_userDetails!.user.userType}\'. Only employees can be promoted to admin.'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 5),
        ),
      );
      return;
    }

    // Show confirmation dialog
    final shouldPromote = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Promote Employee to Admin'),
        content: Text(
          'Are you sure you want to promote "${_userDetails!.user.username}" from Employee to Admin?\n\n'
          'This action will grant the user administrator privileges.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF9B1B1B),
              foregroundColor: Colors.white,
            ),
            child: const Text('Promote'),
          ),
        ],
      ),
    );

    if (shouldPromote != true) return;

    setState(() {
      _isPromoting = true;
    });

    try {
      final response = await _userService.promoteEmployeeToAdmin(_userDetails!.user.userId);
      
      // Update the local state with the promoted user data
      setState(() {
        _userDetails = UserDetailsResponse(
          user: response.user,
          employeeStats: _userDetails!.employeeStats,
        );
      });
      
      // Show success message with promotion details
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(response.message),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 5),
        ),
      );
      
      // Show detailed promotion info dialog
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Promotion Successful'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('User: ${response.user.username}'),
              const SizedBox(height: 8),
              Text('Previous Role: ${response.promotionDetails.previousRole}'),
              Text('New Role: ${response.promotionDetails.newRole}'),
              const SizedBox(height: 8),
              Text('Promoted By: ${response.promotionDetails.promotedBy}'),
              Text('Promotion Date: ${_formatDate(response.promotionDetails.promotionDate)}'),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF9B1B1B),
                foregroundColor: Colors.white,
              ),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      
         } catch (e) {
       String errorMessage = 'Error: $e';
      
      // Handle specific error cases
      if (e.toString().contains('Cannot promote user')) {
        errorMessage = 'Error: User cannot be promoted. Please check user status and role.';
      } else if (e.toString().contains('Authentication token not found')) {
        errorMessage = 'Error: Session expired. Please login again.';
      } else if (e.toString().contains('Access denied')) {
        errorMessage = 'Error: You do not have permission to promote users.';
      } else if (e.toString().contains('User not found')) {
        errorMessage = 'Error: User not found or inactive.';
      }
      
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMessage),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 5),
        ),
      );
    } finally {
      setState(() {
        _isPromoting = false;
      });
    }
  }

  String _formatDate(DateTime date) {
    return DateFormat('d MMM yyyy, HH:mm').format(date);
  }

  Future<void> _openEditContact() async {
    if (_userDetails == null) return;

    final updatedUser = await Navigator.push<UserManagementUser>(
      context,
      MaterialPageRoute(
        builder: (context) => EditUserContactPage(user: _userDetails!.user),
      ),
    );

    if (updatedUser == null || !mounted) return;

    setState(() {
      _userDetails = UserDetailsResponse(
        user: updatedUser,
        employeeStats: _userDetails!.employeeStats,
      );
    });
  }

  Widget _buildProfileAvatar(UserManagementUser user) {
    final photo = user.photo;
    final hasPhoto = photo != null && photo.isNotEmpty;

    return Container(
      width: 100,
      height: 100,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white,
          width: 3,
        ),
      ),
      child: ClipOval(
        child: hasPhoto
            ? Image.network(
                mediaUrl(photo, folder: 'users/profiles'),
                fit: BoxFit.cover,
                width: 100,
                height: 100,
                errorBuilder: (_, __, ___) => _buildAvatarInitial(user),
              )
            : _buildAvatarInitial(user),
      ),
    );
  }

  Widget _buildAvatarInitial(UserManagementUser user) {
    return CircleAvatar(
      radius: 48,
      backgroundColor: user.userType == 'admin'
          ? const Color(0xFF9B1B1B).withValues(alpha: 0.1)
          : const Color(0xFF2196F3).withValues(alpha: 0.1),
      child: Text(
        user.username.isNotEmpty ? user.username[0].toUpperCase() : 'U',
        style: const TextStyle(
          fontSize: 36,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _buildUserHeader() {
    if (_userDetails == null) return const SizedBox.shrink();
    
    final user = _userDetails!.user;
    final isActive = user.isActiveUser;
    final isEmployee = user.userType.toLowerCase() == 'employee';
    
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xFF9B1B1B),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 20),
          // Profile Image and Basic Info
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Profile Image
                _buildProfileAvatar(user),
                const SizedBox(width: 20),
                // User Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.username,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        user.email,
                        style: const TextStyle(
                          fontSize: 16,
                          color: Colors.white70,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              user.displayRole,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: isActive 
                                  ? Colors.green.withValues(alpha: 0.2)
                                  : Colors.red.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: isActive ? Colors.green : Colors.red,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  isActive ? 'Active' : 'Inactive',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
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
          const SizedBox(height: 20),
          // Action Buttons
          if (isEmployee || user.userType.toLowerCase() == 'admin')
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isTogglingStatus ? null : _toggleUserStatus,
                      icon: _isTogglingStatus
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF9B1B1B)),
                              ),
                            )
                          : Icon(
                              isActive ? Icons.toggle_off : Icons.toggle_on,
                              color: const Color(0xFF9B1B1B),
                            ),
                      label: Text(
                        isActive ? 'Deactivate User' : 'Activate User',
                        style: const TextStyle(
                          color: Color(0xFF9B1B1B),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  if (isEmployee && isActive) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _isPromoting ? null : _promoteEmployeeToAdmin,
                        icon: _isPromoting
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              )
                            : const Icon(Icons.arrow_upward, color: Colors.white),
                        label: const Text(
                          'Promote to Admin',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2196F3),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDetailsCard(
    String title,
    List<Widget> children, {
    Widget? trailing,
  }) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF9B1B1B),
                    ),
                  ),
                ),
                if (trailing != null) trailing,
              ],
            ),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 14,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text(
          'User Details',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: const Color(0xFF9B1B1B),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: _error != null
          ? ErrorMessageWidget(
              message: _error!,
              onRetry: _loadUserDetails,
            )
          : _isLoading
              ? const Center(
                  child: CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF9B1B1B)),
                  ),
                )
              : SingleChildScrollView(
                  child: Column(
                    children: [
                      _buildUserHeader(),
                      const SizedBox(height: 16),
                      if (_userDetails != null) ...[
                        _buildDetailsCard(
                          'Contact Information',
                          [
                            _buildInfoRow('Mobile', _userDetails!.user.formattedMobile),
                            _buildInfoRow('Email', _userDetails!.user.email),
                            _buildInfoRow('Address', _userDetails!.user.address),
                            _buildInfoRow('City', _userDetails!.user.city),
                            _buildInfoRow('Province', _userDetails!.user.province),
                            _buildInfoRow('ZIP Code', _userDetails!.user.zip),
                          ],
                          trailing: TextButton.icon(
                            onPressed: _openEditContact,
                            icon: const Icon(Icons.edit, size: 18),
                            label: const Text('Edit'),
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFF9B1B1B),
                            ),
                          ),
                        ),
                        _buildDetailsCard(
                          'Account Information',
                          [
                            _buildInfoRow('User ID', '#${_userDetails!.user.userId}'),
                            _buildInfoRow('User Type', _userDetails!.user.displayRole),
                            _buildInfoRow('Created Date', _formatDate(_userDetails!.user.createdDate)),
                            _buildInfoRow('Last Updated', _formatDate(_userDetails!.user.updatedDate)),
                            _buildInfoRow('Status', _userDetails!.user.isActiveUser ? 'Active' : 'Inactive'),
                          ],
                        ),
                        if (_userDetails!.employeeStats != null) ...[
                          _buildDetailsCard(
                            'Employee Statistics',
                            [
                              _buildInfoRow('Orders Created', _userDetails!.employeeStats!.ordersCreated.toString()),
                              _buildInfoRow('Total Sales Value', _userDetails!.employeeStats!.totalSalesValue.toString()),
                              _buildInfoRow('DWR Entries', _userDetails!.employeeStats!.totalDwrEntries.toString()),
                              _buildInfoRow('Completed Days', _userDetails!.employeeStats!.completedDays.toString()),
                            ],
                          ),
                        ],
                      ],
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
    );
  }
}
