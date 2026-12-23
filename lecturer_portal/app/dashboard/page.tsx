'use client';

import React, { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import {
  Bell,
  BookOpen,
  Calendar,
  CalendarClock,
  ClipboardList,
  FolderKanban,
  LayoutDashboard,
  LogOut,
  Send,
  Settings,
  User,
  Users,
} from 'lucide-react';
import { Button, Card } from '../../components/ui/primitives';
import { fetchLecturerDashboard } from '../../lib/api';

const SIDEBAR_ITEMS = [
  { id: 'dashboard', label: 'Dashboard', icon: LayoutDashboard },
  { id: 'timetable', label: 'My Timetable', icon: Calendar },
  { id: 'courses', label: 'My Courses', icon: BookOpen },
  { id: 'groups', label: 'Student Groups', icon: Users },
  { id: 'materials', label: 'Course Materials', icon: FolderKanban },
  { id: 'assignments', label: 'Assignments', icon: ClipboardList },
  { id: 'announcements', label: 'Student Notifications', icon: Send },
  { id: 'changes', label: 'Timetable Change Requests', icon: CalendarClock },
  { id: 'notifications', label: 'Notifications', icon: Bell },
  { id: 'profile', label: 'Profile', icon: User },
  { id: 'settings', label: 'Settings', icon: Settings },
] as const;

export default function LecturerDashboardPage() {
  const router = useRouter();
  const [data, setData] = useState<any>(null);
  const [section, setSection] = useState<string>('dashboard');

  useEffect(() => {
    const token = window.sessionStorage.getItem('hu_lecturer_jwt');
    if (!token) {
      router.replace('/login');
      return;
    }
    fetchLecturerDashboard(token)
      .then(setData)
      .catch(() => {
        window.sessionStorage.removeItem('hu_lecturer_jwt');
        router.replace('/login');
      });
  }, [router]);

  if (!data) {
    return (
      <div className="flex min-h-screen items-center justify-center text-sm text-slate-600">
        Verifying lecturer session...
      </div>
    );
  }

  return (
    <div className="flex min-h-screen bg-[var(--background)]">
      <aside className="flex w-64 flex-col bg-[#0A2472] p-4 text-white">
        <p className="text-xs font-bold uppercase tracking-widest text-[#F5C400]">
          Harambee University
        </p>
        <p className="mt-1 text-sm font-bold">Lecturer Portal</p>
        <nav className="mt-6 flex-1 space-y-1">
          {SIDEBAR_ITEMS.map((item) => {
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
        <Button
          variant="gold"
          onClick={() => {
            window.sessionStorage.removeItem('hu_lecturer_jwt');
            router.replace('/login');
          }}
        >
          <LogOut className="h-4 w-4" />
          Logout
        </Button>
      </aside>

      <main className="flex-1 p-6 space-y-6">
        <Card className="p-6">
          <h1 className="text-xl font-bold">Welcome, {data.lecturer.full_name}</h1>
          <p className="mt-1 text-xs text-slate-500">
            Assigned Courses: {data.courses.length} · Scheduled Classes: {data.timetable.length} · Assignments: {data.assignments.length}
          </p>
        </Card>
      </main>
    </div>
  );
}
