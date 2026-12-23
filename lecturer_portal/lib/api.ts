const API_BASE = process.env.NEXT_PUBLIC_API_BASE_URL ?? 'http://localhost:8000';

export interface LecturerLoginResponse {
  access_token: string;
  token_type: string;
  user: {
    id: string;
    full_name: string;
    username: string;
    email: string;
    role: 'lecturer';
    department_id: string;
    office_number?: string;
  };
}

export async function loginLecturer(usernameOrEmail: string, password: string): Promise<LecturerLoginResponse> {
  const res = await fetch(`${API_BASE}/api/v1/lecturer/login`, {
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

export async function fetchLecturerDashboard(token: string) {
  const res = await fetch(`${API_BASE}/api/v1/lecturer/dashboard`, {
    headers: { Authorization: `Bearer ${token}` },
    cache: 'no-store',
  });
  if (!res.ok) throw new Error('Unauthorized lecturer session.');
  return res.json();
}

export async function sendOneClickAnnouncement(
  token: string,
  payload: { course_id: string; title: string; message: string }
) {
  const res = await fetch(`${API_BASE}/api/v1/lecturer/student-notifications`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  if (!res.ok) throw new Error('Failed to send announcement.');
  return res.json();
}
