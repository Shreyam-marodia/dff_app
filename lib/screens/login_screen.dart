// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../session_restorer.dart';
import 'home_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({required this.controller, super.key});

  final WasteKmcAppController controller;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoggingIn = false;
  String? _error;
  bool _restoringSession = true;

  @override
  void initState() {
    super.initState();
    widget.controller.sessionStatus.addListener(_sessionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sessionChanged());
  }

  void _sessionChanged() {
    if (!mounted) return;
    final status = widget.controller.sessionStatus.value;
    if (status == SessionRestoreStatus.restored) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => HomeScreen(controller: widget.controller)),
      );
      return;
    }
    setState(() {
      _restoringSession = status == SessionRestoreStatus.temporaryFailure;
      if (status == SessionRestoreStatus.reauthRequired) {
        _error = 'Your session expired. Please sign in again.';
      }
    });
  }

  Future<void> _login() async {
    setState(() {
      _isLoggingIn = true;
      _error = null;
    });
    try {
      await widget.controller.login(
        _usernameController.text.trim(),
        _passwordController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => HomeScreen(controller: widget.controller),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isLoggingIn = false);
    }
  }

  @override
  void dispose() {
    widget.controller.sessionStatus.removeListener(_sessionChanged);
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('wasteKMC')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          children: [
            Center(
              child: Image.asset('icon.png', width: 96, height: 96),
            ),
            const SizedBox(height: 24),
            if (_restoringSession)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Row(
                    children: [
                      SizedBox(width: 20, height: 20, child: CircularProgressIndicator()),
                      SizedBox(width: 12),
                      Expanded(child: Text('Restoring your session…')),
                    ],
                  ),
                ),
              ),
            Text(
              'Driver sign in',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Access today’s route and readings from anywhere.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 28),
            TextField(
              controller: _usernameController,
              decoration: const InputDecoration(
                labelText: 'Username',
                prefixIcon: Icon(Icons.person_outline),
              ),
              keyboardType: TextInputType.text,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              decoration: const InputDecoration(
                labelText: 'Password',
                prefixIcon: Icon(Icons.lock_outline),
              ),
              obscureText: true,
            ),
            const SizedBox(height: 24),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _isLoggingIn || _restoringSession ? null : _login,
              icon: _isLoggingIn
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login),
              label: Text(_isLoggingIn ? 'Signing in...' : 'Sign in'),
            ),
          ],
        ),
      ),
    );
  }
}
