import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/env.dart';

final departmentsListProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final rows = await Supabase.instance.client
      .from('departments')
      .select()
      .order('name');
  return List<Map<String, dynamic>>.from(rows);
});

class DepartmentManagementScreen extends ConsumerWidget {
  const DepartmentManagementScreen({super.key});

  Future<void> _openCreateDepartmentSheet(BuildContext context, WidgetRef ref) async {
    final deptCtrl = TextEditingController();
    final headCtrl = TextEditingController();
    final officeCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Add New Department', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(controller: deptCtrl, decoration: const InputDecoration(labelText: 'Department Name')),
            TextField(controller: headCtrl, decoration: const InputDecoration(labelText: 'Department Head Full Name')),
            TextField(controller: officeCtrl, decoration: const InputDecoration(labelText: 'Office Number')),
            TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Department Head Email')),
            TextField(
              controller: passwordCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Temporary Password'),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () async {
                final token = Supabase.instance.client.auth.currentSession?.accessToken;
                final resp = await http.post(
                  Uri.parse('${AppEnv.apiBaseUrl}/api/v1/admin/departments'),
                  headers: {
                    'Authorization': 'Bearer $token',
                    'Content-Type': 'application/json',
                  },
                  body: jsonEncode({
                    'department_name': deptCtrl.text.trim(),
                    'head_full_name': headCtrl.text.trim(),
                    'office_number': officeCtrl.text.trim(),
                    'head_email': emailCtrl.text.trim(),
                    'head_password': passwordCtrl.text,
                  }),
                );
                if (ctx.mounted) {
                  if (resp.statusCode >= 400) {
                    final msg = jsonDecode(resp.body)['detail'] ?? 'Failed to provision department';
                    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(msg.toString())));
                  } else {
                    ref.invalidate(departmentsListProvider);
                    Navigator.pop(ctx);
                  }
                }
              },
              child: const Text('Create Department'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openRegisterLecturerSheet(
    BuildContext context,
    List<Map<String, dynamic>> departments,
  ) async {
    if (departments.isEmpty) return;
    String selectedDeptId = departments.first['id'] as String;
    final nameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final officeCtrl = TextEditingController();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Register Lecturer (Auto-Portal)', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: selectedDeptId,
                items: departments
                    .map((d) => DropdownMenuItem(
                          value: d['id'] as String,
                          child: Text(d['name'] as String),
                        ))
                    .toList(),
                onChanged: (v) => setModalState(() => selectedDeptId = v ?? selectedDeptId),
                decoration: const InputDecoration(labelText: 'Department'),
              ),
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Full Name')),
              TextField(controller: usernameCtrl, decoration: const InputDecoration(labelText: 'Username')),
              TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'University Email')),
              TextField(
                controller: passwordCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Initial Password (min 8 chars)'),
              ),
              TextField(controller: officeCtrl, decoration: const InputDecoration(labelText: 'Office Number')),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0A2472)),
                onPressed: () async {
                  final token = Supabase.instance.client.auth.currentSession?.accessToken;
                  final resp = await http.post(
                    Uri.parse('${AppEnv.apiBaseUrl}/api/v1/lecturers'),
                    headers: {
                      'Authorization': 'Bearer $token',
                      'Content-Type': 'application/json',
                    },
                    body: jsonEncode({
                      'department_id': selectedDeptId,
                      'full_name': nameCtrl.text.trim(),
                      'username': usernameCtrl.text.trim().isEmpty ? null : usernameCtrl.text.trim(),
                      'email': emailCtrl.text.trim(),
                      'password': passwordCtrl.text,
                      'office_number': officeCtrl.text.trim().isEmpty ? 'Faculty Office' : officeCtrl.text.trim(),
                    }),
                  );
                  if (ctx.mounted) {
                    if (resp.statusCode >= 400) {
                      final msg = jsonDecode(resp.body)['detail'] ?? 'Failed to register lecturer';
                      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(msg.toString())));
                    } else {
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Lecturer registered and Lecturer Portal activated.')),
                      );
                    }
                  }
                },
                child: const Text('Register & Activate Portal'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final deptsAsync = ref.watch(departmentsListProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Department Management'),
        actions: [
          IconButton(
            tooltip: 'Register Lecturer (Auto-Portal)',
            onPressed: () {
              final depts = deptsAsync.valueOrNull ?? [];
              _openRegisterLecturerSheet(context, depts);
            },
            icon: const Icon(Icons.person_add_alt_1_outlined),
          ),
          IconButton(
            tooltip: 'University Classroom Registry (45)',
            onPressed: () => context.go('/super-admin/classrooms'),
            icon: const Icon(Icons.meeting_room_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreateDepartmentSheet(context, ref),
        icon: const Icon(Icons.add_business_outlined),
        label: const Text('Add New Department'),
      ),
      body: deptsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error loading departments: $err')),
        data: (departments) => ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: departments.length,
          itemBuilder: (ctx, i) {
            final d = departments[i];
            final deptId = d['id'] as String;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${d['name']} (${d['code']})',
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text('Office: ${d['office_number']}'),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonal(
                          onPressed: () => context.go('/department/$deptId/classes'),
                          child: const Text('Class Scheduling'),
                        ),
                        FilledButton.tonal(
                          onPressed: () => context.go('/department/$deptId/exams'),
                          child: const Text('Exam Scheduling'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
