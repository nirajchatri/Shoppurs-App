import 'package:flutter/material.dart';
import '../../services/user_management_service.dart';
import '../../models/user_management_model.dart';
import '../../utils/app_utils.dart';
import 'create_user_page.dart';
import 'user_details_page.dart';
import '../../widgets/error_message_widget.dart';
import 'package:intl/intl.dart';

class UserManagementPage extends StatefulWidget {
  const UserManagementPage({Key? key}) : super(key: key);

  @override
  State<UserManagementPage> createState() => _UserManagementPageState();
}

class _UserManagementPageState extends State<UserManagementPage> {
  final UserManagementService _userService = UserManagementService();
  final TextEditingController _searchController = TextEditingController();

  List<UserManagementUser> _users = [];
  UserSearchPagination? _pagination;
  bool _isSearching = false;
  String? _error;
  int _currentPage = 1;
  final int _limit = 10;
  String _searchQuery = '';
  String? _selectedUserType;
  String? _selectedUserStatus;
  final Set<int> _promotingUsers = {};

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _loadUsers(resetPage: true);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final text = _searchController.text.trim();

    // Debounce search to avoid too many API calls
    Future.delayed(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      if (_searchController.text.trim() != text) {
        return; // Still typing
      }
      if (text == _searchQuery) {
        return; // Query hasn't changed
      }
      _loadUsers(query: text, resetPage: true);
    });
  }

  Future<void> _loadUsers({
    String? query,
    bool resetPage = false,
  }) async {
    final effectiveQuery = query ?? _searchQuery;

    setState(() {
      _isSearching = true;
      _error = null;
      _searchQuery = effectiveQuery;
      if (resetPage) {
        _currentPage = 1;
      }
    });

    try {
      final result = await _userService.searchUsers(
        query: effectiveQuery,
        userType: _selectedUserType,
        isActive: _selectedUserStatus,
        page: _currentPage,
        limit: _limit,
      );

      if (!mounted) return;
      setState(() {
        _users = result.users;
        _pagination = result.pagination;
        _isSearching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isSearching = false;
      });
    }
  }

  Future<void> _loadNextPage() async {
    if (_pagination != null && _currentPage < _pagination!.totalPages) {
      setState(() {
        _currentPage++;
      });
      await _loadUsers();
    }
  }

  Future<void> _loadPreviousPage() async {
    if (_currentPage > 1) {
      setState(() {
        _currentPage--;
      });
      await _loadUsers();
    }
  }

  void _navigateToCreateUser(String userType) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CreateUserPage(userType: userType),
      ),
    ).then((_) {
      _loadUsers(resetPage: true);
    });
  }

  void _navigateToUserDetails(UserManagementUser user) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => UserDetailsPage(userId: user.userId),
      ),
    );
  }

  Future<void> _toggleUserStatus(UserManagementUser user) async {
    final newStatus = !user.isActiveUser;
    
    try {
      await _userService.updateUserStatus(user.userId, newStatus);
      
      // Show success message
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('User ${newStatus ? 'activated' : 'deactivated'} successfully'),
          backgroundColor: Colors.green,
        ),
      );
      
      _loadUsers();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _promoteEmployeeToAdmin(UserManagementUser user) async {
    // Validate that this is an employee user
    if (user.userType.toLowerCase() != 'employee') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: Cannot promote user. Current role is \'${user.userType}\'. Only employees can be promoted to admin.'),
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
          'Are you sure you want to promote "${user.username}" from Employee to Admin?\n\n'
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
      _promotingUsers.add(user.userId);
    });

    try {
      final response = await _userService.promoteEmployeeToAdmin(user.userId);
      
      // Show success message
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(response.message),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 5),
        ),
      );
      
      _loadUsers();
      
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
        _promotingUsers.remove(user.userId);
      });
    }
  }

  String _formatDate(DateTime date) {
    return DateFormat('d MMM yyyy, HH:mm').format(date);
  }

  Widget _buildListAvatar(UserManagementUser user) {
    final accent = user.userType == 'admin'
        ? const Color(0xFF9B1B1B)
        : const Color(0xFF2196F3);
    final photo = user.photo;
    final hasPhoto = photo != null && photo.isNotEmpty;
    final initial = user.username.isNotEmpty
        ? user.username[0].toUpperCase()
        : 'U';

    return CircleAvatar(
      radius: 25,
      backgroundColor: accent.withValues(alpha: 0.1),
      backgroundImage: hasPhoto
          ? NetworkImage(mediaUrl(photo, folder: 'users/profiles'))
          : null,
      onBackgroundImageError: hasPhoto ? (_, __) {} : null,
      child: hasPhoto
          ? null
          : Text(
              initial,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: accent,
              ),
            ),
    );
  }

  Widget _buildUserCard(UserManagementUser user) {
    final isActive = user.isActiveUser;
    
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: () => _navigateToUserDetails(user),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _buildListAvatar(user),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.username,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          user.email,
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: user.userType == 'admin' 
                              ? const Color(0xFF9B1B1B).withValues(alpha: 0.1)
                              : const Color(0xFF2196F3).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          user.displayRole,
                          style: TextStyle(
                            color: user.userType == 'admin' 
                                ? const Color(0xFF9B1B1B)
                                : const Color(0xFF2196F3),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: isActive 
                              ? Colors.green.withValues(alpha: 0.1)
                              : Colors.red.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isActive ? 'Active' : 'Inactive',
                          style: TextStyle(
                            color: isActive ? Colors.green : Colors.red,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.phone, size: 16, color: Colors.grey.shade600),
                  const SizedBox(width: 4),
                  Text(
                    user.formattedMobile,
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                  const SizedBox(width: 16),
                  Icon(Icons.location_on, size: 16, color: Colors.grey.shade600),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${user.city}, ${user.province}',
                      style: TextStyle(color: Colors.grey.shade600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Created: ${_formatDate(user.createdDate)}',
                    style: TextStyle(
                      color: Colors.grey.shade500,
                      fontSize: 12,
                    ),
                  ),
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => _toggleUserStatus(user),
                        icon: Icon(
                          isActive ? Icons.toggle_on : Icons.toggle_off,
                          color: isActive ? Colors.green : Colors.grey,
                          size: 28,
                        ),
                        tooltip: isActive ? 'Deactivate' : 'Activate',
                      ),
                      // Show promote button only for active employee users
                      if (user.userType.toLowerCase() == 'employee' && isActive) ...[
                        IconButton(
                          onPressed: _promotingUsers.contains(user.userId) 
                              ? null 
                              : () => _promoteEmployeeToAdmin(user),
                          icon: _promotingUsers.contains(user.userId)
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.arrow_upward, size: 20),
                          color: const Color(0xFF9B1B1B),
                          tooltip: 'Promote to Admin',
                        ),
                      ],
                      IconButton(
                        onPressed: () => _navigateToUserDetails(user),
                        icon: const Icon(Icons.arrow_forward_ios, size: 16),
                        tooltip: 'View Details',
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaginationControls() {
    if (_pagination == null) return const SizedBox.shrink();

    final totalPages = _pagination!.totalPages;
    final hasNext = _pagination!.hasNext;
    final hasPrev = _pagination!.hasPrev;
    final totalUsers = _pagination!.totalUsers;

    return Container(
      padding: const EdgeInsets.all(16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'Total: $totalUsers users',
            style: TextStyle(
              color: Colors.grey.shade600,
              fontSize: 14,
            ),
          ),
          Row(
            children: [
              IconButton(
                onPressed: hasPrev ? _loadPreviousPage : null,
                icon: const Icon(Icons.chevron_left),
                style: IconButton.styleFrom(
                  backgroundColor: hasPrev ? const Color(0xFF9B1B1B) : Colors.grey.shade300,
                  foregroundColor: hasPrev ? Colors.white : Colors.grey.shade600,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$_currentPage of $totalPages',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: hasNext ? _loadNextPage : null,
                icon: const Icon(Icons.chevron_right),
                style: IconButton.styleFrom(
                  backgroundColor: hasNext ? const Color(0xFF9B1B1B) : Colors.grey.shade300,
                  foregroundColor: hasNext ? Colors.white : Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.person_search,
            size: 64,
            color: Colors.grey.shade400,
          ),
          const SizedBox(height: 16),
          Text(
            'No users found',
            style: TextStyle(
              fontSize: 18,
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _searchQuery.isEmpty
                ? 'Create an admin or employee user to get started'
                : 'Try searching with different keywords',
            style: TextStyle(
              color: Colors.grey.shade500,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildFilterDropdown({
    required String hint,
    required String? value,
    required List<DropdownMenuItem<String?>> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: value,
          isExpanded: true,
          hint: Text(hint, overflow: TextOverflow.ellipsis),
          onChanged: onChanged,
          items: items,
        ),
      ),
    );
  }

  Widget _buildCreateUserButtons() {
    return Row(
      children: [
        Expanded(
          child: ElevatedButton.icon(
            onPressed: () => _navigateToCreateUser('admin'),
            icon: const Icon(Icons.admin_panel_settings, color: Colors.white, size: 18),
            label: const Text(
              'Create Admin',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color.fromARGB(255, 236, 140, 4),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton.icon(
            onPressed: () => _navigateToCreateUser('employee'),
            icon: const Icon(Icons.person_add, color: Colors.white, size: 18),
            label: const Text(
              'Create Employee',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2196F3),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text(
          'User Management',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: const Color(0xFF9B1B1B),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Column(
        children: [
          // Search Section
          Container(
            color: const Color(0xFF9B1B1B),
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search users by name, email, mobile, or city...',
                    hintStyle: TextStyle(color: Colors.grey.shade400),
                    prefixIcon: const Icon(Icons.search, color: Colors.grey),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, color: Colors.grey),
                            onPressed: () {
                              _searchController.clear();
                              _loadUsers(query: '', resetPage: true);
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _buildFilterDropdown(
                        hint: 'User Type',
                        value: _selectedUserType,
                        onChanged: (value) {
                          setState(() {
                            _selectedUserType = value;
                          });
                          _loadUsers(resetPage: true);
                        },
                        items: const [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text('All Types'),
                          ),
                          DropdownMenuItem<String>(
                            value: 'admin',
                            child: Text('Admin'),
                          ),
                          DropdownMenuItem<String>(
                            value: 'employee',
                            child: Text('Employee'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildFilterDropdown(
                        hint: 'User Status',
                        value: _selectedUserStatus,
                        onChanged: (value) {
                          setState(() {
                            _selectedUserStatus = value;
                          });
                          _loadUsers(resetPage: true);
                        },
                        items: const [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text('All Status'),
                          ),
                          DropdownMenuItem<String>(
                            value: 'Y',
                            child: Text('Active'),
                          ),
                          DropdownMenuItem<String>(
                            value: 'N',
                            child: Text('Inactive'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildCreateUserButtons(),
              ],
            ),
          ),

          // Content Section
          Expanded(
            child: _error != null
                ? ErrorMessageWidget(
                    message: _error!,
                    onRetry: () {
                      setState(() {
                        _error = null;
                      });
                      _loadUsers(resetPage: true);
                    },
                  )
                : _isSearching
                    ? const Center(
                        child: CircularProgressIndicator(
                          valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF9B1B1B)),
                        ),
                      )
                    : _users.isEmpty
                        ? _buildEmptyState()
                        : Column(
                            children: [
                              Expanded(
                                child: ListView.builder(
                                  itemCount: _users.length,
                                  itemBuilder: (context, index) {
                                    return _buildUserCard(_users[index]);
                                  },
                                ),
                              ),
                              _buildPaginationControls(),
                            ],
                          ),
          ),
        ],
      ),
    );
  }
}
