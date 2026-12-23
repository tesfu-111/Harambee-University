const API_BASE = process.env.NEXT_PUBLIC_API_BASE_URL ?? 'http://localhost:8000';

export interface StudentLoginResponse {
  access_token: string;
  token_type: string;
  user: {
    id: string;
    full_name: string;
    username: string;
    email: string;
    role: 'student';
    department_id: string;
  };
}

export async function loginStudent(usernameOrEmail: string, password: string): Promise<StudentLoginResponse> {
  const res = await fetch(`${API_BASE}/api/v1/student/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username_or_email: usernameOrEmail, password }),
  });
  if (!res.ok) {
    const err = await res.json().catch(() => ({}));
    throw new Error(err.detail ?? 'Authentication failed.');
  }
  return res.json();
}

export async function fetchEnrollmentOptions(): Promise<{
  departments: { id: string; name: string; code: string }[];
  student_groups: { id: string; department_id: string; name: string; year_level: number; section: string }[];
}> {
  const res = await fetch(`${API_BASE}/api/v1/public/enrollment-options`);
  if (!res.ok) throw new Error('Unable to load departments and groups.');
  return res.json();
}

export async function registerStudentSelf(payload: {
  department_id: string;
  student_group_id: string;
  full_name: string;
  student_code: string;
  username: string;
  email: string;
  password: string;
}): Promise<StudentLoginResponse> {
  const res = await fetch(`${API_BASE}/api/v1/student/register`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  if (!res.ok) {
    const err = await res.json().catch(() => ({}));
    throw new Error(err.detail ?? 'Registration failed.');
  }
  return res.json();
}

export async function fetchStudentDashboard(token: string) {
  const res = await fetch(`${API_BASE}/api/v1/student/dashboard`, {
    headers: { Authorization: `Bearer ${token}` },
    cache: 'no-store',
  });
  if (!res.ok) throw new Error('Unauthorized student session.');
  return res.json();
}

export async function submitConfidentialReport(
  token: string,
  payload: {
    lecturer_id: string;
    course_id: string;
    category: string;
    description: string;
    submitted_date: string;
  }
) {
  const res = await fetch(`${API_BASE}/api/v1/student/reports`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  if (!res.ok) {
    const err = await res.json().catch(() => ({}));
    throw new Error(err.detail ?? 'Failed to submit confidential report.');
  }
  return res.json();
}
