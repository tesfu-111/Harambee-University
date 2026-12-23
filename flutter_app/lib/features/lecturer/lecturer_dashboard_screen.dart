import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/env.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/storage/local_sqlite_db.dart';
import '../../main.dart';

class LecturerDashboardScreen extends ConsumerStatefulWidget {
  const LecturerDashboardScreen({super.key});

  @override
  ConsumerState<LecturerDashboardScreen> createState() => _LecturerDashboardScreenState();
}

class _LecturerDashboardScreenState extends ConsumerState<LecturerDashboardScreen> {
  int _tabIndex = 0;
  bool _loading = true;
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<String?> _token() async =>
      AppEnv.supabaseUrl.isNotEmpty ? Supabase.instance.client.auth.currentSession?.accessToken : null;

  Future<void> _loadDashboard() async {
    setState(() => _loading = true);
    try {
      final token = await _token();
      if (token != null) {
        final res = await http.get(
          Uri.parse('${AppEnv.apiBaseUrl}/api/v1/lecturer/dashboard'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body) as Map<String, dynamic>;
          await LocalSqliteDb.instance.cacheDashboardPayload('lecturer_dashboard', decoded);
          if (mounted) {
            setState(() {
              _data = decoded;
              _loading = false;
            });
          }
          return;
        }
      }
    } catch (_) {
      // Load from Local SQLite when offline
    }

    final cached = await LocalSqliteDb.instance.getCachedDashboardPayload('lecturer_dashboard');
    if (cached != null) {
      if (mounted) setState(() => _data = cached);
    } else {
      final session = await LocalSqliteDb.instance.getActiveSession() ?? <String, dynamic>{};
      final offline = await LocalSqliteDb.instance.buildOfflineLecturerDashboard(session);
      if (mounted) setState(() => _data = offline);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _sendAnnouncement(String courseId, String title, String message) async {
    final token = await _token();
    await http.post(
      Uri.parse('${AppEnv.apiBaseUrl}/api/v1/lecturer/announcements'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'course_id': courseId,
        'title': title,
        'message': message,
      }),
    );
    await _loadDashboard();
  }

  Future<void> _submitChangeRequest(
    String entryId,
    String day,
    String startTime,
    String endTime,
    String roomId,
    String reason,
  ) async {
    final token = await _token();
    await http.post(
      Uri.parse('${AppEnv.apiBaseUrl}/api/v1/lecturer/change-requests'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'timetable_entry_id': entryId,
        'requested_day': day,
        'requested_start_time': startTime,
        'requested_end_time': endTime,
        'requested_classroom_id': roomId,
        'reason': reason,
      }),
    );
    await _loadDashboard();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authSessionProvider).valueOrNull;
    final courses = (_data['courses'] as List<dynamic>? ?? []);
    final timetable = (_data['timetable'] as List<dynamic>? ?? []);
    final materials = (_data['materials'] as List<dynamic>? ?? []);
    final assignments = (_data['assignments'] as List<dynamic>? ?? []);
    final notifications = (_data['notifications'] as List<dynamic>? ?? []);
    final changeRequests = (_data['change_requests'] as List<dynamic>? ?? []);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A2472),
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Lecturer Portal', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            Text(
              session?.fullName ?? 'Harambee Faculty',
              style: const TextStyle(fontSize: 11, color: Color(0xFFFDE047)),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Toggle Light / Dark Mode',
            onPressed: () {
              final current = ref.read(themeModeProvider);
              ref.read(themeModeProvider.notifier).state =
                  current == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
            },
            icon: const Icon(Icons.brightness_6),
          ),
          IconButton(
            tooltip: 'Logout',
            onPressed: () => signOutActiveUser(ref),
            icon: const Icon(Icons.logout),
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
                  // 0: Home Overview
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A2472),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Welcome, ${session?.fullName ?? "Lecturer"}',
                              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${courses.length} Courses · ${timetable.length} Classes · ${assignments.length} Assignments',
                              style: const TextStyle(color: Color(0xFFFDE047), fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text('Recent Notifications', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      ...notifications.take(5).map((n) => Card(
                            child: ListTile(
                              title: Text(n['title']?.toString() ?? ''),
                              subtitle: Text(n['message']?.toString() ?? ''),
                            ),
                          )),
                    ],
                  ),
                  // 1: Read-Only Timetable + Change Request
                  ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: timetable.length,
                    itemBuilder: (ctx, idx) {
                      final t = timetable[idx] as Map<String, dynamic>;
                      return Card(
                        child: ListTile(
                          title: Text('${t["day_of_week"]} · ${t["start_time"]}–${t["end_time"]}'),
                          subtitle: Text('Course: ${t["course_id"]} · Room: ${t["classroom_id"]}'),
                          trailing: TextButton(
                            onPressed: () => _submitChangeRequest(
                              t['id'].toString(),
                              'Wednesday',
                              '14:00',
                              '16:00',
                              t['classroom_id'].toString(),
                              'Requested via Mobile App',
                            ),
                            child: const Text('Request Change'),
                          ),
                        ),
                      );
                    },
                  ),
                  // 2: Courses, Materials, Assignments & Announcements
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text('Assigned Courses', style: TextStyle(fontWeight: FontWeight.bold)),
                      ...courses.map((c) => Card(
                            child: ListTile(
                              title: Text('${c["code"]} · ${c["title"]}'),
                              subtitle: Text('Year ${c["year_level"]} · ${c["credit_hours"]} Cr'),
                              trailing: IconButton(
                                icon: const Icon(Icons.campaign),
                                onPressed: () => _sendAnnouncement(
                                  c['id'].toString(),
                                  'Class Update',
                                  'Please review updated lecture notes before class.',
                                ),
                              ),
                            ),
                          )),
                      const SizedBox(height: 12),
                      Text('Materials (${materials.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
                      ...materials.map((m) => ListTile(
                            leading: const Icon(Icons.description),
                            title: Text(m['title']?.toString() ?? ''),
                            subtitle: Text(m['file_type']?.toString() ?? ''),
                          )),
                    ],
                  ),
                  // 3: Change Requests & Profile
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text('Timetable Change Requests', style: TextStyle(fontWeight: FontWeight.bold)),
                      ...changeRequests.map((r) => Card(
                            child: ListTile(
                              title: Text('${r["requested_day"]} ${r["requested_start_time"]}'),
                              subtitle: Text(r['reason']?.toString() ?? ''),
                              trailing: Text(r['status']?.toString().toUpperCase() ?? 'PENDING'),
                            ),
                          )),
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
          NavigationDestination(icon: Icon(Icons.calendar_today), label: 'Timetable'),
          NavigationDestination(icon: Icon(Icons.menu_book), label: 'Teaching'),
          NavigationDestination(icon: Icon(Icons.notifications), label: 'Requests'),
        ],
      ),
    );
  }
}
