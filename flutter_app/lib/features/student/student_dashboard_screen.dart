import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/env.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/storage/local_sqlite_db.dart';
import '../../main.dart';

class StudentDashboardScreen extends ConsumerStatefulWidget {
  const StudentDashboardScreen({super.key});

  @override
  ConsumerState<StudentDashboardScreen> createState() => _StudentDashboardScreenState();
}

class _StudentDashboardScreenState extends ConsumerState<StudentDashboardScreen> {
  int _tabIndex = 0;
  int _schedSubTab = 0; // 0: Timetable, 1: Exam Schedule
  int _courseSubTab = 0; // 0: Courses, 1: Materials, 2: Assignments
  int _moreSubTab = 0; // 0: Announcements/Alerts, 1: Confidential Report, 2: Profile & Settings
  String _classView = 'Weekly';
  String _selectedDay = 'Monday';
  String _materialQuery = '';
  String _assignmentFilter = 'All';
  String _language = 'en';
  bool _loading = true;
  Map<String, dynamic>? _dashboard;
  final Set<String> _readNotificationIds = {};

  static const _reportCategories = [
    'Class attendance issue',
    'Course delivery concern',
    'Timetable or class issue',
    'Communication concern',
    'Other academic concern',
  ];

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _loadDashboard() async {
    try {
      if (AppEnv.supabaseUrl.isNotEmpty) {
        final token = Supabase.instance.client.auth.currentSession?.accessToken;
        if (token != null) {
          final resp = await http.get(
            Uri.parse('${AppEnv.apiBaseUrl}/api/v1/student/dashboard'),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 6));
          if (resp.statusCode == 200 && mounted) {
            final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
            await LocalSqliteDb.instance.cacheDashboardPayload('student_dashboard', decoded);
            setState(() {
              _dashboard = decoded;
              _language = (decoded['student']?['language_preference'] as String?) ?? 'en';
              _loading = false;
            });
            return;
          }
        }
      }
    } catch (_) {
      // Load from Local SQLite when offline
    }

    final cached = await LocalSqliteDb.instance.getCachedDashboardPayload('student_dashboard');
    if (cached != null && mounted) {
      setState(() {
        _dashboard = cached;
        _language = (cached['student']?['language_preference'] as String?) ?? 'en';
        _loading = false;
      });
      return;
    }

    final session = await LocalSqliteDb.instance.getActiveSession() ?? <String, dynamic>{};
    final offline = await LocalSqliteDb.instance.buildOfflineStudentDashboard(session);
    if (mounted) {
      setState(() {
        _dashboard = offline;
        _loading = false;
      });
    }
  }

  String _welcomeGreeting(String name) {
    switch (_language) {
      case 'am':
        return 'እንኳን ደህና መጡ፣ $name';
      case 'om':
        return 'Baga nagaan dhuftan, $name';
      default:
        return 'Welcome back, $name';
    }
  }

  String _assignmentStatus(String dueDate) {
    final due = DateTime.tryParse(dueDate);
    if (due == null) return 'Upcoming';
    final today = DateTime.now();
    final diff = due.difference(DateTime(today.year, today.month, today.day)).inDays;
    if (diff < 0) return 'Overdue';
    if (diff <= 3) return 'Due Soon';
    return 'Upcoming';
  }

  Future<void> _submitConfidentialReport({
    required String lecturerId,
    required String courseId,
    required String category,
    required String description,
  }) async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) return;
    final todayStr = DateTime.now().toIso8601String().split('T').first;
    final resp = await http.post(
      Uri.parse('${AppEnv.apiBaseUrl}/api/v1/student/reports'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'lecturer_id': lecturerId,
        'course_id': courseId,
        'category': category,
        'description': description,
        'submitted_date': todayStr,
      }),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            resp.statusCode < 300
                ? 'Confidential report delivered privately to Department Head.'
                : (jsonDecode(resp.body)['detail'] ?? 'Failed to submit report').toString(),
          ),
        ),
      );
      if (resp.statusCode < 300) {
        _loadDashboard();
      }
    }
  }

  Future<void> _updateProfile({
    required String fullName,
    required String phone,
    required String bio,
    required String languagePreference,
  }) async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) return;
    final resp = await http.patch(
      Uri.parse('${AppEnv.apiBaseUrl}/api/v1/student/profile'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'full_name': fullName,
        'phone': phone,
        'bio': bio,
        'language_preference': languagePreference,
      }),
    );
    if (mounted && resp.statusCode == 200) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile & preferences saved.')),
      );
      _loadDashboard();
    }
  }

  Future<void> _openReportDialog(
    List<dynamic> lecturers,
    List<dynamic> courses,
  ) async {
    if (lecturers.isEmpty || courses.isEmpty) return;
    String lecId = lecturers.first['id'].toString();
    String crsId = courses.first['id'].toString();
    String category = _reportCategories.first;
    final descCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Confidential Report to Department Head',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              const Text(
                'Hidden from lecturers and other students.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: lecId,
                items: lecturers
                    .map((l) => DropdownMenuItem(
                          value: l['id'].toString(),
                          child: Text(l['full_name']?.toString() ?? ''),
                        ))
                    .toList(),
                onChanged: (v) => setSheet(() => lecId = v ?? lecId),
                decoration: const InputDecoration(labelText: 'Lecturer'),
              ),
              DropdownButtonFormField<String>(
                value: crsId,
                items: courses
                    .map((c) => DropdownMenuItem(
                          value: c['id'].toString(),
                          child: Text('${c["code"]} · ${c["title"]}'),
                        ))
                    .toList(),
                onChanged: (v) => setSheet(() => crsId = v ?? crsId),
                decoration: const InputDecoration(labelText: 'Course'),
              ),
              DropdownButtonFormField<String>(
                value: category,
                items: _reportCategories
                    .map((cat) => DropdownMenuItem(value: cat, child: Text(cat)))
                    .toList(),
                onChanged: (v) => setSheet(() => category = v ?? category),
                decoration: const InputDecoration(labelText: 'Category'),
              ),
              TextField(
                controller: descCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Description (min 10 chars)'),
              ),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0A2472)),
                onPressed: () async {
                  if (descCtrl.text.trim().length < 10) return;
                  Navigator.pop(ctx);
                  await _submitConfidentialReport(
                    lecturerId: lecId,
                    courseId: crsId,
                    category: category,
                    description: descCtrl.text.trim(),
                  );
                },
                child: const Text('Confirm Confidential Submit'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stu = (_dashboard?['student'] as Map<String, dynamic>?) ?? {};
    final dept = (_dashboard?['department'] as Map<String, dynamic>?) ?? {};
    final lecturers = (_dashboard?['lecturers'] as List<dynamic>?) ?? [];
    final courses = (_dashboard?['courses'] as List<dynamic>?) ?? [];
    final timetable = (_dashboard?['timetable'] as List<dynamic>?) ?? [];
    final exams = (_dashboard?['examinations'] as List<dynamic>?) ?? [];
    final materials = (_dashboard?['materials'] as List<dynamic>?) ?? [];
    final assignments = (_dashboard?['assignments'] as List<dynamic>?) ?? [];
    final notifications = (_dashboard?['notifications'] as List<dynamic>?) ?? [];
    final reports = (_dashboard?['reports'] as List<dynamic>?) ?? [];
    final themeMode = ref.watch(themeModeProvider);

    final unreadCount = notifications
        .where((n) => !_readNotificationIds.contains(n['id']?.toString() ?? ''))
        .length;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A2472),
        foregroundColor: Colors.white,
        title: const Text('Harambee Student Portal'),
        actions: [
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _language,
              dropdownColor: const Color(0xFF0A2472),
              style: const TextStyle(color: Colors.white, fontSize: 12),
              items: const [
                DropdownMenuItem(value: 'en', child: Text('EN')),
                DropdownMenuItem(value: 'am', child: Text('አማ')),
                DropdownMenuItem(value: 'om', child: Text('OM')),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() => _language = v);
                _updateProfile(
                  fullName: stu['full_name']?.toString() ?? '',
                  phone: stu['phone']?.toString() ?? '',
                  bio: stu['bio']?.toString() ?? '',
                  languagePreference: v,
                );
              },
            ),
          ),
          IconButton(
            tooltip: 'Toggle Theme',
            onPressed: () {
              ref.read(themeModeProvider.notifier).state =
                  themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
            },
            icon: Icon(themeMode == ThemeMode.dark ? Icons.light_mode : Icons.dark_mode),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadDashboard,
              child: IndexedStack(
                index: _tabIndex,
                children: [
                  // TAB 0: DASHBOARD OVERVIEW (8 KPIs + Previews)
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        color: const Color(0xFF0A2472),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${dept["name"] ?? ""} · Year ${stu["year_level"] ?? ""} · ${stu["section"] ?? ""}',
                                style: const TextStyle(color: Color(0xFFFDE047), fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _welcomeGreeting(stu['full_name']?.toString() ?? 'Student'),
                                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                stu['student_code']?.toString() ?? '',
                                style: const TextStyle(color: Colors.white70, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 2,
                        childAspectRatio: 2.1,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        children: [
                          _KpiCard(title: "Today's Classes", value: timetable.length.toString()),
                          _KpiCard(title: 'Upcoming Classes', value: timetable.length.toString()),
                          _KpiCard(title: 'Enrolled Courses', value: courses.length.toString()),
                          _KpiCard(title: 'New Materials', value: materials.length.toString()),
                          _KpiCard(title: 'Pending Tasks', value: assignments.length.toString()),
                          _KpiCard(title: 'Upcoming Exams', value: exams.length.toString()),
                          _KpiCard(title: 'Unread Alerts', value: unreadCount.toString()),
                          _KpiCard(title: 'My Reports', value: reports.length.toString()),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Text('Recent Announcements', style: TextStyle(fontWeight: FontWeight.bold)),
                      ...notifications.take(2).map((n) => Card(
                            child: ListTile(
                              title: Text(n['title']?.toString() ?? ''),
                              subtitle: Text(n['message']?.toString() ?? ''),
                            ),
                          )),
                    ],
                  ),

                  // TAB 1: MY TIMETABLE & EXAM SCHEDULE (READ-ONLY)
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      SegmentedButton<int>(
                        segments: [
                          ButtonSegment(value: 0, label: Text('Classes (${timetable.length})')),
                          ButtonSegment(value: 1, label: Text('Exams (${exams.length})')),
                        ],
                        selected: {_schedSubTab},
                        onSelectionChanged: (s) => setState(() => _schedSubTab = s.first),
                      ),
                      const SizedBox(height: 12),
                      if (_schedSubTab == 0) ...[
                        Wrap(
                          spacing: 8,
                          children: ['Daily', 'Weekly', 'List'].map((vm) {
                            return ChoiceChip(
                              label: Text(vm),
                              selected: _classView == vm,
                              onSelected: (_) => setState(() => _classView = vm),
                            );
                          }).toList(),
                        ),
                        if (_classView == 'Daily')
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']
                                  .map((d) => Padding(
                                        padding: const EdgeInsets.only(right: 6),
                                        child: ChoiceChip(
                                          label: Text(d.substring(0, 3)),
                                          selected: _selectedDay == d,
                                          onSelected: (_) => setState(() => _selectedDay = d),
                                        ),
                                      ))
                                  .toList(),
                            ),
                          ),
                        ...timetable
                            .where((t) => _classView != 'Daily' || t['day_of_week'] == _selectedDay)
                            .map((t) {
                          final crs = t['courses'] as Map<String, dynamic>?;
                          final rm = t['classrooms'] as Map<String, dynamic>?;
                          final lec = t['lecturers'] as Map<String, dynamic>?;
                          return Card(
                            child: ListTile(
                              title: Text('${crs?["code"] ?? ""} · ${crs?["title"] ?? ""}'),
                              subtitle: Text(
                                '${t["day_of_week"]} ${t["start_time"]}–${t["end_time"]} · ${rm?["room_number"] ?? ""} · ${lec?["full_name"] ?? ""}',
                              ),
                              trailing: Text(t['is_cancelled'] == true ? 'CANCELLED' : 'PUBLISHED'),
                            ),
                          );
                        }),
                      ] else ...[
                        ...exams.map((ex) {
                          final crs = ex['courses'] as Map<String, dynamic>?;
                          final rm = ex['classrooms'] as Map<String, dynamic>?;
                          return Card(
                            child: ListTile(
                              title: Text('${crs?["code"] ?? ""} · ${crs?["title"] ?? "Examination"}'),
                              subtitle: Text(
                                '${ex["exam_date"]} · ${ex["start_time"]}–${ex["end_time"]} · ${rm?["room_number"] ?? ""}',
                              ),
                              trailing: Text((ex['status']?.toString() ?? 'published').toUpperCase()),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),

                  // TAB 2: COURSES, MATERIALS & ASSIGNMENTS (READ-ONLY)
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      SegmentedButton<int>(
                        segments: [
                          ButtonSegment(value: 0, label: Text('Courses (${courses.length})')),
                          ButtonSegment(value: 1, label: Text('Files (${materials.length})')),
                          ButtonSegment(value: 2, label: Text('Tasks (${assignments.length})')),
                        ],
                        selected: {_courseSubTab},
                        onSelectionChanged: (s) => setState(() => _courseSubTab = s.first),
                      ),
                      const SizedBox(height: 12),
                      if (_courseSubTab == 0)
                        ...courses.map((c) => Card(
                              child: ListTile(
                                title: Text('${c["code"]} · ${c["title"]}'),
                                subtitle: Text('Year ${c["year_level"]} · ${c["credit_hours"]} Credits'),
                              ),
                            )),
                      if (_courseSubTab == 1) ...[
                        TextField(
                          decoration: const InputDecoration(
                            labelText: 'Search materials',
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) => setState(() => _materialQuery = v.toLowerCase()),
                        ),
                        const SizedBox(height: 8),
                        ...materials
                            .where((m) =>
                                _materialQuery.isEmpty ||
                                (m['title']?.toString().toLowerCase().contains(_materialQuery) ?? false))
                            .map((m) => Card(
                                  child: ListTile(
                                    leading: const Icon(Icons.description),
                                    title: Text(m['title']?.toString() ?? ''),
                                    subtitle: Text('${m["file_type"]} · ${m["storage_path"]}'),
                                    trailing: const Icon(Icons.download),
                                  ),
                                )),
                      ],
                      if (_courseSubTab == 2) ...[
                        Wrap(
                          spacing: 6,
                          children: ['All', 'Upcoming', 'Due Soon', 'Overdue'].map((f) {
                            return ChoiceChip(
                              label: Text(f),
                              selected: _assignmentFilter == f,
                              onSelected: (_) => setState(() => _assignmentFilter = f),
                            );
                          }).toList(),
                        ),
                        ...assignments
                            .where((a) =>
                                _assignmentFilter == 'All' ||
                                _assignmentStatus(a['due_date']?.toString() ?? '') == _assignmentFilter)
                            .map((a) {
                          final statusLabel = _assignmentStatus(a['due_date']?.toString() ?? '');
                          return Card(
                            child: ListTile(
                              title: Text(a['title']?.toString() ?? ''),
                              subtitle: Text('Due ${a["due_date"]} · ${a["total_points"]} pts'),
                              trailing: Text(statusLabel),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),

                  // TAB 3: NOTIFICATIONS, CONFIDENTIAL REPORTS, PROFILE & SETTINGS
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 0, label: Text('Notices')),
                          ButtonSegment(value: 1, label: Text('Reports')),
                          ButtonSegment(value: 2, label: Text('Profile')),
                        ],
                        selected: {_moreSubTab},
                        onSelectionChanged: (s) => setState(() => _moreSubTab = s.first),
                      ),
                      const SizedBox(height: 12),
                      if (_moreSubTab == 0) ...[
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () {
                              setState(() {
                                for (final n in notifications) {
                                  _readNotificationIds.add(n['id']?.toString() ?? '');
                                }
                              });
                            },
                            child: const Text('Mark All Read'),
                          ),
                        ),
                        ...notifications.map((n) {
                          final id = n['id']?.toString() ?? '';
                          final unread = !_readNotificationIds.contains(id);
                          return Card(
                            child: ListTile(
                              onTap: () => setState(() => _readNotificationIds.add(id)),
                              title: Text(n['title']?.toString() ?? ''),
                              subtitle: Text(n['message']?.toString() ?? ''),
                              trailing: unread ? const Text('NEW') : null,
                            ),
                          );
                        }),
                      ],
                      if (_moreSubTab == 1) ...[
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0A2472)),
                          onPressed: () => _openReportDialog(lecturers, courses),
                          icon: const Icon(Icons.shield_outlined),
                          label: const Text('Report a Lecturer (Confidential)'),
                        ),
                        const SizedBox(height: 10),
                        ...reports.map((r) => Card(
                              child: ListTile(
                                title: Text(r['category']?.toString() ?? 'Confidential Report'),
                                subtitle: Text(
                                  '${r["description"] ?? ""}${r["department_response"] != null ? "\nResponse: ${r["department_response"]}" : ""}',
                                ),
                                trailing: Text(r['status']?.toString() ?? 'Submitted'),
                              ),
                            )),
                      ],
                      if (_moreSubTab == 2) ...[
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.lock_outline),
                            title: Text(stu['full_name']?.toString() ?? ''),
                            subtitle: Text(
                              'ID: ${stu["student_code"] ?? ""} · ${stu["program"] ?? ""}\n${dept["name"] ?? ""} · Year ${stu["year_level"] ?? ""} · ${stu["section"] ?? ""}',
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.tonalIcon(
                          onPressed: () => signOutActiveUser(ref),
                          icon: const Icon(Icons.logout),
                          label: const Text('Logout'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.calendar_today), label: 'Schedule'),
          NavigationDestination(icon: Icon(Icons.menu_book), label: 'Courses'),
          NavigationDestination(icon: Icon(Icons.shield), label: 'More'),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({required this.title, required this.value});
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(title, style: const TextStyle(fontSize: 11, color: Colors.black54)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}
