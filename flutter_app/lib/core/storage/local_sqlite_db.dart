import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class LocalSqliteDb {
  LocalSqliteDb._();
  static final LocalSqliteDb instance = LocalSqliteDb._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'harambee_university.db');
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: _onCreate,
    );
    return _db!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS departments (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        code TEXT NOT NULL,
        student_count INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS student_groups (
        id TEXT PRIMARY KEY,
        department_id TEXT NOT NULL,
        name TEXT NOT NULL,
        year_level INTEGER NOT NULL DEFAULT 1,
        section TEXT NOT NULL DEFAULT 'Sec A',
        student_count INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS local_users (
        id TEXT PRIMARY KEY,
        full_name TEXT NOT NULL,
        username TEXT UNIQUE NOT NULL,
        email TEXT UNIQUE NOT NULL,
        password TEXT NOT NULL,
        role TEXT NOT NULL,
        department_id TEXT,
        student_group_id TEXT,
        student_code TEXT,
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_session (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        user_id TEXT NOT NULL,
        full_name TEXT NOT NULL,
        email TEXT NOT NULL,
        username TEXT,
        role TEXT NOT NULL,
        department_id TEXT,
        student_group_id TEXT,
        student_code TEXT,
        source TEXT NOT NULL DEFAULT 'sqlite'
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS dashboard_cache (
        cache_key TEXT PRIMARY KEY,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS timetable_entries (
        id TEXT PRIMARY KEY,
        department_id TEXT NOT NULL,
        course_code TEXT NOT NULL,
        course_title TEXT NOT NULL,
        lecturer_name TEXT NOT NULL,
        room_number TEXT NOT NULL,
        day_of_week TEXT NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        group_name TEXT NOT NULL,
        is_cancelled INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS examinations (
        id TEXT PRIMARY KEY,
        department_id TEXT NOT NULL,
        course_code TEXT NOT NULL,
        course_title TEXT NOT NULL,
        room_number TEXT NOT NULL,
        exam_date TEXT NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'published'
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        endpoint TEXT NOT NULL,
        method TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        created_at TEXT NOT NULL,
        synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await _seedInitialData(db);
  }

  Future<void> _seedInitialData(Database db) async {
    final now = DateTime.now().toIso8601String();
    await db.insert('departments', {
      'id': 'dept-cs',
      'name': 'Computer Science',
      'code': 'CS',
      'student_count': 420,
      'updated_at': now,
    });
    await db.insert('departments', {
      'id': 'dept-it',
      'name': 'Information Technology',
      'code': 'IT',
      'student_count': 310,
      'updated_at': now,
    });
    await db.insert('departments', {
      'id': 'dept-acc',
      'name': 'Accounting & Finance',
      'code': 'ACC',
      'student_count': 280,
      'updated_at': now,
    });

    await db.insert('student_groups', {
      'id': 'grp-cs-y3a',
      'department_id': 'dept-cs',
      'name': 'CS Year 3 - Sec A',
      'year_level': 3,
      'section': 'Sec A',
      'student_count': 52,
    });
    await db.insert('student_groups', {
      'id': 'grp-cs-y2a',
      'department_id': 'dept-cs',
      'name': 'CS Year 2 - Sec A',
      'year_level': 2,
      'section': 'Sec A',
      'student_count': 58,
    });
    await db.insert('student_groups', {
      'id': 'grp-it-y2a',
      'department_id': 'dept-it',
      'name': 'IT Year 2 - Sec A',
      'year_level': 2,
      'section': 'Sec A',
      'student_count': 48,
    });

    await db.insert('local_users', {
      'id': 'usr-super',
      'full_name': 'Dr. Tadesse Bekele',
      'username': 'superadmin',
      'email': 'superadmin@harambee.edu.et',
      'password': 'Harambee@2026',
      'role': 'super_admin',
      'department_id': null,
      'is_active': 1,
    });
    await db.insert('local_users', {
      'id': 'usr-head-cs',
      'full_name': 'Ato Dawit Mekonnen',
      'username': 'cs.head',
      'email': 'cs.head@harambee.edu.et',
      'password': 'Harambee@2026',
      'role': 'department_head',
      'department_id': 'dept-cs',
      'is_active': 1,
    });
    await db.insert('local_users', {
      'id': 'usr-lec-1',
      'full_name': 'Dr. Samuel Girma',
      'username': 'samuel.girma',
      'email': 'samuel@harambee.edu.et',
      'password': 'Harambee@2026',
      'role': 'lecturer',
      'department_id': 'dept-cs',
      'is_active': 1,
    });
    await db.insert('local_users', {
      'id': 'usr-stu-1',
      'full_name': 'Abebe Bikila',
      'username': 'abebe.b',
      'email': 'abebe@student.harambee.edu.et',
      'password': 'Harambee@2026',
      'role': 'student',
      'department_id': 'dept-cs',
      'student_group_id': 'grp-cs-y3a',
      'student_code': 'HU/CS/2026/001',
      'is_active': 1,
    });

    await db.insert('timetable_entries', {
      'id': 'tt-1',
      'department_id': 'dept-cs',
      'course_code': 'CS301',
      'course_title': 'Operating Systems',
      'lecturer_name': 'Dr. Samuel Girma',
      'room_number': 'Block A - 204',
      'day_of_week': 'Monday',
      'start_time': '08:30',
      'end_time': '10:30',
      'group_name': 'CS Year 3 - Sec A',
      'is_cancelled': 0,
    });
    await db.insert('timetable_entries', {
      'id': 'tt-2',
      'department_id': 'dept-cs',
      'course_code': 'CS304',
      'course_title': 'Database Management Systems',
      'lecturer_name': 'Dr. Samuel Girma',
      'room_number': 'Lab B - 102',
      'day_of_week': 'Wednesday',
      'start_time': '10:30',
      'end_time': '12:30',
      'group_name': 'CS Year 3 - Sec A',
      'is_cancelled': 0,
    });

    await db.insert('examinations', {
      'id': 'ex-1',
      'department_id': 'dept-cs',
      'course_code': 'CS301',
      'course_title': 'Operating Systems Final Exam',
      'room_number': 'Main Hall 1',
      'exam_date': '2026-06-18',
      'start_time': '09:00',
      'end_time': '11:30',
      'status': 'published',
    });
  }

  Future<Map<String, dynamic>?> authenticateLocalUser(String identifier, String password) async {
    final db = await database;
    final clean = identifier.trim().toLowerCase();
    final rows = await db.query(
      'local_users',
      where: '(LOWER(username) = ? OR LOWER(email) = ?) AND password = ? AND is_active = 1',
      whereArgs: [clean, clean, password],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final user = rows.first;
    await saveActiveSession({
      'user_id': user['id'],
      'full_name': user['full_name'],
      'email': user['email'],
      'username': user['username'],
      'role': user['role'],
      'department_id': user['department_id'],
      'student_group_id': user['student_group_id'],
      'student_code': user['student_code'],
      'source': 'sqlite',
    });
    return user;
  }

  Future<Map<String, dynamic>> registerLocalStudent({
    required String departmentId,
    required String studentGroupId,
    required String fullName,
    required String studentCode,
    required String username,
    required String email,
    required String password,
  }) async {
    final db = await database;
    final existing = await db.query(
      'local_users',
      where: 'LOWER(username) = ? OR LOWER(email) = ?',
      whereArgs: [username.trim().toLowerCase(), email.trim().toLowerCase()],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      throw Exception('Username or email is already registered on this device.');
    }

    final userId = 'usr-stu-${DateTime.now().millisecondsSinceEpoch}';
    final userRow = {
      'id': userId,
      'full_name': fullName.trim(),
      'username': username.trim(),
      'email': email.trim(),
      'password': password,
      'role': 'student',
      'department_id': departmentId,
      'student_group_id': studentGroupId,
      'student_code': studentCode.trim(),
      'is_active': 1,
    };

    await db.transaction((txn) async {
      await txn.insert('local_users', userRow);
      await txn.rawUpdate(
        'UPDATE departments SET student_count = student_count + 1, updated_at = ? WHERE id = ?',
        [DateTime.now().toIso8601String(), departmentId],
      );
      await txn.rawUpdate(
        'UPDATE student_groups SET student_count = student_count + 1 WHERE id = ?',
        [studentGroupId],
      );
    });

    await saveActiveSession({
      'user_id': userId,
      'full_name': fullName.trim(),
      'email': email.trim(),
      'username': username.trim(),
      'role': 'student',
      'department_id': departmentId,
      'student_group_id': studentGroupId,
      'student_code': studentCode.trim(),
      'source': 'sqlite',
    });
    return userRow;
  }

  Future<void> saveActiveSession(Map<String, dynamic> session) async {
    final db = await database;
    await db.insert(
      'app_session',
      {
        'id': 1,
        'user_id': session['user_id'],
        'full_name': session['full_name'],
        'email': session['email'],
        'username': session['username'],
        'role': session['role'],
        'department_id': session['department_id'],
        'student_group_id': session['student_group_id'],
        'student_code': session['student_code'],
        'source': session['source'] ?? 'sqlite',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> getActiveSession() async {
    final db = await database;
    final rows = await db.query('app_session', where: 'id = 1', limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> clearActiveSession() async {
    final db = await database;
    await db.delete('app_session', where: 'id = 1');
  }

  Future<List<Map<String, dynamic>>> getDepartments() async {
    final db = await database;
    return db.query('departments', orderBy: 'name ASC');
  }

  Future<List<Map<String, dynamic>>> getStudentGroups([String? departmentId]) async {
    final db = await database;
    if (departmentId == null) {
      return db.query('student_groups', orderBy: 'year_level ASC, name ASC');
    }
    return db.query(
      'student_groups',
      where: 'department_id = ?',
      whereArgs: [departmentId],
      orderBy: 'year_level ASC, name ASC',
    );
  }

  Future<void> updateDepartmentStudentCount(String departmentId, int count) async {
    final db = await database;
    await db.update(
      'departments',
      {'student_count': count, 'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [departmentId],
    );
  }

  Future<void> cacheDashboardPayload(String cacheKey, Map<String, dynamic> data) async {
    final db = await database;
    await db.insert(
      'dashboard_cache',
      {
        'cache_key': cacheKey,
        'payload_json': jsonEncode(data),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> getCachedDashboardPayload(String cacheKey) async {
    final db = await database;
    final rows = await db.query(
      'dashboard_cache',
      where: 'cache_key = ?',
      whereArgs: [cacheKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Map<String, dynamic>.from(jsonDecode(rows.first['payload_json'] as String) as Map);
  }

  Future<void> enqueueSync(String endpoint, String method, Map<String, dynamic> payload) async {
    final db = await database;
    await db.insert('sync_queue', {
      'endpoint': endpoint,
      'method': method,
      'payload_json': jsonEncode(payload),
      'created_at': DateTime.now().toIso8601String(),
      'synced': 0,
    });
  }

  Future<Map<String, dynamic>> buildOfflineDepartmentSummary(String departmentId) async {
    final db = await database;
    final deptRows = await db.query('departments', where: 'id = ?', whereArgs: [departmentId], limit: 1);
    final groups = await getStudentGroups(departmentId);
    final stuUsers = await db.query(
      'local_users',
      where: 'department_id = ? AND role = ?',
      whereArgs: [departmentId, 'student'],
    );
    final deptCount = deptRows.isNotEmpty ? (deptRows.first['student_count'] as int? ?? 0) : 0;
    final totalGroupStudents = groups.fold<int>(0, (sum, g) => sum + ((g['student_count'] as int?) ?? 0));
    return {
      'department_student_count': deptCount,
      'total_group_students': totalGroupStudents,
      'registered_student_accounts': stuUsers.length,
      'student_groups': groups,
      'by_year': <Map<String, dynamic>>[],
    };
  }

  Future<Map<String, dynamic>> buildOfflineStudentDashboard(Map<String, dynamic> session) async {
    final db = await database;
    final deptId = (session['department_id'] as String?) ?? 'dept-cs';
    final depts = await db.query('departments', where: 'id = ?', whereArgs: [deptId], limit: 1);
    final tts = await db.query('timetable_entries', where: 'department_id = ?', whereArgs: [deptId]);
    final exs = await db.query('examinations', where: 'department_id = ?', whereArgs: [deptId]);
    final lecs = await db.query('local_users', where: 'department_id = ? AND role = ?', whereArgs: [deptId, 'lecturer']);

    return {
      'student': {
        'full_name': session['full_name'] ?? 'Harambee Student',
        'student_code': session['student_code'] ?? 'HU/2026/001',
        'program': 'BSc Regular',
        'year_level': 3,
        'section': 'Sec A',
        'language_preference': 'en',
      },
      'department': depts.isNotEmpty ? depts.first : {'name': 'Computer Science'},
      'lecturers': lecs,
      'courses': [
        {'id': 'crs-1', 'code': 'CS301', 'title': 'Operating Systems', 'year_level': 3, 'credit_hours': 4},
        {'id': 'crs-2', 'code': 'CS304', 'title': 'Database Management Systems', 'year_level': 3, 'credit_hours': 4},
      ],
      'timetable': tts
          .map((t) => {
                'id': t['id'],
                'day_of_week': t['day_of_week'],
                'start_time': t['start_time'],
                'end_time': t['end_time'],
                'is_cancelled': (t['is_cancelled'] as int? ?? 0) == 1,
                'courses': {'code': t['course_code'], 'title': t['course_title']},
                'classrooms': {'room_number': t['room_number']},
                'lecturers': {'full_name': t['lecturer_name']},
              })
          .toList(),
      'examinations': exs
          .map((e) => {
                'id': e['id'],
                'exam_date': e['exam_date'],
                'start_time': e['start_time'],
                'end_time': e['end_time'],
                'status': e['status'],
                'courses': {'code': e['course_code'], 'title': e['course_title']},
                'classrooms': {'room_number': e['room_number']},
              })
          .toList(),
      'materials': [
        {'title': 'Operating Systems Lecture Notes (Offline SQLite)', 'file_type': 'PDF', 'storage_path': 'local_sqlite'},
      ],
      'assignments': [
        {'title': 'SQLite & Relational Indexing Lab', 'due_date': '2026-06-25', 'total_points': 20},
      ],
      'notifications': [
        {'id': 'not-1', 'title': 'Local SQLite Storage Active', 'message': 'Schedules and exam rooms are saved locally on this device.'},
      ],
      'reports': <Map<String, dynamic>>[],
    };
  }

  Future<Map<String, dynamic>> buildOfflineLecturerDashboard(Map<String, dynamic> session) async {
    final db = await database;
    final deptId = (session['department_id'] as String?) ?? 'dept-cs';
    final tts = await db.query('timetable_entries', where: 'department_id = ?', whereArgs: [deptId]);
    return {
      'courses': [
        {'id': 'crs-1', 'code': 'CS301', 'title': 'Operating Systems', 'year_level': 3, 'credit_hours': 4},
        {'id': 'crs-2', 'code': 'CS304', 'title': 'Database Management Systems', 'year_level': 3, 'credit_hours': 4},
      ],
      'timetable': tts
          .map((t) => {
                'id': t['id'],
                'day_of_week': t['day_of_week'],
                'start_time': t['start_time'],
                'end_time': t['end_time'],
                'course_id': t['course_code'],
                'classroom_id': t['room_number'],
              })
          .toList(),
      'materials': [
        {'title': 'CS301 Syllabus & Lab Guide', 'file_type': 'PDF'},
      ],
      'assignments': [
        {'title': 'Midterm SQLite Lab', 'due_date': '2026-06-25'},
      ],
      'notifications': [
        {'id': 'n-1', 'title': 'Offline SQLite Cache Ready', 'message': 'Timetable synced to local Android/iOS SQLite database.'},
      ],
      'change_requests': <Map<String, dynamic>>[],
    };
  }
}
