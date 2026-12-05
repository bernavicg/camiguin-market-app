import 'package:appwrite/appwrite.dart' show AppwriteException;
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../services/appwrite_service.dart';

/// Standalone sign-in / create-account screen.
///
/// When pushed it pops with `true` once a session exists; when shown as the
/// launch screen it calls [onSignedIn] instead.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.onSignedIn});

  /// Called after a successful sign-in or account creation, when the screen
  /// cannot be popped (e.g. it is the launch screen).
  final VoidCallback? onSignedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isCreating = false;
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();
    final isCreating = _isCreating;

    if (email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter email and password')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final service = AppwriteService();
      if (isCreating) {
        // Appwrite also starts a session when the account is created.
        await service.register(email, password);
      } else {
        await service.login(email, password);
      }
      final user = await service.getCurrentUser();
      if (user == null) {
        throw Exception(
          'No session after ${isCreating ? 'creating the account' : 'signing in'}',
        );
      }
      if (!mounted) return;
      final profileError = service.profileError;
      if (profileError != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Signed in, but saving your profile failed: $profileError',
            ),
          ),
        );
      }
      final onSignedIn = widget.onSignedIn;
      if (onSignedIn != null) {
        onSignedIn();
      } else if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      }
    } on AppwriteException catch (error) {
      _showError(_messageFor(error, isCreating));
    } catch (error) {
      _showError(_attemptFailed(error, isCreating));
    }
  }

  /// Shown when the device could not reach the Appwrite server at all.
  static const _unreachableMessage =
      'Cannot reach the server. Check your internet connection and try again.';

  /// Stops the spinner and shows [message] after a failed attempt.
  void _showError(String message) {
    if (!mounted) return;
    setState(() => _isLoading = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  /// A message for an [AppwriteException].
  ///
  /// The SDK rethrows every transport failure (failed DNS lookup, refused
  /// connection, timeout) as an [AppwriteException] built from the inner
  /// `ClientException`/`SocketException`, so it carries neither a status code
  /// nor an error type. A reply from the server always carries one, so those
  /// two nulls separate an unreachable server from a rejected sign-in.
  static String _messageFor(AppwriteException error, bool isCreating) {
    if (error.code == null && error.type == null) return _unreachableMessage;
    return _attemptFailed(error, isCreating);
  }

  static String _attemptFailed(Object error, bool isCreating) {
    return isCreating
        ? 'Create account failed: $error'
        : 'Sign in failed: $error';
  }

  void _toggleMode() {
    setState(() => _isCreating = !_isCreating);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Account'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Card(
            elevation: 4,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _isCreating ? 'Create account' : 'Sign in',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _emailController,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.email),
                    ),
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passwordController,
                    decoration: const InputDecoration(
                      labelText: 'Password',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.lock),
                    ),
                    obscureText: true,
                    onSubmitted: (_) {
                      if (!_isLoading) _submit();
                    },
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: _isLoading ? null : _submit,
                    child: _isLoading
                        ? const CircularProgressIndicator()
                        : Text(_isCreating ? 'Create account' : 'Sign in'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _isLoading ? null : _toggleMode,
                    child: Text(
                      _isCreating
                          ? 'Already have an account? Sign in'
                          : 'New here? Create account',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
