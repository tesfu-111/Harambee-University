'use client';

import React, { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import {
  Bell,
  BookOpen,
  Calendar,
  ClipboardList,
  FileWarning,
  FolderKanban,
  GraduationCap,
  LayoutDashboard,
  LogOut,
  Megaphone,
  MessageSquareWarning,
  Settings,
  User,
} from 'lucide-react';
import { fetchStudentDashboard } from '../../lib/api';

const STUDENT_SIDEBAR_ITEMS = [
  { id: 'dashboard', label: 'Dashboard', icon: LayoutDashboard },
  { id: 'timetable', label: 'My Timetable', icon: Calendar },
  { id: 'courses', label: 'My Courses', icon: BookOpen },
  { id: 'materials', label: 'Course Materials', icon: FolderKanban },
  { id: 'assignments', label: 'Assignments', icon: ClipboardList },
  { id: 'exams', label: 'Examination Schedule', icon: GraduationCap },
  { id: 'announcements', label: 'Announcements', icon: Megaphone },
  { id: 'notifications', label: 'Notifications', icon: Bell },
  { id: 'report_lecturer', label: 'Report a Lecturer', icon: MessageSquareWarning },
  { id: 'my_reports', label: 'My Reports', icon: FileWarning },
  { id: 'profile', label: 'My Profile', icon: User },
  { id: 'settings', label: 'Settings', icon: Settings },
] as const;

export default function StudentDashboardPage() {
  const router = useRouter();
  const [data, setData] = useState<any>(null);
  const [section, setSection] = useState<string>('dashboard');

  useEffect(() => {
    const token = window.sessionStorage.getItem('hu_student_jwt');
    if (!token) {
      router.replace('/login');
      return;
    }
    fetchStudentDashboard(token)
      .then(setData)
      .catch(() => {
        window.sessionStorage.removeItem('hu_student_jwt');
        router.replace('/login');
      });
  }, [router]);

  if (!data) {
    return (
      <div className="flex min-h-screen items-center justify-center text-sm text-slate-600">
        Verifying student session...
      </div>
    );
  }

  return (
    <div className="flex min-h-screen bg-[#f8fafc]">
      <aside className="flex w-64 flex-col bg-[#0A2472] p-4 text-white">
        <p className="text-xs font-bold uppercase tracking-widest text-[#F5C400]">
          Harambee University
        </p>
        <p className="mt-1 text-sm font-bold">Student Portal</p>
        <nav className="mt-6 flex-1 space-y-1">
          {STUDENT_SIDEBAR_ITEMS.map((item) => {
            const Icon = item.icon;
            return (
              <button
                key={item.id}
                onClick={() => setSection(item.id)}
                className={`flex w-full items-center gap-2.5 rounded-xl px-3 py-2 text-xs font-medium ${
                  section === item.id ? 'bg-white text-[#0A2472]' : 'text-blue-100 hover:bg-white/10'
                }`}
              >
                <Icon className="h-4 w-4" />
                <span>{item.label}</span>
              </button>
            );
          })}
        </nav>
        <button
          onClick={() => {
            window.sessionStorage.removeItem('hu_student_jwt');
            router.replace('/login');
          }}
          className="flex min-h-[40px] items-center justify-center gap-2 rounded-xl bg-[#F5C400] px-4 text-xs font-semibold text-[#05133D]"
        >
          <LogOut className="h-4 w-4" />
          Logout
        </button>
      </aside>

      <main className="flex-1 p-6 space-y-6">
        <div className="rounded-2xl border border-slate-200 bg-white p-6">
          <h1 className="text-xl font-bold text-slate-900">
            Welcome back, {data.student.full_name}
          </h1>
          <p className="mt-1 text-xs text-slate-500">
            Enrolled Courses: {data.courses.length} · Classes: {data.timetable.length} · Exams: {data.examinations.length} · Confidential Reports: {data.reports.length}
          </p>
        </div>
      </main>
    </div>
  );
}
