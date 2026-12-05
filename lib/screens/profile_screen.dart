import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../services/appwrite_service.dart';
import 'login_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _isLoggedIn = false;
  String? _displayName;

  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    final user = await AppwriteService().getCurrentUser();
    if (!mounted) return;
    setState(() {
      _isLoggedIn = user != null;
      _displayName = user != null ? (user.name.isNotEmpty ? user.name : user.email) : null;
    });
  }

  Future<void> _openLogin() async {
    final signedIn = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
    if (!mounted || signedIn != true) return;
    await _checkSession();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Logged in as ${_displayName ?? 'user'}')),
    );
  }

  Future<void> _logout() async {
    try {
      await AppwriteService().logout();
      // Session cleared; Appwrite removes it from local storage.
      if (!mounted) return;
      setState(() {
        _isLoggedIn = false;
        _displayName = null;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Signed out')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Sign out error: $e')),
      );
    }
  }

  /// Update the profile's displayName field in the DB via the service.
  Future<void> _updateProfileDisplayName(String displayName) async {
    final success = await AppwriteService().updateProfileDisplayName(displayName);
    if (success && mounted) {
      setState(() => _displayName = displayName);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Display name updated')),
      );
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to update display name')),
      );
    }
  }

  /// Show a dialog to edit the user's display name.
  Future<bool?> _editDisplayName(String currentName) async {
    final TextEditingController controller =
        TextEditingController(text: currentName);
    return showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Edit display name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Display name (1-128 chars)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              final proposed = controller.text.trim();
              if (proposed.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Display name cannot be empty')),
                );
                return;
              }
              if (proposed.length > 128) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Display name must be at most 128 chars')),
                );
                return;
              }
              if (!mounted) return;
              await _updateProfileDisplayName(proposed);
              if (!mounted) return;
              Navigator.of(context).pop(true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoggedIn) {
      return _buildLoggedInView();
    }
    return _buildLoggedOutView();
  }

  Widget _buildLoggedInView() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircleAvatar(
              radius: 50,
              backgroundColor: AppColors.primaryLight,
              child: Icon(Icons.person, size: 50, color: Colors.white),
            ),
            const SizedBox(height: 16),
            Text(
              'Logged in as $_displayName',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: () => _editDisplayName(_displayName ?? ''),
              icon: const Icon(Icons.edit),
              label: const Text('Edit display name'),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _logout,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white,
              ),
              child: const Text('Sign Out'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoggedOutView() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircleAvatar(
                radius: 50,
                backgroundColor: AppColors.primaryLight,
                child: Icon(Icons.person_outline, size: 50, color: Colors.white),
              ),
              const SizedBox(height: 16),
              const Text(
                'You are not signed in',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Sign in or create an account to manage your profile.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _openLogin,
                child: const Text('Sign in / Create account'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}