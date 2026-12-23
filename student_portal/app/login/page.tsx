'use client';

import React, { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { Eye, EyeOff, Lock, Mail, ShieldCheck } from 'lucide-react';
import { fetchEnrollmentOptions, loginStudent, registerStudentSelf } from '../../lib/api';

export default function StudentLoginPage() {
  const router = useRouter();
  const [mode, setMode] = useState<'login' | 'register'>('login');
  const [identifier, setIdentifier] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [rememberMe, setRememberMe] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const [departments, setDepartments] = useState<{ id: string; name: string; code: string }[]>([]);
  const [groups, setGroups] = useState<{ id: string; department_id: string; name: string }[]>([]);
  const [regDeptId, setRegDeptId] = useState('');
  const [regGroupId, setRegGroupId] = useState('');
  const [regName, setRegName] = useState('');
  const [regCode, setRegCode] = useState('');
  const [regUsername, setRegUsername] = useState('');
  const [regEmail, setRegEmail] = useState('');
  const [regPassword, setRegPassword] = useState('');

  useEffect(() => {
    const saved = window.localStorage.getItem('hu_student_identifier');
    if (saved) {
      setIdentifier(saved);
      setRememberMe(true);
    }
  }, []);

  useEffect(() => {
    if (mode === 'register' && departments.length === 0) {
      fetchEnrollmentOptions()
        .then((data) => {
          setDepartments(data.departments);
          setGroups(data.student_groups);
          if (data.departments.length > 0) {
            const firstDept = data.departments[0].id;
            setRegDeptId(firstDept);
            const firstGrp = data.student_groups.find((g) => g.department_id === firstDept);
            setRegGroupId(firstGrp?.id ?? '');
          }
        })
        .catch(() => {});
    }
  }, [mode, departments.length]);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setLoading(true);
    try {
      const session = await loginStudent(identifier, password);
      window.sessionStorage.setItem('hu_student_jwt', session.access_token);
      if (rememberMe) {
        window.localStorage.setItem('hu_student_identifier', identifier.trim());
      } else {
        window.localStorage.removeItem('hu_student_identifier');
      }
      router.replace('/dashboard');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to sign in.');
    } finally {
      setLoading(false);
    }
  };

  const handleRegister = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setLoading(true);
    try {
      const session = await registerStudentSelf({
        department_id: regDeptId,
        student_group_id: regGroupId,
        full_name: regName,
        student_code: regCode,
        username: regUsername,
        email: regEmail,
        password: regPassword,
      });
      window.sessionStorage.setItem('hu_student_jwt', session.access_token);
      window.localStorage.setItem('hu_student_identifier', regUsername.trim());
      router.replace('/dashboard');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to register.');
    } finally {
      setLoading(false);
    }
  };

  const filteredGroups = groups.filter((g) => g.department_id === regDeptId);

  return (
    <main className="flex min-h-screen items-center justify-center bg-[#0A2472] p-4">
      <div className="w-full max-w-md rounded-2xl border border-slate-200 bg-white p-8 shadow-xl">
        <div className="text-center">
          <p className="text-xs font-bold uppercase tracking-[0.2em] text-[#F5C400]">
            Harambee University
          </p>
          <h1 className="mt-2 text-2xl font-bold text-slate-900">Student Portal</h1>
          <p className="mt-1 text-xs text-slate-500">
            Sign in or create your own Student Portal account for your department.
          </p>
        </div>

        <div className="mt-5 grid grid-cols-2 gap-1 rounded-xl bg-slate-100 p-1">
          <button
            type="button"
            onClick={() => { setMode('login'); setError(null); }}
            className={`min-h-[36px] rounded-lg text-xs font-semibold ${mode === 'login' ? 'bg-white text-slate-900 shadow-xs' : 'text-slate-600'}`}
          >
            Sign In
          </button>
          <button
            type="button"
            onClick={() => { setMode('register'); setError(null); }}
            className={`min-h-[36px] rounded-lg text-xs font-semibold ${mode === 'register' ? 'bg-white text-[#0A2472] shadow-xs' : 'text-slate-600'}`}
          >
            Create Account
          </button>
        </div>

        {error && (
          <div className="mt-4 rounded-xl border border-rose-200 bg-rose-50 px-3.5 py-2.5 text-xs text-rose-900">
            {error}
          </div>
        )}

        {mode === 'login' ? (
        <form onSubmit={handleSubmit} className="mt-6 space-y-4">
          <div>
            <label className="block text-xs font-semibold text-slate-700">Username or Email</label>
            <div className="relative mt-1">
              <Mail className="pointer-events-none absolute top-3 left-3 h-4 w-4 text-slate-400" />
              <input
                required
                value={identifier}
                onChange={(e) => setIdentifier(e.target.value)}
                placeholder="sara.m or student@harambee.edu.et"
                className="h-10 w-full rounded-xl border border-slate-200 pl-9 pr-3 text-sm outline-none focus:border-[#0A2472]"
              />
            </div>
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-700">Password</label>
            <div className="relative mt-1">
              <Lock className="pointer-events-none absolute top-3 left-3 h-4 w-4 text-slate-400" />
              <input
                type={showPassword ? 'text' : 'password'}
                required
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="Enter password"
                className="h-10 w-full rounded-xl border border-slate-200 pl-9 pr-10 text-sm outline-none focus:border-[#0A2472]"
              />
              <button
                type="button"
                onClick={() => setShowPassword((s) => !s)}
                className="absolute top-2.5 right-3 text-slate-500"
                aria-label="Toggle password visibility"
              >
                {showPassword ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
              </button>
            </div>
          </div>

          <div className="flex items-center justify-between text-xs">
            <label className="flex items-center gap-2 text-slate-600">
              <input
                type="checkbox"
                checked={rememberMe}
                onChange={(e) => setRememberMe(e.target.checked)}
                className="h-4 w-4 accent-[#0A2472]"
              />
              Remember Me
            </label>
            <span className="font-semibold text-[#0A2472]">Forgot Password? Contact Dept</span>
          </div>

          <button
            type="submit"
            disabled={loading}
            className="min-h-[42px] w-full rounded-xl bg-[#0A2472] text-sm font-semibold text-white hover:bg-[#071A54] disabled:opacity-50"
          >
            {loading ? 'Signing in...' : 'Login'}
          </button>
        </form>
        ) : (
        <form onSubmit={handleRegister} className="mt-5 space-y-3">
          <select
            value={regDeptId}
            onChange={(e) => {
              const id = e.target.value;
              setRegDeptId(id);
              const grp = groups.find((g) => g.department_id === id);
              setRegGroupId(grp?.id ?? '');
            }}
            className="h-10 w-full rounded-xl border border-slate-200 px-3 text-xs font-medium outline-none focus:border-[#0A2472]"
          >
            {departments.map((d) => (
              <option key={d.id} value={d.id}>{d.name} ({d.code})</option>
            ))}
          </select>
          <select
            value={regGroupId}
            onChange={(e) => setRegGroupId(e.target.value)}
            className="h-10 w-full rounded-xl border border-slate-200 px-3 text-xs font-medium outline-none focus:border-[#0A2472]"
          >
            {filteredGroups.map((g) => (
              <option key={g.id} value={g.id}>{g.name}</option>
            ))}
          </select>
          <input required value={regName} onChange={(e) => setRegName(e.target.value)} placeholder="Full Name" className="h-10 w-full rounded-xl border border-slate-200 px-3 text-sm" />
          <div className="grid grid-cols-2 gap-2">
            <input required value={regCode} onChange={(e) => setRegCode(e.target.value)} placeholder="Student ID" className="h-10 rounded-xl border border-slate-200 px-3 text-xs font-mono" />
            <input required value={regUsername} onChange={(e) => setRegUsername(e.target.value)} placeholder="Username" className="h-10 rounded-xl border border-slate-200 px-3 text-xs font-mono" />
          </div>
          <input required type="email" value={regEmail} onChange={(e) => setRegEmail(e.target.value)} placeholder="Student Email" className="h-10 w-full rounded-xl border border-slate-200 px-3 text-sm" />
          <input required type="password" minLength={8} value={regPassword} onChange={(e) => setRegPassword(e.target.value)} placeholder="Password (min 8 chars)" className="h-10 w-full rounded-xl border border-slate-200 px-3 text-sm" />
          <button
            type="submit"
            disabled={loading || !regGroupId}
            className="min-h-[42px] w-full rounded-xl bg-[#0A2472] text-sm font-semibold text-white hover:bg-[#071A54] disabled:opacity-50"
          >
            {loading ? 'Creating Account...' : 'Create Student Account'}
          </button>
        </form>
        )}

        <div className="mt-6 flex items-center gap-2 border-t border-slate-100 pt-4 text-[11px] text-slate-500">
          <ShieldCheck className="h-4 w-4 text-[#0A2472]" />
          <span>Protected by Supabase Auth &amp; FastAPI RBAC</span>
        </div>
      </div>
    </main>
  );
}
