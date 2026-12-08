import 'package:flutter/material.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';

class CommonBottomNavBar extends StatefulWidget {
  final int currentIndex;
  final User? user;

  const CommonBottomNavBar({
    Key? key,
    required this.currentIndex,
    this.user,
  }) : super(key: key);

  @override
  State<CommonBottomNavBar> createState() => _CommonBottomNavBarState();
}

class _CommonBottomNavBarState extends State<CommonBottomNavBar> {
  User? _user;

  @override
  void initState() {
    super.initState();
    _user = widget.user;
    if (_user == null) {
      _loadUser();
    }
  }

  @override
  void didUpdateWidget(covariant CommonBottomNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.user != null && widget.user != oldWidget.user) {
      _user = widget.user;
    }
  }

  Future<void> _loadUser() async {
    final user = await AuthService().getUser();
    if (mounted) {
      setState(() {
        _user = user;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return BottomNavigationBar(
      type: BottomNavigationBarType.fixed,
      selectedItemColor: const Color(0xFF9B1B1B),
      unselectedItemColor: Colors.grey,
      currentIndex: widget.currentIndex,
      onTap: (index) {
        _handleNavigation(context, index);
      },
      items: const [
        BottomNavigationBarItem(
          icon: Icon(Icons.shopping_cart_outlined),
          label: 'Orders',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.shopping_bag_outlined),
          label: 'Products',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.storefront_outlined),
          label: 'Retailers',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.search),
          label: 'Search',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.settings_outlined),
          label: 'Account',
        ),
      ],
    );
  }

  void _handleNavigation(BuildContext context, int index) {
    switch (index) {
      case 0:
        Navigator.pushNamed(context, '/orders');
        break;
      case 1:
        Navigator.pushNamed(context, '/home');
        break;
      case 2:
        final role = (_user?.role ?? '').toLowerCase();
        if (role == 'admin' || role == 'employee') {
          Navigator.pushNamed(context, '/retailer-list');
        } else {
          Navigator.pushNamed(context, '/self-retailer-detail');
        }
        break;
      case 3:
        Navigator.pushNamed(context, '/search');
        break;
      case 4:
        Navigator.pushNamed(context, '/profile');
        break;
    }
  }
}
