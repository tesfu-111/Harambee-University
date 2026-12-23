import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/env.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/storage/local_sqlite_db.dart';

class HarambeeLoginScreen extends ConsumerStatefulWidget {
  const HarambeeLoginScreen({super.key});

  @override
  ConsumerState<HarambeeLoginScreen> createState() => _HarambeeLoginScreenState();
}

class _HarambeeLoginScreenState extends ConsumerState<HarambeeLoginScreen> {
  bool _isRegisterMode = false;
  final _identifierCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  // Student self-registration fields
  final _regNameCtrl = TextEditingController();
  final _regCodeCtrl = TextEditingController();
  final _regUsernameCtrl = TextEditingController();
  final _regEmailCtrl = TextEditingController();
  final _regPasswordCtrl = TextEditingController();
  List<Map<String, dynamic>> _departments = [];
  List<Map<String, dynamic>> _groups = [];
  String? _selectedDeptId;
  String? _selectedGroupId;
  bool _loadingOptions = false;

  bool _obscurePassword = true;
  bool _rememberMe = true;
  bool _loading = false;
  String? _error;

  Future<void> _loadEnrollmentOptions() async {
    if (_departments.isNotEmpty || _loadingOptions) return;
    setState(() => _loadingOptions = true);
    List<Map<String, dynamic>> depts = [];
    List<Map<String, dynamic>> grps = [];
    try {
      if (AppEnv.supabaseUrl.isNotEmpty) {
        final res = await http.get(
          Uri.parse('${AppEnv.apiBaseUrl}/api/v1/public/enrollment-options'),
        ).timeout(const Duration(seconds: 5));
        if (res.statusCode < 400) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          depts = List<Map<String, dynamic>>.from(data['departments'] as List? ?? []);
          grps = List<Map<String, dynamic>>.from(data['student_groups'] as List? ?? []);
        }
      }
    } catch (_) {
      // Fall back to Local SQLite tables
    }

    if (depts.isEmpty) {
      depts = await LocalSqliteDb.instance.getDepartments();
      grps = await LocalSqliteDb.instance.getStudentGroups();
    }

    if (mounted) {
      setState(() {
        _departments = depts;
        _groups = grps;
        _selectedDeptId = depts.isNotEmpty ? depts.first['id']?.toString() : null;
        final matching = grps.where((g) => g['department_id']?.toString() == _selectedDeptId).toList();
        _selectedGroupId = matching.isNotEmpty ? matching.first['id']?.toString() : null;
        _loadingOptions = false;
      });
    }
  }

  Future<void> _signIn() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final identifier = _identifierCtrl.text.trim();
    final password = _passwordCtrl.text;

    try {
      if (AppEnv.supabaseUrl.isNotEmpty && AppEnv.supabaseAnonKey.isNotEmpty) {
        if (!identifier.contains('@')) {
          final res = await http.post(
            Uri.parse('${AppEnv.apiBaseUrl}/api/v1/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username_or_email': identifier,
              'password': password,
            }),
          );
          if (res.statusCode >= 400) {
            final body = jsonDecode(res.body) as Map<String, dynamic>;
            throw Exception(body['detail'] ?? 'Invalid username or password.');
          }
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final refreshToken = data['refresh_token'] as String?;
          if (refreshToken != null && refreshToken.isNotEmpty) {
            await Supabase.instance.client.auth.setSession(refreshToken);
          }
        } else {
          await Supabase.instance.client.auth.signInWithPassword(
            email: identifier,
            password: password,
          );
        }
      } else {
        final localUser = await LocalSqliteDb.instance.authenticateLocalUser(identifier, password);
        if (localUser == null) {
          throw Exception('Invalid username/email or password in Local SQLite.');
        }
      }
      ref.invalidate(authSessionProvider);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _registerStudent() async {
    if (_selectedDeptId == null || _selectedGroupId == null) {
      setState(() => _error = 'Select your department and student group.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      if (AppEnv.supabaseUrl.isNotEmpty && AppEnv.supabaseAnonKey.isNotEmpty) {
        final res = await http.post(
          Uri.parse('${AppEnv.apiBaseUrl}/api/v1/student/register'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'department_id': _selectedDeptId,
            'student_group_id': _selectedGroupId,
            'full_name': _regNameCtrl.text.trim(),
            'student_code': _regCodeCtrl.text.trim(),
            'username': _regUsernameCtrl.text.trim(),
            'email': _regEmailCtrl.text.trim(),
            'password': _regPasswordCtrl.text,
          }),
        );
        if (res.statusCode >= 400) {
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          throw Exception(body['detail'] ?? 'Unable to create student account.');
        }
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final refreshToken = data['refresh_token'] as String?;
        if (refreshToken != null && refreshToken.isNotEmpty) {
          await Supabase.instance.client.auth.setSession(refreshToken);
        }
      } else {
        await LocalSqliteDb.instance.registerLocalStudent(
          departmentId: _selectedDeptId!,
          studentGroupId: _selectedGroupId!,
          fullName: _regNameCtrl.text,
          studentCode: _regCodeCtrl.text,
          username: _regUsernameCtrl.text,
          email: _regEmailCtrl.text,
          password: _regPasswordCtrl.text,
        );
      }
      ref.invalidate(authSessionProvider);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    final resetCtrl = TextEditingController(text: _identifierCtrl.text.trim());
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Password'),
        content: TextField(
          controller: resetCtrl,
          decoration: const InputDecoration(
            labelText: 'Registered University Email',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0A2472)),
            onPressed: () async {
              final email = resetCtrl.text.trim();
              if (email.contains('@')) {
                await Supabase.instance.client.auth.resetPasswordForEmail(email);
              }
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Recovery instructions sent if account exists.')),
                );
              }
            },
            child: const Text('Send Link'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredGroups = _groups
        .where((g) => g['department_id']?.toString() == _selectedDeptId)
        .toList();

    return Scaffold(
      backgroundColor: const Color(0xFF0A2472),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.school, size: 48, color: Color(0xFF0A2472)),
                    const SizedBox(height: 12),
                    const Text(
                      'Harambee University',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _isRegisterMode
                          ? 'Student Self-Registration (Auto-syncs with Department)'
                          : 'Sign in with your university username or email.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    const SizedBox(height: 16),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Sign In')),
                        ButtonSegment(value: true, label: Text('Create Student Account')),
                      ],
                      selected: {_isRegisterMode},
                      onSelectionChanged: (sel) {
                        final next = sel.first;
                        setState(() {
                          _isRegisterMode = next;
                          _error = null;
                        });
                        if (next) _loadEnrollmentOptions();
                      },
                    ),
                    const SizedBox(height: 16),
                    if (_error != null)
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(_error!, style: TextStyle(color: Colors.red.shade900, fontSize: 12)),
                      ),
                    if (!_isRegisterMode) ...[
                      TextField(
                        controller: _identifierCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Username or Email',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _passwordCtrl,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                            icon: Icon(_obscurePassword ? Icons.visibility : Icons.visibility_off),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Checkbox(
                                value: _rememberMe,
                                onChanged: (v) => setState(() => _rememberMe = v ?? true),
                              ),
                              const Text('Remember me', style: TextStyle(fontSize: 12)),
                            ],
                          ),
                          TextButton(
                            onPressed: _showForgotPasswordDialog,
                            child: const Text('Forgot password?', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0A2472),
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: _loading ? null : _signIn,
                        child: _loading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Text('Login'),
                      ),
                    ] else ...[
                      if (_loadingOptions)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: LinearProgressIndicator(),
                        ),
                      DropdownButtonFormField<String>(
                        value: _selectedDeptId,
                        items: _departments
                            .map((d) => DropdownMenuItem<String>(
                                  value: d['id']?.toString(),
                                  child: Text('${d['name']} (${d['code']})'),
                                ))
                            .toList(),
                        onChanged: (v) {
                          setState(() {
                            _selectedDeptId = v;
                            final matching = _groups.where((g) => g['department_id']?.toString() == v).toList();
                            _selectedGroupId = matching.isNotEmpty ? matching.first['id']?.toString() : null;
                          });
                        },
                        decoration: const InputDecoration(
                          labelText: 'Department',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        value: _selectedGroupId,
                        items: filteredGroups
                            .map((g) => DropdownMenuItem<String>(
                                  value: g['id']?.toString(),
                                  child: Text(g['name']?.toString() ?? ''),
                                ))
                            .toList(),
                        onChanged: (v) => setState(() => _selectedGroupId = v),
                        decoration: const InputDecoration(
                          labelText: 'Year & Section Group',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _regNameCtrl,
                        decoration: const InputDecoration(labelText: 'Full Name', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _regCodeCtrl,
                        decoration: const InputDecoration(labelText: 'Student ID (e.g. HU/CS/2026/105)', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _regUsernameCtrl,
                        decoration: const InputDecoration(labelText: 'Username (e.g. abebe.b)', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _regEmailCtrl,
                        decoration: const InputDecoration(labelText: 'Student Email', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _regPasswordCtrl,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'Password (min 8 chars)',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                            icon: Icon(_obscurePassword ? Icons.visibility : Icons.visibility_off),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0A2472),
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: _loading ? null : _registerStudent,
                        child: _loading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Text('Create Student Account'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
