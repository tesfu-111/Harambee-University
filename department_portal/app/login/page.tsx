'use client';

import React, { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { Building2, Eye, EyeOff, Lock, Mail } from 'lucide-react';

const API_BASE = process.env.NEXT_PUBLIC_API_BASE_URL ?? 'http://localhost:8000';

export default function DepartmentLoginPage() {
  const router = useRouter();
  const [identifier, setIdentifier] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [rememberMe, setRememberMe] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    const saved = window.localStorage.getItem('hu_department_identifier');
    if (saved) {
      setIdentifier(saved);
      setRememberMe(true);
    }
  }, []);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    if (!identifier.trim() || !password) {
      setError('Enter your Department Head email or username and password.');
      return;
    }
    setLoading(true);
    try {
      const res = await fetch(`${API_BASE}/api/v1/auth/login`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ username_or_email: identifier.trim(), password }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        throw new Error(data.detail ?? 'Invalid Department Head credentials.');
      }
      if (data.user?.role !== 'department_head') {
        throw new Error('Access denied: only Department Head accounts may sign in here.');
      }
      window.sessionStorage.setItem('hu_dept_jwt', data.access_token);
      if (rememberMe) {
        window.localStorage.setItem('hu_department_identifier', identifier.trim());
      } else {
        window.localStorage.removeItem('hu_department_identifier');
      }
      router.replace('/department');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to sign in.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="flex min-h-screen items-center justify-center bg-slate-50 p-6">
      <div className="grid w-full max-w-4xl overflow-hidden rounded-3xl border border-[#0A2472]/15 bg-white shadow-sm lg:grid-cols-2">
        <div className="flex flex-col justify-between bg-[#0A2472] p-10 text-white">
          <div>
            <p className="text-xs font-semibold tracking-wider text-[#F5C400] uppercase">
              Harambee University
            </p>
            <h1 className="mt-2 text-2xl font-bold">Department Administration Portal</h1>
            <p className="mt-3 text-sm text-blue-100/90">
              Sign in to manage your department student counts, Year 1–5 groups, lecturers, courses,
              and conflict-free schedules.
            </p>
          </div>
          <div className="mt-8 rounded-2xl border border-white/15 bg-white/10 p-4 text-xs text-blue-100">
            <div className="flex items-center gap-2 font-semibold text-[#F5C400]">
              <Building2 className="h-4 w-4" />
              Isolated Department Scope
            </div>
            <p className="mt-1">
              Each Department Head can directly update student enrollment counts for their own department.
            </p>
          </div>
        </div>

        <form onSubmit={handleSubmit} className="space-y-5 p-10">
          <div>
            <h2 className="text-xl font-bold text-slate-900">Department Sign In</h2>
            <p className="mt-1 text-xs text-slate-500">
              Sign in with your Department Head email or username.
            </p>
          </div>

          {error && (
            <div className="rounded-xl border border-rose-200 bg-rose-50 px-3 py-2 text-xs text-rose-700">
              {error}
            </div>
          )}

          <div>
            <label className="mb-1.5 block text-xs font-semibold text-slate-700">
              Department Head Email or Username
            </label>
            <div className="relative">
              <Mail className="pointer-events-none absolute top-1/2 left-3 h-4 w-4 -translate-y-1/2 text-slate-400" />
              <input
                type="text"
                value={identifier}
                onChange={(e) => setIdentifier(e.target.value)}
                placeholder="cs.head@harambee.edu.et"
                className="w-full rounded-xl border border-slate-200 py-2.5 pr-3 pl-9 text-sm text-slate-900 outline-none focus:border-[#0A2472]"
              />
            </div>
          </div>

          <div>
            <label className="mb-1.5 block text-xs font-semibold text-slate-700">
              Password
            </label>
            <div className="relative">
              <Lock className="pointer-events-none absolute top-1/2 left-3 h-4 w-4 -translate-y-1/2 text-slate-400" />
              <input
                type={showPassword ? 'text' : 'password'}
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="Enter your password"
                className="w-full rounded-xl border border-slate-200 py-2.5 pr-10 pl-9 text-sm text-slate-900 outline-none focus:border-[#0A2472]"
              />
              <button
                type="button"
                onClick={() => setShowPassword((prev) => !prev)}
                className="absolute top-1/2 right-3 -translate-y-1/2 text-slate-400 hover:text-slate-600"
              >
                {showPassword ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
              </button>
            </div>
          </div>

          <label className="flex items-center gap-2 text-xs text-slate-600">
            <input
              type="checkbox"
              checked={rememberMe}
              onChange={(e) => setRememberMe(e.target.checked)}
              className="rounded border-slate-300"
            />
            Remember my Department Head ID
          </label>

          <button
            type="submit"
            disabled={loading}
            className="w-full rounded-xl bg-[#0A2472] py-2.5 text-sm font-semibold text-white transition hover:bg-[#081d5c] disabled:opacity-60"
          >
            {loading ? 'Signing In...' : 'Login to Department Dashboard'}
          </button>
        </form>
      </div>
    </div>
  );
}
