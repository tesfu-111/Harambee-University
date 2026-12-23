import os
from fastapi import Depends, FastAPI, HTTPException, status
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field
from auth import AuthenticatedActor, get_current_actor, get_supabase_admin, require_super_admin
from models import (
    AutoGenerateExamRequest,
    AutoPublishExamRequest,
    ClassroomRequest,
    CreateDepartmentRequest,
    CreateExaminationRequest,
    CreateLecturerRequest,
    CreateStudentRequest,
    CreateTimetableRequest,
    StudentAcademicReportCreate,
    StudentAcademicReportUpdate,
    StudentLoginRequest,
    StudentProfileUpdate,
    StudentSelfRegisterRequest,
)
from services.department_service import (
    provision_department_with_head,
    provision_lecturer_account,
    provision_student_account,
)
from services.scheduling_service import AutomaticExamScheduler, RoomAvailabilityValidator

app = FastAPI(title="Harambee University Scheduling & Examination API")

allowed_origins = [o.strip() for o in os.getenv("ALLOWED_ORIGINS", "http://localhost:3000").split(",") if o.strip()]
app.add_middleware(
    CORSMiddleware,
    allow_origins=allowed_origins,
    allow_credentials=True,
    allow_methods=["GET", "POST", "PATCH", "DELETE"],
    allow_headers=["Authorization", "Content-Type"],
)


class PasswordResetPayload(BaseModel):
    new_password: str = Field(min_length=8, max_length=128)


@app.post("/api/v1/admin/departments", status_code=status.HTTP_201_CREATED)
def create_department(payload: CreateDepartmentRequest, actor: AuthenticatedActor = Depends(require_super_admin)):
    return provision_department_with_head(get_supabase_admin(), actor, payload)


@app.post("/api/v1/lecturers", status_code=status.HTTP_201_CREATED)
def register_lecturer_with_portal(
    payload: CreateLecturerRequest,
    actor: AuthenticatedActor = Depends(get_current_actor),
):
    return provision_lecturer_account(get_supabase_admin(), actor, payload)


@app.post("/api/v1/admin/department-heads/{user_id}/reset-password")
def reset_department_head_password(
    user_id: str,
    payload: PasswordResetPayload,
    actor: AuthenticatedActor = Depends(require_super_admin),
):
    supabase = get_supabase_admin()
    supabase.auth.admin.update_user_by_id(user_id, {"password": payload.new_password})
    supabase.table("audit_logs").insert({
        "actor_id": actor.user_id,
        "actor_role": actor.role,
        "action": "RESET_HEAD_PASSWORD",
        "target_type": "profile",
        "detail": f"Super Admin reset password for department head {user_id}.",
    }).execute()
    return {"status": "password_reset_completed"}


@app.post("/api/v1/admin/classrooms", status_code=status.HTTP_201_CREATED)
def register_classroom(payload: ClassroomRequest, actor: AuthenticatedActor = Depends(require_super_admin)):
    supabase = get_supabase_admin()
    inserted = supabase.table("classrooms").insert(payload.model_dump()).execute()
    supabase.table("audit_logs").insert({
        "actor_id": actor.user_id,
        "actor_role": actor.role,
        "action": "REGISTERED_CLASSROOM",
        "target_type": "classroom",
        "detail": f"Registered {payload.room_number} ({payload.room_type}, cap {payload.capacity}).",
    }).execute()
    return inserted.data[0]


def _assert_scheduling_access(actor: AuthenticatedActor, department_id: str) -> None:
    if actor.role not in ("super_admin", "department_head"):
        raise HTTPException(status_code=403, detail="Only Super Admin or Department Head may manage schedules.")
    if actor.role == "department_head" and actor.department_id != department_id:
        raise HTTPException(status_code=403, detail="Department heads may only manage their own department.")


@app.post("/api/v1/timetable", status_code=status.HTTP_201_CREATED)
def create_class_schedule(payload: CreateTimetableRequest, actor: AuthenticatedActor = Depends(get_current_actor)):
    _assert_scheduling_access(actor, payload.department_id)
    supabase = get_supabase_admin()
    RoomAvailabilityValidator(supabase).validate_class(payload)
    data = payload.model_dump(mode="json")
    return supabase.table("timetable_entries").insert(data).execute().data[0]


@app.patch("/api/v1/timetable/{entry_id}")
def update_class_schedule(entry_id: str, payload: CreateTimetableRequest, actor: AuthenticatedActor = Depends(get_current_actor)):
    _assert_scheduling_access(actor, payload.department_id)
    supabase = get_supabase_admin()
    RoomAvailabilityValidator(supabase).validate_class(payload, ignore_id=entry_id)
    data = payload.model_dump(mode="json")
    return supabase.table("timetable_entries").update(data).eq("id", entry_id).execute().data[0]


@app.post("/api/v1/examinations", status_code=status.HTTP_201_CREATED)
def create_examination_schedule(payload: CreateExaminationRequest, actor: AuthenticatedActor = Depends(get_current_actor)):
    _assert_scheduling_access(actor, payload.department_id)
    supabase = get_supabase_admin()
    RoomAvailabilityValidator(supabase).validate_examination(payload)
    s_min = payload.start_time.hour * 60 + payload.start_time.minute
    e_min = payload.end_time.hour * 60 + payload.end_time.minute
    time_span = f"[{s_min},{e_min})"

    exam_row = supabase.table("examination_schedules").insert({
        "department_id": payload.department_id,
        "academic_year_id": payload.academic_year_id,
        "semester_id": payload.semester_id,
        "course_id": payload.course_id,
        "classroom_id": payload.classroom_id,
        "exam_date": payload.exam_date.isoformat(),
        "start_time": payload.start_time.strftime("%H:%M:%S"),
        "end_time": payload.end_time.strftime("%H:%M:%S"),
        "requires_lab": payload.requires_lab,
        "required_room_type": payload.required_room_type,
        "created_by": actor.user_id,
    }).execute().data[0]

    for sup_id in payload.supervisor_ids:
        supabase.table("examination_supervisors").insert({
            "examination_id": exam_row["id"],
            "supervisor_id": sup_id,
            "exam_date": payload.exam_date.isoformat(),
            "time_span": time_span,
        }).execute()

    for grp_id in payload.student_group_ids:
        supabase.table("examination_student_groups").insert({
            "examination_id": exam_row["id"],
            "student_group_id": grp_id,
            "exam_date": payload.exam_date.isoformat(),
            "time_span": time_span,
        }).execute()

    supabase.table("examination_schedule_versions").insert({
        "examination_id": exam_row["id"],
        "department_id": payload.department_id,
        "version": 1,
        "action": "created",
        "actor_id": actor.user_id,
        "summary": f"Scheduled examination on {payload.exam_date.isoformat()}.",
    }).execute()
    return exam_row


@app.post("/api/v1/examinations/{exam_id}/publish")
def publish_examination(exam_id: str, actor: AuthenticatedActor = Depends(get_current_actor)):
    supabase = get_supabase_admin()
    exam = supabase.table("examination_schedules").select("*").eq("id", exam_id).single().execute().data
    if not exam:
        raise HTTPException(status_code=404, detail="Examination not found.")
    _assert_scheduling_access(actor, exam["department_id"])
    updated = (
        supabase.table("examination_schedules")
        .update({"status": "published", "version": exam["version"] + 1})
        .eq("id", exam_id)
        .execute()
        .data[0]
    )
    supabase.table("examination_schedule_versions").insert({
        "examination_id": exam_id,
        "department_id": exam["department_id"],
        "version": updated["version"],
        "action": "published",
        "actor_id": actor.user_id,
        "summary": "Published examination schedule after conflict-free verification.",
    }).execute()
    return updated


@app.post("/api/v1/examinations/{exam_id}/cancel")
def cancel_examination(exam_id: str, actor: AuthenticatedActor = Depends(get_current_actor)):
    supabase = get_supabase_admin()
    exam = supabase.table("examination_schedules").select("*").eq("id", exam_id).single().execute().data
    if not exam:
        raise HTTPException(status_code=404, detail="Examination not found.")
    _assert_scheduling_access(actor, exam["department_id"])
    updated = (
        supabase.table("examination_schedules")
        .update({"status": "cancelled", "version": exam["version"] + 1})
        .eq("id", exam_id)
        .execute()
        .data[0]
    )
    supabase.table("examination_supervisors").update({"status": "cancelled"}).eq("examination_id", exam_id).execute()
    supabase.table("examination_student_groups").update({"status": "cancelled"}).eq("examination_id", exam_id).execute()
    supabase.table("examination_schedule_versions").insert({
        "examination_id": exam_id,
        "department_id": exam["department_id"],
        "version": updated["version"],
        "action": "cancelled",
        "actor_id": actor.user_id,
        "summary": "Cancelled examination and released room, group, and supervisor locks.",
    }).execute()
    return updated


@app.post("/api/v1/examinations/auto-generate")
def auto_generate_examination_timetable(
    payload: AutoGenerateExamRequest,
    actor: AuthenticatedActor = Depends(get_current_actor),
):
    _assert_scheduling_access(actor, payload.department_id)
    supabase = get_supabase_admin()
    return AutomaticExamScheduler(supabase).generate(payload)


@app.post("/api/v1/examinations/auto-publish", status_code=status.HTTP_201_CREATED)
def auto_publish_examination_timetable(
    payload: AutoPublishExamRequest,
    actor: AuthenticatedActor = Depends(get_current_actor),
):
    _assert_scheduling_access(actor, payload.department_id)
    supabase = get_supabase_admin()
    validator = RoomAvailabilityValidator(supabase)
    created_ids = []
    try:
        for item in payload.examinations:
            if item.department_id != payload.department_id:
                raise HTTPException(status_code=403, detail="Cross-department batch item rejected.")
            validator.validate_examination(item)
            s_min = item.start_time.hour * 60 + item.start_time.minute
            e_min = item.end_time.hour * 60 + item.end_time.minute
            time_span = f"[{s_min},{e_min})"
            row = supabase.table("examination_schedules").insert({
                "department_id": item.department_id,
                "academic_year_id": item.academic_year_id,
                "semester_id": item.semester_id,
                "course_id": item.course_id,
                "classroom_id": item.classroom_id,
                "exam_date": item.exam_date.isoformat(),
                "start_time": item.start_time.strftime("%H:%M:%S"),
                "end_time": item.end_time.strftime("%H:%M:%S"),
                "requires_lab": item.requires_lab,
                "required_room_type": item.required_room_type,
                "status": "published" if payload.publish_immediately else "draft",
                "created_by": actor.user_id,
            }).execute().data[0]
            created_ids.append(row["id"])
            for sup_id in item.supervisor_ids:
                supabase.table("examination_supervisors").insert({
                    "examination_id": row["id"], "supervisor_id": sup_id,
                    "exam_date": item.exam_date.isoformat(), "time_span": time_span,
                }).execute()
            for grp_id in item.student_group_ids:
                supabase.table("examination_student_groups").insert({
                    "examination_id": row["id"], "student_group_id": grp_id,
                    "exam_date": item.exam_date.isoformat(), "time_span": time_span,
                }).execute()
        return {"published": payload.publish_immediately, "count": len(created_ids), "ids": created_ids}
    except Exception as exc:
        for eid in created_ids:
            supabase.table("examination_schedules").delete().eq("id", eid).execute()
        raise exc


# --- HARAMBEE LECTURER PORTAL ROUTES ---

def _require_lecturer(actor: AuthenticatedActor, supabase):
    if actor.role != "lecturer":
        raise HTTPException(status_code=403, detail="Lecturer portal access required.")
    lec = supabase.table("lecturers").select("*").eq("user_id", actor.user_id).single().execute().data
    if not lec or not lec.get("is_active", False):
        raise HTTPException(status_code=403, detail="Active lecturer record not found.")
    return lec


def _assert_course_owner(supabase, lecturer_id: str, course_id: str):
    crs = supabase.table("courses").select("*").eq("id", course_id).single().execute().data
    if not crs or crs["lecturer_id"] != lecturer_id:
        raise HTTPException(status_code=403, detail="You are not assigned to this course.")
    return crs


@app.post("/api/v1/lecturer/login")
def lecturer_login(payload: LecturerLoginRequest):
    """Resolve username or email securely and authenticate against Supabase Auth."""
    supabase = get_supabase_admin()
    ident = payload.username_or_email.strip().lower()
    profile = (
        supabase.table("profiles")
        .select("id, full_name, username, email, role, department_id, office_number, is_active")
        .or_(f"email.eq.{ident},username.eq.{ident}")
        .limit(1)
        .execute()
        .data
    )
    if not profile:
        raise HTTPException(status_code=401, detail="Invalid username/email or password.")
    user_profile = profile[0]
    if user_profile["role"] != "lecturer" or not user_profile.get("is_active", False):
        raise HTTPException(status_code=403, detail="Account is not an active lecturer account.")

    try:
        auth_res = supabase.auth.sign_in_with_password({
            "email": user_profile["email"],
            "password": payload.password,
        })
    except Exception:
        raise HTTPException(status_code=401, detail="Invalid username/email or password.")

    if not auth_res.session:
        raise HTTPException(status_code=401, detail="Authentication failed.")

    return {
        "access_token": auth_res.session.access_token,
        "token_type": "bearer",
        "user": user_profile,
    }


@app.get("/api/v1/lecturer/dashboard")
def get_lecturer_dashboard(actor: AuthenticatedActor = Depends(get_current_actor)):
    supabase = get_supabase_admin()
    lec = _require_lecturer(actor, supabase)
    courses = supabase.table("courses").select("*").eq("lecturer_id", lec["id"]).execute().data or []
    course_ids = [c["id"] for c in courses]
    timetable = (
        supabase.table("timetable_entries")
        .select("*, courses(code, title), classrooms(room_number, building), student_groups(name, student_count)")
        .eq("lecturer_id", lec["id"])
        .execute()
        .data or []
    )
    assignments = (
        supabase.table("assignments").select("*").in_("course_id", course_ids).execute().data or []
        if course_ids else []
    )
    notifications = (
        supabase.table("notifications")
        .select("*")
        .eq("department_id", lec["department_id"])
        .neq("target_role", "student")
        .order("created_at", desc=True)
        .limit(20)
        .execute()
        .data or []
    )
    return {
        "lecturer": lec,
        "courses": courses,
        "timetable": timetable,
        "assignments": assignments,
        "notifications": notifications,
    }


@app.post("/api/v1/lecturer/materials", status_code=status.HTTP_201_CREATED)
def upload_course_material(payload: CourseMaterialRequest, actor: AuthenticatedActor = Depends(get_current_actor)):
    supabase = get_supabase_admin()
    lec = _require_lecturer(actor, supabase)
    crs = _assert_course_owner(supabase, lec["id"], payload.course_id)
    row = supabase.table("course_materials").insert({
        "department_id": crs["department_id"],
        "course_id": crs["id"],
        "uploaded_by": actor.user_id,
        "title": payload.title,
        "description": payload.description,
        "file_type": payload.file_type,
        "storage_path": payload.storage_path,
        "is_published": payload.is_published,
    }).execute().data[0]
    return row


@app.delete("/api/v1/lecturer/materials/{material_id}")
def delete_course_material(material_id: str, actor: AuthenticatedActor = Depends(get_current_actor)):
    supabase = get_supabase_admin()
    _require_lecturer(actor, supabase)
    mat = supabase.table("course_materials").select("*").eq("id", material_id).single().execute().data
    if not mat or mat["uploaded_by"] != actor.user_id:
        raise HTTPException(status_code=403, detail="Only the uploading lecturer may delete this material.")
    supabase.table("course_materials").delete().eq("id", material_id).execute()
    return {"deleted": True}


@app.post("/api/v1/lecturer/assignments", status_code=status.HTTP_201_CREATED)
def create_assignment(payload: AssignmentRequest, actor: AuthenticatedActor = Depends(get_current_actor)):
    supabase = get_supabase_admin()
    lec = _require_lecturer(actor, supabase)
    crs = _assert_course_owner(supabase, lec["id"], payload.course_id)
    return supabase.table("assignments").insert({
        "department_id": crs["department_id"],
        "course_id": crs["id"],
        "created_by": actor.user_id,
        "title": payload.title,
        "instructions": payload.instructions,
        "attachment_path": payload.attachment_path,
        "due_date": payload.due_date.isoformat(),
        "total_points": payload.total_points,
        "status": payload.status,
    }).execute().data[0]


@app.post("/api/v1/lecturer/student-notifications", status_code=status.HTTP_201_CREATED)
def send_student_announcement(payload: StudentAnnouncementRequest, actor: AuthenticatedActor = Depends(get_current_actor)):
    supabase = get_supabase_admin()
    lec = _require_lecturer(actor, supabase)
    crs = _assert_course_owner(supabase, lec["id"], payload.course_id)
    groups = (
        supabase.table("timetable_entries")
        .select("student_groups(id, name, student_count)")
        .eq("course_id", crs["id"])
        .eq("lecturer_id", lec["id"])
        .execute()
        .data or []
    )
    total_students = sum((g.get("student_groups") or {}).get("student_count", 0) for g in groups) or 35
    notif = supabase.table("notifications").insert({
        "department_id": crs["department_id"],
        "course_id": crs["id"],
        "target_role": "student",
        "category": "announcement",
        "title": f"{crs['code']} · {payload.title}",
        "message": payload.message,
        "channel": "Course Announcement",
        "recipient_summary": f"{total_students} enrolled students",
    }).execute().data[0]
    return {"notification": notif, "recipient_count": total_students}


@app.post("/api/v1/lecturer/change-requests", status_code=status.HTTP_201_CREATED)
def submit_timetable_change_request(payload: TimetableChangeRequestPayload, actor: AuthenticatedActor = Depends(get_current_actor)):
    supabase = get_supabase_admin()
    lec = _require_lecturer(actor, supabase)
    entry = supabase.table("timetable_entries").select("*").eq("id", payload.timetable_entry_id).single().execute().data
    if not entry or entry["lecturer_id"] != lec["id"]:
        raise HTTPException(status_code=403, detail="You can only request changes for your own scheduled classes.")
    return supabase.table("timetable_change_requests").insert({
        "department_id": entry["department_id"],
        "timetable_entry_id": entry["id"],
        "course_id": entry["course_id"],
        "lecturer_id": lec["id"],
        "current_schedule_summary": f"{entry['day_of_week']} {entry['start_time']}-{entry['end_time']}",
        "requested_day": payload.requested_day,
        "requested_start_time": payload.requested_start_time.strftime("%H:%M:%S"),
        "requested_end_time": payload.requested_end_time.strftime("%H:%M:%S"),
        "requested_classroom_id": payload.requested_classroom_id,
        "reason": payload.reason,
        "status": "pending",
    }).execute().data[0]


@app.post("/api/v1/department-head/change-requests/{request_id}/review")
def review_change_request(
    request_id: str,
    payload: ChangeRequestReviewPayload,
    actor: AuthenticatedActor = Depends(get_current_actor),
):
    supabase = get_supabase_admin()
    req = supabase.table("timetable_change_requests").select("*").eq("id", request_id).single().execute().data
    if not req:
        raise HTTPException(status_code=404, detail="Change request not found.")
    _assert_scheduling_access(actor, req["department_id"])

    if payload.decision == "approved":
        entry = supabase.table("timetable_entries").select("*").eq("id", req["timetable_entry_id"]).single().execute().data
        tt_req = CreateTimetableRequest(
            department_id=entry["department_id"],
            academic_year_id=entry["academic_year_id"],
            semester_id=entry["semester_id"],
            course_id=entry["course_id"],
            lecturer_id=entry["lecturer_id"],
            student_group_id=entry["student_group_id"],
            classroom_id=req["requested_classroom_id"],
            day_of_week=req["requested_day"],
            start_time=req["requested_start_time"],
            end_time=req["requested_end_time"],
            section=entry["section"],
        )
        RoomAvailabilityValidator(supabase).validate_class(tt_req, ignore_id=entry["id"])
        supabase.table("timetable_entries").update({
            "day_of_week": req["requested_day"],
            "start_time": req["requested_start_time"],
            "end_time": req["requested_end_time"],
            "classroom_id": req["requested_classroom_id"],
        }).eq("id", entry["id"]).execute()

    return supabase.table("timetable_change_requests").update({
        "status": payload.decision,
        "reviewer_note": payload.reviewer_note,
        "reviewed_by": actor.user_id,
    }).eq("id", request_id).execute().data[0]


@app.patch("/api/v1/lecturer/profile")
def update_lecturer_profile(payload: LecturerProfileUpdateRequest, actor: AuthenticatedActor = Depends(get_current_actor)):
    supabase = get_supabase_admin()
    lec = _require_lecturer(actor, supabase)
    supabase.table("profiles").update({
        "full_name": payload.full_name,
        "office_number": payload.office_number,
        "phone": payload.phone,
        "bio": payload.bio,
    }).eq("id", actor.user_id).execute()
    return supabase.table("lecturers").update({
        "full_name": payload.full_name,
        "office_number": payload.office_number,
        "phone": payload.phone,
        "bio": payload.bio,
    }).eq("id", lec["id"]).execute().data[0]


# --- UNIFIED MOBILE / PORTAL AUTH ROUTE ---

@app.post("/api/v1/auth/login")
def unified_login(payload: StudentLoginRequest):
    """Resolve username or email for any active university role and return Supabase session tokens."""
    supabase = get_supabase_admin()
    ident = payload.username_or_email.strip().lower()
    profile = (
        supabase.table("profiles")
        .select("id, full_name, username, email, role, department_id, is_active")
        .or_(f"email.eq.{ident},username.eq.{ident}")
        .limit(1)
        .execute()
        .data
    )
    if not profile:
        raise HTTPException(status_code=401, detail="Invalid username/email or password.")
    user_profile = profile[0]
    if not user_profile.get("is_active", False):
        raise HTTPException(status_code=403, detail="Account is deactivated. Contact your department.")

    try:
        auth_res = supabase.auth.sign_in_with_password({
            "email": user_profile["email"],
            "password": payload.password,
        })
    except Exception:
        raise HTTPException(status_code=401, detail="Invalid username/email or password.")

    if not auth_res.session:
        raise HTTPException(status_code=401, detail="Authentication failed.")

    return {
        "access_token": auth_res.session.access_token,
        "refresh_token": auth_res.session.refresh_token,
        "token_type": "bearer",
        "user": user_profile,
    }


# --- HARAMBEE STUDENT PORTAL ROUTES ---

def _require_student(actor: AuthenticatedActor, supabase):
    if actor.role != "student":
        raise HTTPException(status_code=403, detail="Student portal access required.")
    stu = supabase.table("students").select("*").eq("user_id", actor.user_id).single().execute().data
    if not stu or not stu.get("is_active", False):
        raise HTTPException(status_code=403, detail="Active student record not found.")
    return stu


@app.get("/api/v1/departments/{department_id}/students")
def get_department_student_summary(
    department_id: str,
    actor: AuthenticatedActor = Depends(get_current_actor),
):
    _assert_scheduling_access(actor, department_id)
    supabase = get_supabase_admin()
    groups = (
        supabase.table("student_groups")
        .select("*")
        .eq("department_id", department_id)
        .order("year_level")
        .order("section")
        .execute()
        .data or []
    )
    students_rows = (
        supabase.table("students")
        .select("id, student_code, full_name, username, email, year_level, section, student_group_id, is_active")
        .eq("department_id", department_id)
        .order("year_level")
        .order("full_name")
        .execute()
        .data or []
    )
    total_group_students = sum((g.get("student_count") or 0) for g in groups)
    by_year = [
        {
            "year": y,
            "group_students": sum((g.get("student_count") or 0) for g in groups if g.get("year_level") == y),
            "portal_accounts": len([s for s in students_rows if s.get("year_level") == y]),
        }
        for y in range(1, 6)
    ]
    return {
        "department_id": department_id,
        "total_group_students": total_group_students,
        "registered_student_accounts": len(students_rows),
        "by_year": by_year,
        "student_groups": groups,
        "students": students_rows,
    }


@app.patch("/api/v1/departments/{department_id}/student-count")
def update_department_student_count(
    department_id: str,
    payload: dict,
    actor: AuthenticatedActor = Depends(get_current_actor),
):
    _assert_scheduling_access(actor, department_id)
    raw_count = payload.get("student_count")
    if not isinstance(raw_count, int) or raw_count < 0:
        raise HTTPException(status_code=400, detail="student_count must be a non-negative integer.")
    supabase = get_supabase_admin()
    updated = (
        supabase.table("departments")
        .update({"student_count": raw_count})
        .eq("id", department_id)
        .execute()
        .data
    )
    return {"department_id": department_id, "student_count": raw_count, "updated": updated}


@app.post("/api/v1/students", status_code=status.HTTP_201_CREATED)
def register_student_with_portal(
    payload: CreateStudentRequest,
    actor: AuthenticatedActor = Depends(get_current_actor),
):
    return provision_student_account(get_supabase_admin(), actor, payload)


@app.get("/api/v1/public/enrollment-options")
def get_public_enrollment_options():
    """Publicly readable active departments and student groups for student self-registration."""
    supabase = get_supabase_admin()
    departments = (
        supabase.table("departments")
        .select("id, name, code")
        .eq("is_active", True)
        .order("name")
        .execute()
        .data or []
    )
    groups = (
        supabase.table("student_groups")
        .select("id, department_id, name, year_level, section, student_count")
        .order("year_level")
        .order("section")
        .execute()
        .data or []
    )
    return {"departments": departments, "student_groups": groups}


@app.post("/api/v1/student/register", status_code=status.HTTP_201_CREATED)
def self_register_student(payload: StudentSelfRegisterRequest):
    """Allow a student to create their own Student Portal account within a valid department & group."""
    supabase = get_supabase_admin()
    dept = supabase.table("departments").select("id, name, is_active").eq("id", payload.department_id).single().execute().data
    if not dept or not dept.get("is_active", False):
        raise HTTPException(status_code=400, detail="Selected department is not active.")
    grp = supabase.table("student_groups").select("*").eq("id", payload.student_group_id).single().execute().data
    if not grp or grp["department_id"] != payload.department_id:
        raise HTTPException(status_code=400, detail="Student group must belong to the selected department.")

    clean_email = payload.email.lower().strip()
    clean_username = payload.username.lower().strip()
    created_auth_user_id = None
    created_student_id = None

    try:
        auth_resp = supabase.auth.admin.create_user({
            "email": clean_email,
            "password": payload.password,
            "email_confirm": True,
            "user_metadata": {
                "full_name": payload.full_name.strip(),
                "username": clean_username,
                "role": "student",
                "department_id": payload.department_id,
            },
        })
        created_auth_user_id = auth_resp.user.id

        profile_row = {
            "id": created_auth_user_id,
            "full_name": payload.full_name.strip(),
            "username": clean_username,
            "email": clean_email,
            "role": "student",
            "department_id": payload.department_id,
            "is_active": True,
        }
        supabase.table("profiles").upsert(profile_row).execute()

        stu_row = (
            supabase.table("students")
            .insert({
                "user_id": created_auth_user_id,
                "department_id": payload.department_id,
                "student_group_id": grp["id"],
                "student_code": payload.student_code.strip().upper(),
                "username": clean_username,
                "full_name": payload.full_name.strip(),
                "email": clean_email,
                "program": payload.program.strip(),
                "year_level": grp["year_level"],
                "section": grp["section"],
                "is_active": True,
            })
            .execute()
            .data[0]
        )
        created_student_id = stu_row["id"]

        supabase.table("audit_logs").insert({
            "actor_id": created_auth_user_id,
            "actor_role": "student",
            "action": "SELF_REGISTERED_STUDENT_ACCOUNT",
            "target_type": "account",
            "department_id": payload.department_id,
            "detail": f"Student {payload.full_name.strip()} ({payload.student_code.strip().upper()}) self-registered into {dept['name']}.",
        }).execute()

        auth_res = supabase.auth.sign_in_with_password({
            "email": clean_email,
            "password": payload.password,
        })
        if not auth_res.session:
            raise HTTPException(status_code=500, detail="Account created, please sign in.")

        return {
            "access_token": auth_res.session.access_token,
            "refresh_token": auth_res.session.refresh_token,
            "token_type": "bearer",
            "user": profile_row,
            "student": stu_row,
        }
    except HTTPException:
        raise
    except Exception as exc:
        if created_student_id:
            try:
                supabase.table("students").delete().eq("id", created_student_id).execute()
            except Exception:
                pass
        if created_auth_user_id:
            try:
                supabase.table("profiles").delete().eq("id", created_auth_user_id).execute()
            except Exception:
                pass
            try:
                supabase.auth.admin.delete_user(created_auth_user_id)
            except Exception:
                pass
        raise HTTPException(
            status_code=400,
            detail=f"Student self-registration failed: {exc}",
        )


@app.post("/api/v1/student/login")
def student_login(payload: StudentLoginRequest):
    """Resolve student username or email and authenticate with Supabase Auth."""
    supabase = get_supabase_admin()
    ident = payload.username_or_email.strip().lower()
    profile = (
        supabase.table("profiles")
        .select("id, full_name, username, email, role, department_id, is_active")
        .or_(f"email.eq.{ident},username.eq.{ident}")
        .limit(1)
        .execute()
        .data
    )
    if not profile:
        raise HTTPException(status_code=401, detail="Invalid student username/email or password.")
    user_profile = profile[0]
    if user_profile["role"] != "student" or not user_profile.get("is_active", False):
        raise HTTPException(status_code=403, detail="Account is not an active student account.")

    try:
        auth_res = supabase.auth.sign_in_with_password({
            "email": user_profile["email"],
            "password": payload.password,
        })
    except Exception:
        raise HTTPException(status_code=401, detail="Invalid student username/email or password.")

    if not auth_res.session:
        raise HTTPException(status_code=401, detail="Authentication failed.")

    return {
        "access_token": auth_res.session.access_token,
        "refresh_token": auth_res.session.refresh_token,
        "token_type": "bearer",
        "user": user_profile,
    }


@app.get("/api/v1/student/dashboard")
def get_student_dashboard(actor: AuthenticatedActor = Depends(get_current_actor)):
    supabase = get_supabase_admin()
    stu = _require_student(actor, supabase)

    timetable = (
        supabase.table("timetable_entries")
        .select("*, courses(code, title, credit_hours), classrooms(room_number, building), lecturers(full_name)")
        .eq("student_group_id", stu["student_group_id"])
        .eq("status", "published")
        .execute()
        .data or []
    )
    course_ids = list({row["course_id"] for row in timetable})
    courses = (
        supabase.table("courses").select("*").in_("id", course_ids).execute().data or []
        if course_ids else []
    )
    materials = (
        supabase.table("course_materials")
        .select("*")
        .in_("course_id", course_ids)
        .eq("is_published", True)
        .order("uploaded_at", desc=True)
        .execute()
        .data or []
        if course_ids else []
    )
    assignments = (
        supabase.table("assignments")
        .select("*")
        .in_("course_id", course_ids)
        .neq("status", "draft")
        .order("due_date")
        .execute()
        .data or []
        if course_ids else []
    )
    exam_links = (
        supabase.table("examination_student_groups")
        .select("examination_id, examination_schedules(*, courses(code, title), classrooms(room_number, building))")
        .eq("student_group_id", stu["student_group_id"])
        .execute()
        .data or []
    )
    examinations = [
        link["examination_schedules"]
        for link in exam_links
        if link.get("examination_schedules")
        and link["examination_schedules"]["status"] in ("published", "cancelled")
    ]
    notifications = (
        supabase.table("notifications")
        .select("*")
        .eq("department_id", stu["department_id"])
        .neq("target_role", "lecturer")
        .order("created_at", desc=True)
        .limit(30)
        .execute()
        .data or []
    )
    dept = (
        supabase.table("departments")
        .select("id, name, code, office_number")
        .eq("id", stu["department_id"])
        .single()
        .execute()
        .data
    )
    lecturers = (
        supabase.table("lecturers")
        .select("id, full_name, email, office_number, specialization, is_active")
        .eq("department_id", stu["department_id"])
        .eq("is_active", True)
        .execute()
        .data or []
    )
    my_reports = (
        supabase.table("student_academic_reports")
        .select("*, student_academic_report_history(*)")
        .eq("student_id", stu["id"])
        .order("created_at", desc=True)
        .execute()
        .data or []
    )

    return {
        "student": stu,
        "department": dept,
        "lecturers": lecturers,
        "courses": courses,
        "timetable": timetable,
        "examinations": examinations,
        "materials": materials,
        "assignments": assignments,
        "notifications": notifications,
        "reports": my_reports,
    }


@app.post("/api/v1/student/reports", status_code=status.HTTP_201_CREATED)
def submit_confidential_lecturer_report(
    payload: StudentAcademicReportCreate,
    actor: AuthenticatedActor = Depends(get_current_actor),
):
    supabase = get_supabase_admin()
    stu = _require_student(actor, supabase)

    report = supabase.table("student_academic_reports").insert({
        "department_id": stu["department_id"],
        "student_id": stu["id"],
        "lecturer_id": payload.lecturer_id,
        "course_id": payload.course_id,
        "category": payload.category,
        "description": payload.description.strip(),
        "submitted_date": payload.submitted_date.isoformat(),
        "status": "Submitted",
    }).execute().data[0]

    supabase.table("student_academic_report_history").insert({
        "report_id": report["id"],
        "status": "Submitted",
        "note": "Confidential report submitted to Department Head. Hidden from lecturers.",
        "actor_role": "student",
    }).execute()

    return report


@app.get("/api/v1/student/reports")
def list_own_academic_reports(actor: AuthenticatedActor = Depends(get_current_actor)):
    supabase = get_supabase_admin()
    stu = _require_student(actor, supabase)
    return (
        supabase.table("student_academic_reports")
        .select("*, student_academic_report_history(*)")
        .eq("student_id", stu["id"])
        .order("created_at", desc=True)
        .execute()
        .data or []
    )


@app.patch("/api/v1/department/academic-reports/{report_id}")
def review_academic_report_as_dept_head(
    report_id: str,
    payload: StudentAcademicReportUpdate,
    actor: AuthenticatedActor = Depends(get_current_actor),
):
    if actor.role not in ("super_admin", "department_head"):
        raise HTTPException(
            status_code=403,
            detail="Only Department Head or Super Admin may review confidential student reports.",
        )
    supabase = get_supabase_admin()
    rep = supabase.table("student_academic_reports").select("*").eq("id", report_id).single().execute().data
    if not rep:
        raise HTTPException(status_code=404, detail="Report not found.")
    if actor.role == "department_head" and rep["department_id"] != actor.department_id:
        raise HTTPException(status_code=403, detail="Cross-department report access denied.")

    updated = supabase.table("student_academic_reports").update({
        "status": payload.status,
        "department_response": payload.department_response,
    }).eq("id", report_id).execute().data[0]

    supabase.table("student_academic_report_history").insert({
        "report_id": report_id,
        "status": payload.status,
        "note": payload.department_response or f"Status updated to {payload.status}",
        "actor_role": actor.role,
    }).execute()
    return updated


@app.patch("/api/v1/student/profile")
def update_student_profile(
    payload: StudentProfileUpdate,
    actor: AuthenticatedActor = Depends(get_current_actor),
):
    supabase = get_supabase_admin()
    stu = _require_student(actor, supabase)
    supabase.table("profiles").update({
        "full_name": payload.full_name,
        "phone": payload.phone,
        "bio": payload.bio,
    }).eq("id", actor.user_id).execute()
    return supabase.table("students").update({
        "full_name": payload.full_name,
        "phone": payload.phone,
        "bio": payload.bio,
        "language_preference": payload.language_preference,
    }).eq("id", stu["id"]).execute().data[0]
