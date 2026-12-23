import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/env.dart';
import '../storage/local_sqlite_db.dart';

class UserSession {
  const UserSession({
    required this.userId,
    required this.fullName,
    required this.email,
    this.username,
    required this.role,
    this.departmentId,
    this.studentGroupId,
    this.studentCode,
    required this.isActive,
    this.isLocalSqlite = false,
  });

  final String userId;
  final String fullName;
  final String email;
  final String? username;
  final String role;
  final String? departmentId;
  final String? studentGroupId;
  final String? studentCode;
  final bool isActive;
  final bool isLocalSqlite;
}

final authSessionProvider = FutureProvider<UserSession?>((ref) async {
  // 1. Try cloud Supabase session if configured
  if (AppEnv.supabaseUrl.isNotEmpty && AppEnv.supabaseAnonKey.isNotEmpty) {
    try {
      final client = Supabase.instance.client;
      final user = client.auth.currentUser;
      if (user != null) {
        final profile = await client
            .from('profiles')
            .select('id, full_name, email, username, role, department_id, is_active')
            .eq('id', user.id)
            .single();

        final session = UserSession(
          userId: profile['id'] as String,
          fullName: profile['full_name'] as String? ?? 'University User',
          email: profile['email'] as String? ?? user.email ?? '',
          username: profile['username'] as String?,
          role: profile['role'] as String,
          departmentId: profile['department_id'] as String?,
          isActive: profile['is_active'] as bool? ?? false,
          isLocalSqlite: false,
        );
        await LocalSqliteDb.instance.saveActiveSession({
          'user_id': session.userId,
          'full_name': session.fullName,
          'email': session.email,
          'username': session.username,
          'role': session.role,
          'department_id': session.departmentId,
          'source': 'supabase',
        });
        return session;
      }
    } catch (_) {
      // Fall back to Local SQLite active session when offline
    }
  }

  // 2. Load persisted Local SQLite session (Android & iOS offline mode)
  final local = await LocalSqliteDb.instance.getActiveSession();
  if (local == null) return null;
  return UserSession(
    userId: local['user_id'] as String,
    fullName: local['full_name'] as String? ?? 'University User',
    email: local['email'] as String? ?? '',
    username: local['username'] as String?,
    role: local['role'] as String,
    departmentId: local['department_id'] as String?,
    studentGroupId: local['student_group_id'] as String?,
    studentCode: local['student_code'] as String?,
    isActive: true,
    isLocalSqlite: true,
  );
});

Future<void> signOutActiveUser(WidgetRef ref) async {
  if (AppEnv.supabaseUrl.isNotEmpty && AppEnv.supabaseAnonKey.isNotEmpty) {
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (_) {
      // Ignore network errors on sign out
    }
  }
  await LocalSqliteDb.instance.clearActiveSession();
  ref.invalidate(authSessionProvider);
}
