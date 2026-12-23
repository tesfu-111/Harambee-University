import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/login_screen.dart';
import '../../features/department_head/class_scheduling_screen.dart';
import '../../features/department_head/dynamic_department_dashboard.dart';
import '../../features/department_head/examination_management_screen.dart';
import '../../features/lecturer/lecturer_dashboard_screen.dart';
import '../../features/student/student_dashboard_screen.dart';
import '../../features/super_admin/classroom_registry_screen.dart';
import '../../features/super_admin/department_management_screen.dart';
import '../providers/auth_provider.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final sessionAsync = ref.watch(authSessionProvider);

  return GoRouter(
    initialLocation: '/login',
    redirect: (context, state) {
      final session = sessionAsync.valueOrNull;
      if (session == null || !session.isActive) {
        return state.matchedLocation == '/login' ? null : '/login';
      }

      if (session.role == 'super_admin') {
        if (state.matchedLocation == '/login' || state.matchedLocation.startsWith('/lecturer') || state.matchedLocation.startsWith('/student')) {
          return '/super-admin/departments';
        }
        return null;
      }

      if (session.role == 'department_head' && session.departmentId != null) {
        final allowedPrefix = '/department/${session.departmentId}';
        if (!state.matchedLocation.startsWith(allowedPrefix)) {
          return allowedPrefix;
        }
        return null;
      }

      if (session.role == 'lecturer') {
        if (!state.matchedLocation.startsWith('/lecturer')) {
          return '/lecturer';
        }
        return null;
      }

      if (session.role == 'student') {
        if (!state.matchedLocation.startsWith('/student')) {
          return '/student';
        }
        return null;
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const HarambeeLoginScreen(),
      ),
      GoRoute(
        path: '/super-admin/departments',
        builder: (context, state) => const DepartmentManagementScreen(),
      ),
      GoRoute(
        path: '/super-admin/classrooms',
        builder: (context, state) => const ClassroomRegistryScreen(),
      ),
      GoRoute(
        path: '/department/:departmentId',
        builder: (context, state) => DynamicDepartmentDashboard(
          departmentId: state.pathParameters['departmentId']!,
        ),
      ),
      GoRoute(
        path: '/department/:departmentId/classes',
        builder: (context, state) => ClassSchedulingScreen(
          departmentId: state.pathParameters['departmentId']!,
        ),
      ),
      GoRoute(
        path: '/department/:departmentId/exams',
        builder: (context, state) => ExaminationManagementScreen(
          departmentId: state.pathParameters['departmentId']!,
        ),
      ),
      GoRoute(
        path: '/lecturer',
        builder: (context, state) => const LecturerDashboardScreen(),
      ),
      GoRoute(
        path: '/student',
        builder: (context, state) => const StudentDashboardScreen(),
      ),
    ],
  );
});
