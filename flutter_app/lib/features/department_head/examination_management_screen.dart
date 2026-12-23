import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/env.dart';

final departmentExamsProvider =
    FutureProvider.family<List<Map<String, dynamic>>, String>((ref, departmentId) async {
  final rows = await Supabase.instance.client
      .from('examination_schedules')
      .select('*, courses(code, title), classrooms(room_number, building)')
      .eq('department_id', departmentId)
      .order('exam_date');
  return List<Map<String, dynamic>>.from(rows);
});

class ExaminationManagementScreen extends ConsumerWidget {
  const ExaminationManagementScreen({super.key, required this.departmentId});
  final String departmentId;

  Future<void> _callAction(
    BuildContext context,
    WidgetRef ref,
    String examId,
    String action,
  ) async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    final resp = await http.post(
      Uri.parse('${AppEnv.apiBaseUrl}/api/v1/examinations/$examId/$action'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (context.mounted) {
      final msg = resp.statusCode == 200
          ? 'Examination ${action}ed cleanly.'
          : (jsonDecode(resp.body)['detail'] ?? 'Conflict prevented $action.');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg.toString())));
    }
    ref.invalidate(departmentExamsProvider(departmentId));
  }

  Future<void> _openCreateExamSheet(BuildContext context, WidgetRef ref) async {
    final courseCtrl = TextEditingController();
    final roomCtrl = TextEditingController();
    final dateCtrl = TextEditingController(text: '2026-12-22');
    final startCtrl = TextEditingController(text: '09:00:00');
    final endCtrl = TextEditingController(text: '11:00:00');
    bool requiresLab = false;
    String requiredRoomType = 'Regular Classroom';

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
              Text('Schedule Examination', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(controller: courseCtrl, decoration: const InputDecoration(labelText: 'Course ID')),
              TextField(controller: roomCtrl, decoration: const InputDecoration(labelText: 'Classroom ID')),
              TextField(controller: dateCtrl, decoration: const InputDecoration(labelText: 'Exam Date (YYYY-MM-DD)')),
              Row(
                children: [
                  Expanded(child: TextField(controller: startCtrl, decoration: const InputDecoration(labelText: 'Start (HH:MM:SS)'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: endCtrl, decoration: const InputDecoration(labelText: 'End (HH:MM:SS)'))),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Requires Laboratory'),
                value: requiresLab,
                onChanged: (v) => setModalState(() {
                  requiresLab = v;
                  requiredRoomType = v ? 'Computer Laboratory' : 'Regular Classroom';
                }),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () async {
                  final token = Supabase.instance.client.auth.currentSession?.accessToken;
                  final resp = await http.post(
                    Uri.parse('${AppEnv.apiBaseUrl}/api/v1/examinations'),
                    headers: {
                      'Authorization': 'Bearer $token',
                      'Content-Type': 'application/json',
                    },
                    body: jsonEncode({
                      'department_id': departmentId,
                      'academic_year_id': 'ay-2026',
                      'semester_id': 'sem-2026-1',
                      'course_id': courseCtrl.text.trim(),
                      'classroom_id': roomCtrl.text.trim(),
                      'student_group_ids': ['default-group'],
                      'supervisor_ids': ['default-supervisor'],
                      'exam_date': dateCtrl.text.trim(),
                      'start_time': startCtrl.text.trim(),
                      'end_time': endCtrl.text.trim(),
                      'requires_lab': requiresLab,
                      'required_room_type': requiredRoomType,
                    }),
                  );
                  if (ctx.mounted) {
                    if (resp.statusCode >= 400) {
                      final detail = jsonDecode(resp.body)['detail'] ?? 'Conflict detected';
                      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(detail.toString())));
                    } else {
                      ref.invalidate(departmentExamsProvider(departmentId));
                      Navigator.pop(ctx);
                    }
                  }
                },
                child: const Text('Validate & Save Exam'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openAutoGeneratorSheet(BuildContext context, WidgetRef ref) async {
    final datesCtrl = TextEditingController(text: '2026-12-22, 2026-12-23, 2026-12-24');
    final defaultSlots = [
      {'id': 'slot-1', 'label': '08:00 AM - 10:00 AM', 'start_time': '08:00:00', 'end_time': '10:00:00'},
      {'id': 'slot-2', 'label': '02:00 PM - 04:00 PM', 'start_time': '14:00:00', 'end_time': '16:00:00'},
      {'id': 'slot-3', 'label': '04:00 PM - 06:00 PM', 'start_time': '16:00:00', 'end_time': '18:00:00'},
    ];
    final selectedSlotIds = <String>{'slot-1', 'slot-2', 'slot-3'};
    String roomFilter = 'all';
    bool isGenerating = false;
    bool isPublishing = false;
    List<Map<String, dynamic>> generated = [];
    String? feedback;

    final availableRoomsRows = await Supabase.instance.client
        .from('classrooms')
        .select('id, room_number, room_type, capacity, is_available')
        .eq('is_available', true);
    final coursesRows = await Supabase.instance.client
        .from('courses')
        .select('id, code, title, requires_lab, required_room_type, lecturer_id')
        .eq('department_id', departmentId);
    final groupsRows = await Supabase.instance.client
        .from('student_groups')
        .select('id, name, year_level')
        .eq('department_id', departmentId);

    if (!context.mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        minChildSize: 0.55,
        maxChildSize: 0.95,
        builder: (ctx, scrollCtrl) => StatefulBuilder(
          builder: (ctx, setModalState) {
            final filteredRoomIds = List<Map<String, dynamic>>.from(availableRoomsRows)
                .where((r) {
                  if (roomFilter == 'regular') return r['room_type'] == 'Regular Classroom';
                  if (roomFilter == 'lab') return r['room_type'] != 'Regular Classroom';
                  return true;
                })
                .map((r) => r['id'] as String)
                .toList();

            Future<void> runGenerate() async {
              setModalState(() {
                isGenerating = true;
                feedback = null;
              });
              try {
                final token = Supabase.instance.client.auth.currentSession?.accessToken;
                final examDates = datesCtrl.text
                    .split(',')
                    .map((d) => d.trim())
                    .where((d) => d.isNotEmpty)
                    .toList();
                final firstGroupId = groupsRows.isNotEmpty ? groupsRows.first['id'] : 'default-group';
                final candidates = List<Map<String, dynamic>>.from(coursesRows).map((c) => {
                  'course_id': c['id'],
                  'student_group_ids': [firstGroupId],
                  'preferred_supervisor_ids': c['lecturer_id'] != null ? [c['lecturer_id']] : [],
                  'requires_lab': c['requires_lab'] ?? false,
                  'required_room_type': c['required_room_type'] ?? 'Regular Classroom',
                }).toList();

                final resp = await http.post(
                  Uri.parse('${AppEnv.apiBaseUrl}/api/v1/examinations/auto-generate'),
                  headers: {
                    'Authorization': 'Bearer $token',
                    'Content-Type': 'application/json',
                  },
                  body: jsonEncode({
                    'department_id': departmentId,
                    'academic_year_id': 'ay-2026',
                    'semester_id': 'sem-2026-1',
                    'exam_dates': examDates,
                    'time_slots': defaultSlots.where((s) => selectedSlotIds.contains(s['id'])).toList(),
                    'selected_room_ids': filteredRoomIds,
                    'candidates': candidates,
                    'timezone': 'Africa/Addis_Ababa',
                  }),
                );
                if (resp.statusCode >= 400) {
                  final err = jsonDecode(resp.body)['detail'] ?? 'Generation failed.';
                  setModalState(() => feedback = err.toString());
                } else {
                  final data = jsonDecode(resp.body) as Map<String, dynamic>;
                  final rows = List<Map<String, dynamic>>.from(data['assignments'] ?? []);
                  setModalState(() {
                    generated = rows;
                    feedback = 'Generated ${rows.length} conflict-free exams (${filteredRoomIds.length} available rooms checked).';
                  });
                }
              } catch (e) {
                setModalState(() => feedback = 'Generator error: $e');
              } finally {
                setModalState(() => isGenerating = false);
              }
            }

            Future<void> runPublish(bool publishImmediately) async {
              if (generated.isEmpty) return;
              setModalState(() => isPublishing = true);
              try {
                final token = Supabase.instance.client.auth.currentSession?.accessToken;
                final resp = await http.post(
                  Uri.parse('${AppEnv.apiBaseUrl}/api/v1/examinations/auto-publish'),
                  headers: {
                    'Authorization': 'Bearer $token',
                    'Content-Type': 'application/json',
                  },
                  body: jsonEncode({
                    'department_id': departmentId,
                    'publish_immediately': publishImmediately,
                    'examinations': generated,
                  }),
                );
                if (!ctx.mounted) return;
                if (resp.statusCode >= 400) {
                  final err = jsonDecode(resp.body)['detail'] ?? 'Publish rejected due to conflict.';
                  setModalState(() => feedback = err.toString());
                } else {
                  ref.invalidate(departmentExamsProvider(departmentId));
                  Navigator.pop(ctx);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          publishImmediately
                              ? 'Published ${generated.length} exams to students & supervisors.'
                              : 'Saved ${generated.length} generated draft exams.',
                        ),
                      ),
                    );
                  }
                }
              } finally {
                if (ctx.mounted) setModalState(() => isPublishing = false);
              }
            }

            return ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'Automatic Examination Schedule Generator',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Africa/Addis_Ababa (24h EAT) · Available rooms only (maintenance excluded)',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: datesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Examination Dates (comma-separated YYYY-MM-DD)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Time Slots (24h EAT)', style: TextStyle(fontWeight: FontWeight.w600)),
                ...defaultSlots.map((slot) {
                  final id = slot['id']!;
                  return CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(slot['label']!),
                    subtitle: Text('${slot['start_time']} - ${slot['end_time']}'),
                    value: selectedSlotIds.contains(id),
                    onChanged: (checked) => setModalState(() {
                      if (checked == true) {
                        selectedSlotIds.add(id);
                      } else {
                        selectedSlotIds.remove(id);
                      }
                    }),
                  );
                }),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: roomFilter,
                  decoration: InputDecoration(
                    labelText: 'Available Rooms (${filteredRoomIds.length} matched)',
                    border: const OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All Available Rooms (Classrooms & Labs)')),
                    DropdownMenuItem(value: 'regular', child: Text('Regular Classrooms Only')),
                    DropdownMenuItem(value: 'lab', child: Text('Laboratory Rooms Only')),
                  ],
                  onChanged: (v) => setModalState(() => roomFilter = v ?? 'all'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: isGenerating ? null : runGenerate,
                  icon: const Icon(Icons.auto_awesome),
                  label: Text(isGenerating ? 'Generating...' : 'Generate Examination Timetable'),
                ),
                if (feedback != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(feedback!, style: const TextStyle(fontSize: 12)),
                  ),
                ],
                if (generated.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Generated Preview (${generated.length})',
                    style: Theme.of(ctx).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  ...generated.map((row) => Card(
                        child: ListTile(
                          dense: true,
                          title: Text('${row['exam_date']} · ${row['start_time']}–${row['end_time']}'),
                          subtitle: Text('Course: ${row['course_id']} · Room: ${row['classroom_id']}'),
                        ),
                      )),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: isPublishing ? null : () => runPublish(false),
                          child: const Text('Save Drafts'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: isPublishing ? null : () => runPublish(true),
                          child: Text(isPublishing ? 'Publishing...' : 'Publish Timetable'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final examsAsync = ref.watch(departmentExamsProvider(departmentId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Examination Management'),
        actions: [
          TextButton.icon(
            onPressed: () => _openAutoGeneratorSheet(context, ref),
            icon: const Icon(Icons.auto_awesome, color: Colors.white),
            label: const Text('Auto Generate', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreateExamSheet(context, ref),
        icon: const Icon(Icons.event_available_outlined),
        label: const Text('Schedule Exam'),
      ),
      body: examsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Failed to load examinations: $err')),
        data: (exams) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              color: const Color(0xFFEFF6FF),
              child: ListTile(
                leading: const Icon(Icons.auto_awesome, color: Color(0xFF0A2472)),
                title: const Text(
                  'Automatic Schedule Generator',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'Auto-assign available rooms, 24h EAT slots, and supervisors without conflicts.',
                ),
                trailing: FilledButton(
                  onPressed: () => _openAutoGeneratorSheet(context, ref),
                  child: const Text('Open'),
                ),
              ),
            ),
            const SizedBox(height: 10),
            ...exams.map((ex) {
              final course = ex['courses'] as Map<String, dynamic>?;
              final room = ex['classrooms'] as Map<String, dynamic>?;
              return Card(
                child: ListTile(
                  title: Text('${course?['code'] ?? ''} · ${course?['title'] ?? 'Exam'}'),
                  subtitle: Text(
                    '${ex['exam_date']} · ${ex['start_time']}–${ex['end_time']} · ${room?['room_number'] ?? ''} (${ex['status']} · v${ex['version']})',
                  ),
                  trailing: ex['status'] != 'cancelled'
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (ex['status'] == 'draft')
                              TextButton(
                                onPressed: () => _callAction(context, ref, ex['id'] as String, 'publish'),
                                child: const Text('Publish'),
                              ),
                            TextButton(
                              onPressed: () => _callAction(context, ref, ex['id'] as String, 'cancel'),
                              child: const Text('Cancel'),
                            ),
                          ],
                        )
                      : Text('v${ex['version']}'),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
