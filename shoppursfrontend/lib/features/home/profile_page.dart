import 'package:flutter/material.dart';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import '../../services/auth_service.dart';
import '../../models/user_model.dart';
import '../help/help_support_page.dart';
import '../common/customer_management_hub.dart';
import '../common/store_settings_hub.dart';
import '../../services/user_profile_service.dart';
import '../../services/http_client.dart';
import '../../utils/app_utils.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({Key? key}) : super(key: key);

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _authService = AuthService();
  final _profileService = UserProfileService();
  User? _user;
  bool _isLoading = true;
  Map<String, dynamic>? _profileData;
  bool _isUploadingPhoto = false;
  final ImagePicker _imagePicker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    final user = await _authService.getUser();
    setState(() {
      _user = user;
      _isLoading = false;
    });
    
    _fetchProfileData();
  }

  Future<void> _fetchProfileData() async {
    try {
      final profile = await _profileService.fetchUserProfile();
      if (profile != null && mounted) {
        setState(() {
          _profileData = profile;
        });
      }
    } catch (e) {
      debugPrint('Error fetching profile data: $e');
    }
  }

  Future<void> _handleLogout() async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Logout'),
        content: const Text('Are you sure you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Logout',
              style: TextStyle(color: Color(0xFF9B1B1B)),
            ),
          ),
        ],
      ),
    );

    if (shouldLogout == true && mounted) {
      await _authService.logout();
      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(
          context,
          '/',
          (route) => false,
        );
      }
    }
  }


  Future<void> _handleDeleteAccount() async {
    if (_user == null || _user!.role.toLowerCase() != 'customer') return;

    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Account'),
        content: const Text(
          'This action is permanent and will delete your account. Do you want to continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: Color(0xFF9B1B1B)),
            ),
          ),
        ],
      ),
    );

    if (shouldDelete != true || !mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final token = await _authService.getToken();
      final phone = _user!.mobile.toString();
      if (!mounted) return;
      final result = await HttpClient.post(
        '/api/auth/delete-account',
        body: {'phone': phone},
        token: token,
        context: context,
      );

      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }

      if (result['success'] == true) {
        await _authService.logout();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result['message'] ?? 'Account deleted successfully')),
        );
        Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result['message'] ?? 'Failed to delete account')),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Error deleting account')),
        );
      }
    }
  }

  String _profilePhotoUrl() {
    final photoUrl = _profileData?['photo_url']?.toString().trim() ?? '';
    if (photoUrl.isNotEmpty && photoUrl != 'null') {
      return mediaUrl(photoUrl, folder: 'users/profiles');
    }
    final photo = _profileData?['PHOTO']?.toString().trim() ?? '';
    if (photo.isNotEmpty && photo != 'null') {
      return mediaUrl(photo, folder: 'users/profiles');
    }
    return '';
  }

  Future<void> _showPhotoSourceSheet() async {
    if (_isUploadingPhoto) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Upload Profile Image',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _PhotoSourceOption(
                    icon: Icons.camera_alt,
                    label: 'Camera',
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _pickAndUploadPhoto(ImageSource.camera);
                    },
                  ),
                  _PhotoSourceOption(
                    icon: Icons.photo_library,
                    label: 'Gallery',
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _pickAndUploadPhoto(ImageSource.gallery);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickAndUploadPhoto(ImageSource source) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 80,
        preferredCameraDevice: CameraDevice.front,
        requestFullMetadata: false,
      );
      if (picked == null) return;

      final username = (_profileData?['USERNAME'] ?? _user?.username ?? '').toString().trim();
      if (username.length < 2) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to upload photo because the profile name is missing.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      setState(() => _isUploadingPhoto = true);
      await _profileService.updateUserProfile(
        username: username,
        profilePhoto: File(picked.path),
      );
      await _fetchProfileData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile image updated successfully'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isUploadingPhoto = false);
      }
    }
  }

  Widget _buildProfileImage() {
    final photoUrl = _profilePhotoUrl();
    if (photoUrl.isNotEmpty) {
      return Image.network(
        photoUrl,
        fit: BoxFit.cover,
        width: 90,
        height: 90,
        errorBuilder: (context, error, stackTrace) => _buildDefaultAvatar(),
      );
    }

    return _buildDefaultAvatar();
  }

  Widget _buildDefaultAvatar() {
    final username = _user?.username ?? 'User';
    return Container(
      width: 90,
      height: 90,
      decoration: BoxDecoration(
        color: const Color(0xFF9B1B1B).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(45),
      ),
      child: Center(
        child: Text(
          username.isNotEmpty ? username[0].toUpperCase() : 'U',
          style: const TextStyle(
            fontSize: 36,
            fontWeight: FontWeight.bold,
            color: Color(0xFF9B1B1B),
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
        title: const Text(
          'Profile',
          style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 22,
          ),
        ),
        centerTitle: true,
        actions: [
          if (_user?.role.toLowerCase() == 'customer')
            IconButton(
              icon: const Icon(
                Icons.edit,
                color: Color(0xFF9B1B1B),
              ),
              onPressed: () async {
                final result = await Navigator.pushNamed(context, '/edit-profile');
                if (result == true) {
                  // Profile was updated, reload the page
                  _loadUserData();
                }
              },
              tooltip: 'Edit Profile',
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                const SizedBox(height: 24),
                Center(
                  child: GestureDetector(
                    onTap: _showPhotoSourceSheet,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 90,
                          height: 90,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(45),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black12,
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(45),
                            child: _isUploadingPhoto
                                ? const Center(
                                    child: SizedBox(
                                      width: 28,
                                      height: 28,
                                      child: CircularProgressIndicator(strokeWidth: 2.5),
                                    ),
                                  )
                                : _buildProfileImage(),
                          ),
                        ),
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: const Color(0xFF9B1B1B),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: const Icon(
                              Icons.camera_alt,
                              color: Colors.white,
                              size: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  _user?.username ?? 'User',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _user?.mobile != null ? '+91 ${_user!.mobile}' : 'No mobile',
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 24),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    children: [
                      _ProfileOption(
                        icon: Icons.receipt_long_outlined,
                        label: 'View All Orders',
                        onTap: () => Navigator.pushNamed(context, '/all-orders'),
                      ),
                      if (_user?.role.toLowerCase() == 'customer') ...[
                        _ProfileOption(
                          icon: Icons.location_on_outlined,
                          label: 'My Addresses',
                          onTap: () => Navigator.pushNamed(context, '/address-list'),
                        ),
                        _ProfileOption(
                          icon: Icons.delete_forever_outlined,
                          label: 'Delete Account',
                          color: const Color(0xFF9B1B1B),
                          onTap: _handleDeleteAccount,
                        ),
                      ],
                      if (_user?.role.toLowerCase() == 'admin') ...[
                        _ProfileOption(
                          icon: Icons.people,
                          label: 'Customer Management',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const CustomerManagementHub(),
                            ),
                          ),
                        ),
                        _ProfileOption(
                          icon: Icons.person_search,
                          label: 'Customer Leads',
                          onTap: () => Navigator.pushNamed(context, '/customer-leads'),
                        ),
                        _ProfileOption(
                          icon: Icons.supervisor_account,
                          label: 'User Management',
                          onTap: () => Navigator.pushNamed(context, '/user-management'),
                        ),
                        _ProfileOption(
                          icon: Icons.people_outline,
                          label: 'Manage Employee Orders',
                          onTap: () => Navigator.pushNamed(context, '/employee-orders'),
                        ),
                        _ProfileOption(
                          icon: Icons.inventory_2_outlined,
                          label: 'Manage Restock Products',
                          onTap: () => Navigator.pushNamed(context, '/low-stock-products'),
                        ),
                      ],
                      if (_user?.role.toLowerCase() == 'employee') ...[
                        _ProfileOption(
                          icon: Icons.people,
                          label: 'Customer Management',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const CustomerManagementHub(),
                            ),
                          ),
                        ),
                        _ProfileOption(
                          icon: Icons.person_search,
                          label: 'Customer Leads',
                          onTap: () => Navigator.pushNamed(context, '/customer-leads'),
                        ),
                        _ProfileOption(
                          icon: Icons.assessment_outlined,
                          label: 'Daily Sales Report',
                          onTap: () => Navigator.pushNamed(context, '/employee-dsr'),
                        ),
                      ],
                      if (_user?.role.toLowerCase() == 'admin')
                        _ProfileOption(
                          icon: Icons.store_mall_directory_outlined,
                          label: 'Store Settings',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const StoreSettingsHub(),
                            ),
                          ),
                        ),
                      _ProfileOption(
                        icon: Icons.help_outline,
                        label: 'Help & Support',
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const HelpSupportPage(),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Divider(),
                      const SizedBox(height: 8),
                      _ProfileOption(
                        icon: Icons.logout,
                        label: 'Logout',
                        color: const Color(0xFF9B1B1B),
                        onTap: _handleLogout,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _PhotoSourceOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _PhotoSourceOption({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: const Color(0xFF9B1B1B).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: const Color(0xFF9B1B1B)),
            ),
            const SizedBox(height: 8),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

class _ProfileOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  const _ProfileOption({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    Key? key,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: Icon(icon, color: color ?? const Color(0xFF9B1B1B)),
        title: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w500,
            color: color ?? Colors.black,
            fontSize: 16,
          ),
        ),
        trailing: const Icon(Icons.arrow_forward_ios, size: 18, color: Colors.grey),
        onTap: onTap,
      ),
    );
  }
} 