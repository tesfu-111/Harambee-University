import pytest
from datetime import date, time
from fastapi import HTTPException
from models import CreateExaminationRequest, CreateTimetableRequest


def test_university_45_rooms_classification(rooms_fixture):
    assert len(rooms_fixture) == 45
    regular = [r for r in rooms_fixture if r["room_type"] == "Regular Classroom"]
    labs = [r for r in rooms_fixture if r["room_type"] != "Regular Classroom"]
    assert len(regular) == 35
    assert len(labs) == 10


def test_rejects_exam_capacity_overflow(validator, small_room_35, large_group_65):
    req = CreateExaminationRequest(
        department_id="dept-acc",
        academic_year_id="ay-2026",
        semester_id="sem-1",
        course_id="crs-acc401",
        classroom_id=small_room_35["id"],
        student_group_ids=[large_group_65["id"]],
        supervisor_ids=["lec-4"],
        exam_date=date(2026, 12, 24),
        start_time=time(9, 0),
        end_time=time(11, 0),
    )
    with pytest.raises(HTTPException) as exc:
        validator.validate_examination(req)
    assert exc.value.status_code == 409


def test_rejects_lab_exam_in_regular_classroom(validator, regular_room):
    req = CreateExaminationRequest(
        department_id="dept-cs",
        academic_year_id="ay-2026",
        semester_id="sem-1",
        course_id="crs-cs301",
        classroom_id=regular_room["id"],
        student_group_ids=["grp-cs-3a"],
        supervisor_ids=["lec-1"],
        exam_date=date(2026, 12, 24),
        start_time=time(9, 0),
        end_time=time(11, 0),
        requires_lab=True,
        required_room_type="Computer Laboratory",
    )
    with pytest.raises(HTTPException) as exc:
        validator.validate_examination(req)
    assert exc.value.status_code == 409
