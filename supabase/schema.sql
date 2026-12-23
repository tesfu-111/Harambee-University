-- Harambee University Scheduling, Classroom Registry & Examination Schema
-- Configured departments:
--   Computer Science (CS) -> Tesfaye Kebede <cs.head@harambee.edu.et> [Office 204]
--   Information Technology (IT) -> Mekdes Alemu <it.head@harambee.edu.et> [Office 212]
--   Accounting (ACC) -> Dawit Bekele <acc.head@harambee.edu.et> [Office 108]
--   Management (MGMT) -> Hanna Girma <mgmt.head@harambee.edu.et> [Office 115]

create extension if not exists "pgcrypto";
create extension if not exists "btree_gist";

create type public.app_role as enum ('super_admin', 'department_head', 'lecturer', 'student');
create type public.room_type as enum (
  'Regular Classroom',
  'Computer Laboratory',
  'Science Laboratory',
  'Other Laboratory'
);

create table public.academic_years (
  id uuid primary key default gen_random_uuid(),
  label text not null unique,
  is_current boolean not null default false
);

create table public.semesters (
  id uuid primary key default gen_random_uuid(),
  academic_year_id uuid not null references public.academic_years(id) on delete cascade,
  name text not null,
  is_current boolean not null default false,
  unique (academic_year_id, name)
);

create table public.departments (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  code text not null unique,
  office_number text not null,
  student_count int not null default 0 check (student_count >= 0),
  head_user_id uuid unique,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  username text unique,
  email text not null unique,
  role public.app_role not null,
  department_id uuid references public.departments(id) on delete set null,
  office_number text,
  phone text,
  bio text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.departments
  add constraint fk_departments_head_user
  foreign key (head_user_id) references public.profiles(id) on delete set null;

create table public.lecturers (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete set null,
  username text unique not null,
  full_name text not null,
  email text not null unique,
  specialization text not null,
  office_number text not null,
  phone text,
  bio text,
  is_active boolean not null default true
);

create table public.student_groups (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  name text not null,
  year_level int not null check (year_level between 1 and 6),
  section text not null,
  student_count int not null check (student_count > 0),
  unique (department_id, name)
);

create table public.students (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  student_group_id uuid references public.student_groups(id) on delete set null,
  user_id uuid references public.profiles(id) on delete set null,
  student_code text not null unique,
  username text unique,
  full_name text not null,
  email text not null unique,
  program text not null default 'B.Sc. Degree Program',
  year_level int not null check (year_level between 1 and 6),
  section text not null,
  phone text,
  bio text,
  language_preference text not null default 'en' check (language_preference in ('en', 'am', 'om')),
  is_active boolean not null default true
);

create table public.courses (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  code text not null unique,
  title text not null,
  credit_hours int not null check (credit_hours > 0),
  lecturer_id uuid references public.lecturers(id) on delete set null,
  year_level int not null check (year_level between 1 and 6),
  requires_lab boolean not null default false,
  required_room_type public.room_type not null default 'Regular Classroom'
);

-- 1. University Classroom Registry (45 rooms: 35 regular + 10 laboratories)
create table public.classrooms (
  id uuid primary key default gen_random_uuid(),
  room_number text not null,
  building text not null,
  room_type public.room_type not null default 'Regular Classroom',
  custom_lab_type text,
  capacity int not null check (capacity > 0),
  facilities text[] not null default '{}',
  is_available boolean not null default true,
  created_at timestamptz not null default now(),
  unique (building, room_number)
);

-- 2. Class Scheduling with Database-Level Exclusion Constraints
create table public.timetable_entries (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  academic_year_id uuid not null references public.academic_years(id),
  semester_id uuid not null references public.semesters(id),
  course_id uuid not null references public.courses(id) on delete cascade,
  lecturer_id uuid not null references public.lecturers(id) on delete cascade,
  student_group_id uuid not null references public.student_groups(id) on delete cascade,
  classroom_id uuid not null references public.classrooms(id) on delete restrict,
  day_of_week text not null check (day_of_week in ('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday')),
  start_time time not null,
  end_time time not null,
  time_span int4range generated always as (
    int4range(
      (extract(hour from start_time)::int * 60 + extract(minute from start_time)::int),
      (extract(hour from end_time)::int * 60 + extract(minute from end_time)::int)
    )
  ) stored,
  section text not null,
  status text not null default 'draft' check (status in ('draft', 'published')),
  is_cancelled boolean not null default false,
  cancellation_reason text,
  reminder_24h_sent boolean not null default false,
  reminder_1h_sent boolean not null default false,
  check (start_time < end_time),
  exclude using gist (classroom_id with =, day_of_week with =, time_span with &&),
  exclude using gist (lecturer_id with =, day_of_week with =, time_span with &&),
  exclude using gist (student_group_id with =, day_of_week with =, time_span with &&)
);

-- 3. Examination Schedules + Supervisors + Student Groups + Versions
create table public.examination_schedules (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  academic_year_id uuid not null references public.academic_years(id),
  semester_id uuid not null references public.semesters(id),
  course_id uuid not null references public.courses(id) on delete cascade,
  classroom_id uuid not null references public.classrooms(id) on delete restrict,
  exam_date date not null,
  start_time time not null,
  end_time time not null,
  time_span int4range generated always as (
    int4range(
      (extract(hour from start_time)::int * 60 + extract(minute from start_time)::int),
      (extract(hour from end_time)::int * 60 + extract(minute from end_time)::int)
    )
  ) stored,
  requires_lab boolean not null default false,
  required_room_type public.room_type not null default 'Regular Classroom',
  status text not null default 'draft' check (status in ('draft', 'published', 'cancelled')),
  version int not null default 1,
  created_by uuid references public.profiles(id),
  updated_at timestamptz not null default now(),
  check (start_time < end_time),
  exclude using gist (classroom_id with =, exam_date with =, time_span with &&)
    where (status <> 'cancelled')
);

create table public.examination_supervisors (
  id uuid primary key default gen_random_uuid(),
  examination_id uuid not null references public.examination_schedules(id) on delete cascade,
  supervisor_id uuid not null references public.lecturers(id) on delete cascade,
  exam_date date not null,
  time_span int4range not null,
  status text not null default 'active' check (status in ('active', 'cancelled')),
  unique (examination_id, supervisor_id),
  exclude using gist (supervisor_id with =, exam_date with =, time_span with &&)
    where (status = 'active')
);

create table public.examination_student_groups (
  id uuid primary key default gen_random_uuid(),
  examination_id uuid not null references public.examination_schedules(id) on delete cascade,
  student_group_id uuid not null references public.student_groups(id) on delete cascade,
  exam_date date not null,
  time_span int4range not null,
  status text not null default 'active' check (status in ('active', 'cancelled')),
  unique (examination_id, student_group_id),
  exclude using gist (student_group_id with =, exam_date with =, time_span with &&)
    where (status = 'active')
);

create table public.examination_schedule_versions (
  id uuid primary key default gen_random_uuid(),
  examination_id uuid not null references public.examination_schedules(id) on delete cascade,
  department_id uuid not null references public.departments(id) on delete cascade,
  version int not null,
  action text not null check (action in ('created', 'edited', 'published', 'cancelled')),
  actor_id uuid references public.profiles(id),
  summary text not null,
  created_at timestamptz not null default now()
);

-- Shared University-Wide Room Availability Trigger (Class <-> Examination Protection + Advisory Tx Lock)
create or replace function public.enforce_shared_room_availability()
returns trigger
language plpgsql
as $$
declare
  v_weekday text;
  v_room record;
begin
  perform pg_advisory_xact_lock(hashtext(new.classroom_id::text));

  select * into v_room from public.classrooms where id = new.classroom_id;
  if not found or not v_room.is_available then
    raise exception 'Selected classroom is unavailable or inactive.';
  end if;

  if tg_table_name = 'timetable_entries' then
    if exists (
      select 1 from public.examination_schedules ex
      where ex.classroom_id = new.classroom_id
        and ex.status <> 'cancelled'
        and trim(to_char(ex.exam_date, 'Day')) = new.day_of_week
        and ex.time_span && new.time_span
    ) then
      raise exception 'Shared room conflict: classroom reserved for an examination.';
    end if;
  elsif tg_table_name = 'examination_schedules' and new.status <> 'cancelled' then
    v_weekday := trim(to_char(new.exam_date, 'Day'));
    if exists (
      select 1 from public.timetable_entries tt
      where tt.classroom_id = new.classroom_id
        and tt.day_of_week = v_weekday
        and tt.time_span && new.time_span
    ) then
      raise exception 'Shared room conflict: classroom booked for a regular class.';
    end if;
  end if;

  return new;
end;
$$;

create trigger trg_timetable_shared_room
  before insert or update on public.timetable_entries
  for each row execute function public.enforce_shared_room_availability();

create trigger trg_exam_shared_room
  before insert or update on public.examination_schedules
  for each row execute function public.enforce_shared_room_availability();

create table public.course_materials (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  course_id uuid not null references public.courses(id) on delete cascade,
  uploaded_by uuid not null references public.profiles(id),
  title text not null,
  description text not null default '',
  file_type text not null,
  storage_path text not null,
  is_published boolean not null default true,
  uploaded_at timestamptz not null default now()
);

create table public.assignments (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  course_id uuid not null references public.courses(id) on delete cascade,
  created_by uuid not null references public.profiles(id),
  title text not null,
  instructions text not null default '',
  attachment_path text,
  due_date date not null,
  total_points int not null check (total_points > 0),
  status text not null default 'draft' check (status in ('draft', 'published', 'closed')),
  created_at timestamptz not null default now()
);

create table public.timetable_change_requests (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  timetable_entry_id uuid not null references public.timetable_entries(id) on delete cascade,
  course_id uuid not null references public.courses(id) on delete cascade,
  lecturer_id uuid not null references public.lecturers(id) on delete cascade,
  current_schedule_summary text not null,
  requested_day text not null check (requested_day in ('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday')),
  requested_start_time time not null,
  requested_end_time time not null,
  requested_classroom_id uuid not null references public.classrooms(id),
  reason text not null,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  reviewer_note text,
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.student_reports (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  author_id uuid not null references public.profiles(id),
  category text not null,
  summary text not null,
  is_confidential boolean not null default true,
  created_at timestamptz not null default now()
);

-- Confidential Student-to-Department-Head Reports About Lecturers
-- Strictly hidden from lecturers and other students
create table public.student_academic_reports (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  lecturer_id uuid not null references public.lecturers(id) on delete cascade,
  course_id uuid not null references public.courses(id) on delete cascade,
  category text not null check (category in (
    'Class attendance issue',
    'Course delivery concern',
    'Timetable or class issue',
    'Communication concern',
    'Other academic concern'
  )),
  description text not null,
  submitted_date date not null default current_date,
  status text not null default 'Submitted' check (status in ('Submitted', 'Received', 'Under Review', 'Resolved')),
  department_response text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.student_academic_report_history (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null references public.student_academic_reports(id) on delete cascade,
  status text not null check (status in ('Submitted', 'Received', 'Under Review', 'Resolved')),
  note text not null,
  actor_role public.app_role not null,
  created_at timestamptz not null default now()
);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id) on delete cascade,
  course_id uuid references public.courses(id) on delete set null,
  target_role text not null default 'all' check (target_role in ('student', 'lecturer', 'all')),
  category text not null default 'department',
  title text not null,
  message text not null,
  channel text not null,
  recipient_summary text not null,
  created_at timestamptz not null default now()
);

create table public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references public.profiles(id),
  actor_role public.app_role not null,
  action text not null,
  target_type text not null,
  department_id uuid references public.departments(id) on delete set null,
  detail text not null,
  created_at timestamptz not null default now()
);

-- Private Supabase Storage Buckets for Course Materials & Assignments
insert into storage.buckets (id, name, public)
values
  ('private-course-materials', 'private-course-materials', false),
  ('private-assignments', 'private-assignments', false)
on conflict (id) do nothing;

-- Security Helpers & RLS
create or replace function public.current_user_role()
returns public.app_role
language sql stable security definer
as $$
  select role from public.profiles where id = auth.uid();
$$;

create or replace function public.current_user_department_id()
returns uuid
language sql stable security definer
as $$
  select department_id from public.profiles where id = auth.uid();
$$;

alter table public.departments enable row level security;
alter table public.profiles enable row level security;
alter table public.classrooms enable row level security;
alter table public.timetable_entries enable row level security;
alter table public.examination_schedules enable row level security;
alter table public.examination_supervisors enable row level security;
alter table public.examination_student_groups enable row level security;
alter table public.examination_schedule_versions enable row level security;
alter table public.course_materials enable row level security;
alter table public.assignments enable row level security;
alter table public.timetable_change_requests enable row level security;
alter table public.student_reports enable row level security;
alter table public.student_academic_reports enable row level security;
alter table public.student_academic_report_history enable row level security;
alter table public.notifications enable row level security;
alter table public.audit_logs enable row level security;

-- Classrooms: ONLY Super Admin can mutate; Department Heads & faculty can view
create policy "super_admin_manage_classrooms" on public.classrooms
  for all using (public.current_user_role() = 'super_admin')
  with check (public.current_user_role() = 'super_admin');

create policy "university_view_classrooms" on public.classrooms
  for select using (auth.uid() is not null);

-- Timetable & Examinations: Department Head manages own department_id; Lecturers have read-only view
create policy "dept_head_manage_timetable" on public.timetable_entries
  for all using (
    public.current_user_role() = 'super_admin'
    or (public.current_user_role() = 'department_head' and department_id = public.current_user_department_id())
  )
  with check (
    public.current_user_role() = 'super_admin'
    or (public.current_user_role() = 'department_head' and department_id = public.current_user_department_id())
  );

create policy "lecturer_read_own_timetable" on public.timetable_entries
  for select using (
    public.current_user_role() = 'lecturer'
    and exists (
      select 1 from public.lecturers l where l.id = timetable_entries.lecturer_id and l.user_id = auth.uid()
    )
  );

create policy "dept_head_manage_exams" on public.examination_schedules
  for all using (
    public.current_user_role() = 'super_admin'
    or (public.current_user_role() = 'department_head' and department_id = public.current_user_department_id())
  )
  with check (
    public.current_user_role() = 'super_admin'
    or (public.current_user_role() = 'department_head' and department_id = public.current_user_department_id())
  );

-- Course Materials & Assignments: Lecturer manages own courses; enrolled students see published only
create policy "lecturer_manage_materials" on public.course_materials
  for all using (
    uploaded_by = auth.uid()
    or public.current_user_role() = 'super_admin'
    or (public.current_user_role() = 'department_head' and department_id = public.current_user_department_id())
  )
  with check (
    uploaded_by = auth.uid()
    and exists (
      select 1 from public.courses c
      join public.lecturers l on l.id = c.lecturer_id
      where c.id = course_materials.course_id and l.user_id = auth.uid()
    )
  );

create policy "student_view_published_materials" on public.course_materials
  for select using (
    is_published = true
    and public.current_user_role() = 'student'
    and department_id = public.current_user_department_id()
  );

create policy "lecturer_manage_assignments" on public.assignments
  for all using (
    created_by = auth.uid()
    or public.current_user_role() = 'super_admin'
    or (public.current_user_role() = 'department_head' and department_id = public.current_user_department_id())
  )
  with check (
    created_by = auth.uid()
    and exists (
      select 1 from public.courses c
      join public.lecturers l on l.id = c.lecturer_id
      where c.id = assignments.course_id and l.user_id = auth.uid()
    )
  );

create policy "student_view_published_assignments" on public.assignments
  for select using (
    status <> 'draft'
    and public.current_user_role() = 'student'
    and department_id = public.current_user_department_id()
  );

-- Timetable Change Requests: Lecturer submits for own courses; Department Head reviews
create policy "lecturer_change_requests" on public.timetable_change_requests
  for select using (
    exists (
      select 1 from public.lecturers l where l.id = timetable_change_requests.lecturer_id and l.user_id = auth.uid()
    )
    or (public.current_user_role() = 'department_head' and department_id = public.current_user_department_id())
    or public.current_user_role() = 'super_admin'
  );

create policy "confidential_reports_access" on public.student_reports
  for all using (
    public.current_user_role() = 'super_admin'
    or (
      public.current_user_role() in ('department_head', 'lecturer')
      and department_id = public.current_user_department_id()
    )
  );

-- Students see strictly published timetables & exams for their registered student group
create policy "student_read_published_timetable" on public.timetable_entries
  for select using (
    status = 'published'
    and public.current_user_role() = 'student'
    and exists (
      select 1 from public.students s
      where s.user_id = auth.uid() and s.student_group_id = timetable_entries.student_group_id
    )
  );

create policy "student_read_published_exams" on public.examination_schedules
  for select using (
    status in ('published', 'cancelled')
    and public.current_user_role() = 'student'
    and exists (
      select 1 from public.examination_student_groups esg
      join public.students s on s.student_group_id = esg.student_group_id
      where esg.examination_id = examination_schedules.id and s.user_id = auth.uid()
    )
  );

-- Confidential Student Reports About Lecturers:
-- 1. Students can ONLY read and insert their own reports.
-- 2. Lecturers NEVER have access to reports submitted about lecturers.
-- 3. Department Heads (matching department_id) and Super Admin can review and update status.
create policy "student_own_academic_reports_select" on public.student_academic_reports
  for select using (
    public.current_user_role() = 'student'
    and exists (
      select 1 from public.students s where s.id = student_academic_reports.student_id and s.user_id = auth.uid()
    )
  );

create policy "student_own_academic_reports_insert" on public.student_academic_reports
  for insert with check (
    public.current_user_role() = 'student'
    and exists (
      select 1 from public.students s
      where s.id = student_academic_reports.student_id
        and s.user_id = auth.uid()
        and s.department_id = student_academic_reports.department_id
    )
  );

create policy "dept_head_manage_academic_reports" on public.student_academic_reports
  for all using (
    public.current_user_role() = 'super_admin'
    or (
      public.current_user_role() = 'department_head'
      and department_id = public.current_user_department_id()
    )
  )
  with check (
    public.current_user_role() = 'super_admin'
    or (
      public.current_user_role() = 'department_head'
      and department_id = public.current_user_department_id()
    )
  );

create policy "student_academic_report_history_access" on public.student_academic_report_history
  for select using (
    exists (
      select 1 from public.student_academic_reports r
      where r.id = student_academic_report_history.report_id
        and (
          public.current_user_role() = 'super_admin'
          or (public.current_user_role() = 'department_head' and r.department_id = public.current_user_department_id())
          or exists (select 1 from public.students s where s.id = r.student_id and s.user_id = auth.uid())
        )
    )
  );
