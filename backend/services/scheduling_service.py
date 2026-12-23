from datetime import date, time
from typing import Any, Dict, Optional
from fastapi import HTTPException
from supabase import Client
from models import CreateExaminationRequest, CreateTimetableRequest


def _overlaps(start_a: str, end_a: str, start_b: str, end_b: str) -> bool:
    return start_a < end_b and start_b < end_a


def _weekday_name(d: date) -> str:
    return d.strftime("%A")


class RoomAvailabilityValidator:
    """Shared validation engine used by both Class Scheduling and Examination Scheduling."""

    def __init__(self, supabase: Client):
        self.supabase = supabase

    def _get_room(self, classroom_id: str) -> Dict[str, Any]:
        res = self.supabase.table("classrooms").select("*").eq("id", classroom_id).single().execute()
        room = res.data
        if not room:
            raise HTTPException(status_code=404, detail="Classroom not found in university registry.")
        if not room["is_available"]:
            raise HTTPException(status_code=409, detail=f"Room {room['room_number']} is deactivated.")
        return room

    def validate_class(self, payload: CreateTimetableRequest, ignore_id: Optional[str] = None) -> None:
        if payload.start_time >= payload.end_time:
            raise HTTPException(status_code=400, detail="End time must be after start time.")
        room = self._get_room(payload.classroom_id)
        course = self.supabase.table("courses").select("*").eq("id", payload.course_id).single().execute().data
        group = self.supabase.table("student_groups").select("*").eq("id", payload.student_group_id).single().execute().data

        if group and room["capacity"] < group["student_count"]:
            raise HTTPException(status_code=409, detail="Insufficient classroom capacity for student group.")
        if course and course["requires_lab"] and room["room_type"] != course["required_room_type"]:
            raise HTTPException(status_code=409, detail="Room type unsuitable for laboratory course.")

        s_str, e_str = payload.start_time.strftime("%H:%M:%S"), payload.end_time.strftime("%H:%M:%S")
        classes = self.supabase.table("timetable_entries").select("*").eq("day_of_week", payload.day_of_week).execute().data or []
        for row in classes:
            if ignore_id and row["id"] == ignore_id:
                continue
            if _overlaps(s_str, e_str, row["start_time"], row["end_time"]):
                if row["classroom_id"] == payload.classroom_id:
                    raise HTTPException(status_code=409, detail="Cross-department class room conflict.")
                if row["lecturer_id"] == payload.lecturer_id:
                    raise HTTPException(status_code=409, detail="Lecturer already booked for another class.")
                if row["student_group_id"] == payload.student_group_id:
                    raise HTTPException(status_code=409, detail="Student group already has a class at this time.")

        exams = (
            self.supabase.table("examination_schedules")
            .select("*, examination_supervisors(supervisor_id), examination_student_groups(student_group_id)")
            .neq("status", "cancelled")
            .execute()
            .data or []
        )
        for ex in exams:
            ex_date = date.fromisoformat(ex["exam_date"])
            if _weekday_name(ex_date) == payload.day_of_week and _overlaps(s_str, e_str, ex["start_time"], ex["end_time"]):
                if ex["classroom_id"] == payload.classroom_id:
                    raise HTTPException(status_code=409, detail="Room conflicts with a scheduled examination.")
                if any(s["supervisor_id"] == payload.lecturer_id for s in (ex.get("examination_supervisors") or [])):
                    raise HTTPException(status_code=409, detail="Lecturer is supervising an examination at this time.")
                if any(g["student_group_id"] == payload.student_group_id for g in (ex.get("examination_student_groups") or [])):
                    raise HTTPException(status_code=409, detail="Student group has an examination at this time.")

    def validate_examination(self, payload: CreateExaminationRequest, ignore_id: Optional[str] = None) -> None:
        if payload.start_time >= payload.end_time:
            raise HTTPException(status_code=400, detail="Exam end time must be after start time.")
        room = self._get_room(payload.classroom_id)

        groups = (
            self.supabase.table("student_groups")
            .select("id, student_count")
            .in_("id", payload.student_group_ids)
            .execute()
            .data or []
        )
        total_students = sum(g["student_count"] for g in groups)
        if room["capacity"] < total_students:
            raise HTTPException(status_code=409, detail="Insufficient examination room capacity.")

        if payload.requires_lab and room["room_type"] != payload.required_room_type:
            raise HTTPException(status_code=409, detail="Unsuitable room type: laboratory required.")

        s_str, e_str = payload.start_time.strftime("%H:%M:%S"), payload.end_time.strftime("%H:%M:%S")
        date_str = payload.exam_date.isoformat()

        # Exam-to-Exam checks (room, supervisors, student groups)
        exams = self.supabase.table("examination_schedules").select("*").eq("exam_date", date_str).neq("status", "cancelled").execute().data or []
        for ex in exams:
            if ignore_id and ex["id"] == ignore_id:
                continue
            if _overlaps(s_str, e_str, ex["start_time"], ex["end_time"]):
                if ex["classroom_id"] == payload.classroom_id:
                    raise HTTPException(status_code=409, detail="Room already booked for another examination.")

        sup_rows = (
            self.supabase.table("examination_supervisors")
            .select("examination_id, supervisor_id, examination_schedules!inner(start_time, end_time)")
            .eq("exam_date", date_str)
            .eq("status", "active")
            .in_("supervisor_id", payload.supervisor_ids)
            .execute()
            .data or []
        )
        for s in sup_rows:
            if ignore_id and s["examination_id"] == ignore_id:
                continue
            ex_t = s["examination_schedules"]
            if _overlaps(s_str, e_str, ex_t["start_time"], ex_t["end_time"]):
                raise HTTPException(status_code=409, detail="Supervisor already assigned to an overlapping exam.")

        grp_rows = (
            self.supabase.table("examination_student_groups")
            .select("examination_id, student_group_id, examination_schedules!inner(start_time, end_time)")
            .eq("exam_date", date_str)
            .eq("status", "active")
            .in_("student_group_id", payload.student_group_ids)
            .execute()
            .data or []
        )
        for g in grp_rows:
            if ignore_id and g["examination_id"] == ignore_id:
                continue
            ex_t = g["examination_schedules"]
            if _overlaps(s_str, e_str, ex_t["start_time"], ex_t["end_time"]):
                raise HTTPException(status_code=409, detail="Student group already has an overlapping examination.")

        # Exam-to-Class shared room, lecturer & student group check
        weekday = _weekday_name(payload.exam_date)
        classes = self.supabase.table("timetable_entries").select("*").eq("day_of_week", weekday).execute().data or []
        for cls in classes:
            if _overlaps(s_str, e_str, cls["start_time"], cls["end_time"]):
                if cls["classroom_id"] == payload.classroom_id:
                    raise HTTPException(status_code=409, detail="Room conflicts with a regular scheduled class.")
                if cls["lecturer_id"] in payload.supervisor_ids:
                    raise HTTPException(status_code=409, detail="Supervisor has a regular class at this time.")
                if cls["student_group_id"] in payload.student_group_ids:
                    raise HTTPException(status_code=409, detail="Student group has a regular class at this time.")


class AutomaticExamScheduler:
    """Constraint-based automatic examination scheduler across the 45-room registry."""

    def __init__(self, supabase: Client):
        self.supabase = supabase
        self.validator = RoomAvailabilityValidator(supabase)

    def generate(self, req: Any) -> Dict[str, Any]:
        rooms = (
            self.supabase.table("classrooms")
            .select("*")
            .eq("is_available", True)
            .in_("id", req.selected_room_ids)
            .execute()
            .data or []
        )
        groups = self.supabase.table("student_groups").select("*").execute().data or []
        group_map = {g["id"]: g for g in groups}
        courses = self.supabase.table("courses").select("*").eq("department_id", req.department_id).execute().data or []
        course_map = {c["id"]: c for c in courses}
        lecturers = self.supabase.table("lecturers").select("*").eq("is_active", True).execute().data or []
        dept_lecs = [l["id"] for l in lecturers if l["department_id"] == req.department_id]
        pool = list(dict.fromkeys(req.supervisor_pool_ids + dept_lecs + [l["id"] for l in lecturers]))

        existing_exams = (
            self.supabase.table("examination_schedules")
            .select("*, examination_supervisors(supervisor_id), examination_student_groups(student_group_id)")
            .neq("status", "cancelled")
            .execute()
            .data or []
        )
        existing_classes = self.supabase.table("timetable_entries").select("*").execute().data or []

        # MRV ordering: laboratory exams first, largest student cohorts first
        ordered = sorted(
            req.candidates,
            key=lambda c: (
                not c.requires_lab,
                -sum(group_map.get(gid, {}).get("student_count", 0) for gid in c.student_group_ids),
            ),
        )

        placed: list = []
        unscheduled: list = []
        sup_load: Dict[str, int] = {}

        for cand in ordered:
            total_students = sum(group_map.get(gid, {}).get("student_count", 0) for gid in cand.student_group_ids)
            suitable_rooms = sorted(
                [
                    rm for rm in rooms
                    if rm["capacity"] >= total_students
                    and (not cand.requires_lab or rm["room_type"] == cand.required_room_type)
                ],
                key=lambda rm: rm["capacity"],
            )
            crs = course_map.get(cand.course_id, {})
            pref_sups = list(dict.fromkeys(
                cand.preferred_supervisor_ids + ([crs["lecturer_id"]] if crs.get("lecturer_id") else [])
            ))
            sup_candidates = pref_sups + sorted(
                [sid for sid in pool if sid not in pref_sups],
                key=lambda sid: sup_load.get(sid, 0),
            )

            best_choice = None
            for d in sorted(set(req.exam_dates)):
                d_str = d.isoformat()
                weekday = _weekday_name(d)
                for sl in req.time_slots:
                    s_str, e_str = sl.start_time.strftime("%H:%M:%S"), sl.end_time.strftime("%H:%M:%S")
                    for rm in suitable_rooms:
                        for sup_id in sup_candidates:
                            if self._has_conflict(
                                d_str, weekday, s_str, e_str, rm["id"],
                                cand.student_group_ids, sup_id, existing_exams + placed, existing_classes
                            ):
                                continue
                            waste = (rm["capacity"] - total_students) / max(rm["capacity"], 1)
                            cost = waste * 20 + (0 if sup_id in pref_sups else 10) + sup_load.get(sup_id, 0) * 5
                            if best_choice is None or cost < best_choice["cost"]:
                                best_choice = {
                                    "exam_date": d_str,
                                    "start_time": s_str,
                                    "end_time": e_str,
                                    "classroom_id": rm["id"],
                                    "supervisor_id": sup_id,
                                    "cost": cost,
                                }
                            break
            if not best_choice:
                unscheduled.append({"course_id": cand.course_id, "reason": "Constraint conflict across available dates/slots/rooms."})
                continue

            sup_load[best_choice["supervisor_id"]] = sup_load.get(best_choice["supervisor_id"], 0) + 1
            placed.append({
                "department_id": req.department_id,
                "academic_year_id": req.academic_year_id,
                "semester_id": req.semester_id,
                "course_id": cand.course_id,
                "classroom_id": best_choice["classroom_id"],
                "exam_date": best_choice["exam_date"],
                "start_time": best_choice["start_time"],
                "end_time": best_choice["end_time"],
                "requires_lab": cand.requires_lab,
                "required_room_type": cand.required_room_type,
                "student_group_ids": cand.student_group_ids,
                "supervisor_ids": [best_choice["supervisor_id"]],
                "examination_student_groups": [{"student_group_id": gid} for gid in cand.student_group_ids],
                "examination_supervisors": [{"supervisor_id": best_choice["supervisor_id"]}],
            })

        return {"assignments": placed, "unscheduled": unscheduled}

    def _has_conflict(self, d_str, weekday, s_str, e_str, room_id, group_ids, sup_id, exams, classes) -> bool:
        for ex in exams:
            if ex["exam_date"] == d_str and _overlaps(s_str, e_str, ex["start_time"], ex["end_time"]):
                if ex["classroom_id"] == room_id:
                    return True
                ex_groups = {g["student_group_id"] for g in (ex.get("examination_student_groups") or [])}
                if any(gid in ex_groups for gid in group_ids):
                    return True
                ex_sups = {s["supervisor_id"] for s in (ex.get("examination_supervisors") or [])}
                if sup_id in ex_sups:
                    return True
        for cls in classes:
            if cls["day_of_week"] == weekday and _overlaps(s_str, e_str, cls["start_time"], cls["end_time"]):
                if cls["classroom_id"] == room_id or cls["lecturer_id"] == sup_id or cls["student_group_id"] in group_ids:
                    return True
        return False
