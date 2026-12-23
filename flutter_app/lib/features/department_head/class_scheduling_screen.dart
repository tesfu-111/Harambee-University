import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/env.dart';

final departmentClassesProvider =
    FutureProvider.family<List<Map<String, dynamic>>, String>((ref, departmentId) async {
  final rows = await Supabase.instance.client
      .from('timetable_entries')
      .select('*, courses(code, title), classrooms(room_number, building), lecturers(full_name)')
      .eq('department_id', departmentId)
      .order('day_of_week');
  return List<Map<String, dynamic>>.from(rows);
});

class ClassSchedulingScreen extends ConsumerWidget {
  const ClassSchedulingScreen({super.key, required this.departmentId});
  final String departmentId;

  Future<void> _openCreateClassSheet(BuildContext context, WidgetRef ref) async {
    final courseCtrl = TextEditingController();
    final lecturerCtrl = TextEditingController();
    final groupCtrl = TextEditingController();
    final roomCtrl = TextEditingController();
    String day = 'Monday';
    final startCtrl = TextEditingController(text: '09:00:00');
    final endCtrl = TextEditingController(text: '11:00:00');

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: StatefulBuilder(
          builder: (ctx, setModalState) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Schedule Class Session', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(controller: courseCtrl, decoration: const InputDecoration(labelText: 'Course ID')),
              TextField(controller: lecturerCtrl, decoration: const InputDecoration(labelText: 'Lecturer ID')),
              TextField(controller: groupCtrl, decoration: const InputDecoration(labelText: 'Student Group ID')),
              TextField(controller: roomCtrl, decoration: const InputDecoration(labelText: 'Classroom ID')),
              DropdownButtonFormField<String>(
                value: day,
                items: const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']
                    .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                    .toList(),
                onChanged: (v) => setModalState(() => day = v ?? 'Monday'),
                decoration: const InputDecoration(labelText: 'Day of Week'),
              ),
              Row(
                children: [
                  Expanded(child: TextField(controller: startCtrl, decoration: const InputDecoration(labelText: 'Start (HH:MM:SS)'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: endCtrl, decoration: const InputDecoration(labelText: 'End (HH:MM:SS)'))),
                ],
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () async {
                  final token = Supabase.instance.client.auth.currentSession?.accessToken;
                  final resp = await http.post(
                    Uri.parse('${AppEnv.apiBaseUrl}/api/v1/timetable'),
                    headers: {
                      'Authorization': 'Bearer $token',
                      'Content-Type': 'application/json',
                    },
                    body: jsonEncode({
                      'department_id': departmentId,
                      'academic_year_id': 'ay-2026',
                      'semester_id': 'sem-2026-1',
                      'course_id': courseCtrl.text.trim(),
                      'lecturer_id': lecturerCtrl.text.trim(),
                      'student_group_id': groupCtrl.text.trim(),
                      'classroom_id': roomCtrl.text.trim(),
                      'day_of_week': day,
                      'start_time': startCtrl.text.trim(),
                      'end_time': endCtrl.text.trim(),
                    }),
                  );
                  if (ctx.mounted) {
                    if (resp.statusCode >= 400) {
                      final detail = jsonDecode(resp.body)['detail'] ?? 'Conflict prevented scheduling';
                      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(detail.toString())));
                    } else {
                      ref.invalidate(departmentClassesProvider(departmentId));
                      Navigator.pop(ctx);
                    }
                  }
                },
                child: const Text('Validate & Save Class'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classesAsync = ref.watch(departmentClassesProvider(departmentId));
    return Scaffold(
      appBar: AppBar(title: const Text('Class Scheduling')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreateClassSheet(context, ref),
        icon: const Icon(Icons.add_outlined),
        label: const Text('Schedule Class'),
      ),
      body: classesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Failed to load classes: $err')),
        data: (entries) => ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: entries.length,
          itemBuilder: (ctx, i) {
            final item = entries[i];
            final crs = item['courses'] as Map<String, dynamic>?;
            final rm = item['classrooms'] as Map<String, dynamic>?;
            final lec = item['lecturers'] as Map<String, dynamic>?;
            return Card(
              child: ListTile(
                title: Text('${crs?['code'] ?? ''} · ${crs?['title'] ?? 'Class'}'),
                subtitle: Text(
                  '${item['day_of_week']} ${item['start_time']}–${item['end_time']} · ${rm?['room_number'] ?? ''} · ${lec?['full_name'] ?? ''}',
                ),
                trailing: Text(item['status']?.toString() ?? 'draft'),
              ),
            );
          },
        ),
      ),
    );
  }
}
