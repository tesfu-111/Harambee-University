import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/env.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/storage/local_sqlite_db.dart';

final departmentStudentSummaryProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, departmentId) async {
  try {
    if (AppEnv.supabaseUrl.isNotEmpty) {
      final token = Supabase.instance.client.auth.currentSession?.accessToken;
      if (token != null) {
        final resp = await http.get(
          Uri.parse('${AppEnv.apiBaseUrl}/api/v1/departments/$departmentId/students'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 6));
        if (resp.statusCode < 400) {
          final parsed = Map<String, dynamic>.from(jsonDecode(resp.body) as Map);
          await LocalSqliteDb.instance.cacheDashboardPayload('dept_$departmentId', parsed);
          return parsed;
        }
      }
    }
  } catch (_) {
    // Fall back to Local SQLite database when offline
  }

  final cached = await LocalSqliteDb.instance.getCachedDashboardPayload('dept_$departmentId');
  if (cached != null) return cached;
  return LocalSqliteDb.instance.buildOfflineDepartmentSummary(departmentId);
});

class DynamicDepartmentDashboard extends ConsumerWidget {
  const DynamicDepartmentDashboard({super.key, required this.departmentId});
  final String departmentId;

  Future<void> _editDepartmentStudentCount(
    BuildContext context,
    WidgetRef ref,
    int currentCount,
  ) async {
    final countCtrl = TextEditingController(text: currentCount.toString());
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update Department Student Count'),
        content: TextField(
          controller: countCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Total Students in Department',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0A2472)),
            onPressed: () async {
              final nextCount = int.tryParse(countCtrl.text.trim());
              if (nextCount == null || nextCount < 0) return;

              await LocalSqliteDb.instance.updateDepartmentStudentCount(departmentId, nextCount);
              try {
                if (AppEnv.supabaseUrl.isNotEmpty) {
                  final token = Supabase.instance.client.auth.currentSession?.accessToken;
                  if (token != null) {
                    await http.patch(
                      Uri.parse('${AppEnv.apiBaseUrl}/api/v1/departments/$departmentId/student-count'),
                      headers: {
                        'Authorization': 'Bearer $token',
                        'Content-Type': 'application/json',
                      },
                      body: jsonEncode({'student_count': nextCount}),
                    );
                  }
                }
              } catch (_) {
                await LocalSqliteDb.instance.enqueueSync(
                  '/api/v1/departments/$departmentId/student-count',
                  'PATCH',
                  {'student_count': nextCount},
                );
              }
              ref.invalidate(departmentStudentSummaryProvider(departmentId));
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save Count'),
          ),
        ],
      ),
    );
  }

  Future<void> _registerDepartmentLecturer(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final officeCtrl = TextEditingController();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Register Department Lecturer', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Full Name')),
            TextField(controller: usernameCtrl, decoration: const InputDecoration(labelText: 'Portal Username')),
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
                if (AppEnv.supabaseUrl.isNotEmpty) {
                  final token = Supabase.instance.client.auth.currentSession?.accessToken;
                  final resp = await http.post(
                    Uri.parse('${AppEnv.apiBaseUrl}/api/v1/lecturers'),
                    headers: {
                      'Authorization': 'Bearer $token',
                      'Content-Type': 'application/json',
                    },
                    body: jsonEncode({
                      'department_id': departmentId,
                      'full_name': nameCtrl.text.trim(),
                      'username': usernameCtrl.text.trim().isEmpty ? null : usernameCtrl.text.trim(),
                      'email': emailCtrl.text.trim(),
                      'password': passwordCtrl.text,
                      'office_number': officeCtrl.text.trim().isEmpty ? 'Faculty Office' : officeCtrl.text.trim(),
                    }),
                  );
                  if (ctx.mounted && resp.statusCode >= 400) {
                    final msg = jsonDecode(resp.body)['detail'] ?? 'Failed to register lecturer';
                    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(msg.toString())));
                    return;
                  }
                }
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Lecturer registered and Lecturer Portal activated.')),
                  );
                }
              },
              child: const Text('Save & Provision Portal'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final studentSummaryAsync = ref.watch(departmentStudentSummaryProvider(departmentId));
    final groups = studentSummaryAsync.valueOrNull != null
        ? List<Map<String, dynamic>>.from(studentSummaryAsync.valueOrNull!['student_groups'] as List? ?? [])
        : <Map<String, dynamic>>[];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A2472),
        foregroundColor: Colors.white,
        title: Text('Department ($departmentId)'),
        actions: [
          IconButton(
            tooltip: 'Logout',
            onPressed: () => signOutActiveUser(ref),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          studentSummaryAsync.when(
            data: (data) {
              final deptCount = (data['department_student_count'] ?? data['total_group_students'] ?? 0) as int;
              final portalAccounts = data['registered_student_accounts'] ?? 0;
              final byYear = List<Map<String, dynamic>>.from(data['by_year'] as List? ?? []);
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Department Student Count (SQLite)',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          TextButton.icon(
                            onPressed: () => _editDepartmentStudentCount(context, ref, deptCount),
                            icon: const Icon(Icons.edit, size: 16),
                            label: const Text('Edit Count'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '$deptCount total students · $portalAccounts self-registered accounts · ${groups.length} groups',
                        style: const TextStyle(color: Color(0xFF0A2472), fontWeight: FontWeight.w600),
                      ),
                      if (byYear.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: byYear
                              .map(
                                (item) => Text(
                                  'Y${item['year']}: ${item['group_students']} (${item['portal_accounts']} logins)',
                                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
            loading: () => const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: LinearProgressIndicator(),
              ),
            ),
            error: (_, __) => Card(
              child: ListTile(
                title: const Text('Department Student Count'),
                subtitle: const Text('Tap refresh to reload from Local SQLite.'),
                trailing: IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: () => ref.invalidate(departmentStudentSummaryProvider(departmentId)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.person_add_alt_1_outlined),
              title: const Text('Register Department Lecturer'),
              subtitle: const Text('Automatically provisions Lecturer Portal access.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _registerDepartmentLecturer(context),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.calendar_month_outlined),
              title: const Text('Class Scheduling'),
              subtitle: const Text('Cross-department room, lecturer, group & capacity validation.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/department/$departmentId/classes'),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.event_note_outlined),
              title: const Text('Examination Management'),
              subtitle: const Text('Shared room checks, supervisors, student groups & audit history.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/department/$departmentId/exams'),
            ),
          ),
        ],
      ),
    );
  }
}
