from datetime import date, time
from typing import List, Literal, Optional
from pydantic import BaseModel, EmailStr, Field

RoomType = Literal[
    "Regular Classroom",
    "Computer Laboratory",
    "Science Laboratory",
    "Other Laboratory",
]


class CreateDepartmentRequest(BaseModel):
    department_name: str = Field(min_length=2, max_length=120)
    department_code: Optional[str] = Field(default=None, max_length=12)
    head_full_name: str = Field(min_length=2, max_length=120)
    office_number: str = Field(min_length=2, max_length=40)
    head_email: EmailStr
    head_password: str = Field(min_length=8, max_length=128)


class CreateLecturerRequest(BaseModel):
    department_id: Optional[str] = None
    full_name: str = Field(min_length=2, max_length=120)
    username: Optional[str] = Field(default=None, min_length=2, max_length=60)
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    office_number: str = Field(default="Faculty Office", max_length=40)
    specialization: str = Field(default="Core Faculty", max_length=120)


class ClassroomRequest(BaseModel):
    room_number: str = Field(min_length=1, max_length=40)
    building: str = Field(min_length=2, max_length=80)
    room_type: RoomType = "Regular Classroom"
    custom_lab_type: Optional[str] = None
    capacity: int = Field(ge=10, le=500)
    facilities: List[str] = []
    is_available: bool = True


class CreateTimetableRequest(BaseModel):
    department_id: str
    academic_year_id: str
    semester_id: str
    course_id: str
    lecturer_id: str
    student_group_id: str
    classroom_id: str
    day_of_week: str
    start_time: time
    end_time: time
    section: str


class CreateExaminationRequest(BaseModel):
    department_id: str
    academic_year_id: str
    semester_id: str
    course_id: str
    classroom_id: str
    student_group_ids: List[str] = Field(min_length=1)
    supervisor_ids: List[str] = Field(min_length=1)
    exam_date: date
    start_time: time
    end_time: time
    requires_lab: bool = False
    required_room_type: RoomType = "Regular Classroom"


class ExamTimeSlotSchema(BaseModel):
    id: str
    label: str
    start_time: time
    end_time: time


class AutoExamCandidateItem(BaseModel):
    course_id: str
    student_group_ids: List[str] = Field(min_length=1)
    preferred_supervisor_ids: List[str] = []
    requires_lab: bool = False
    required_room_type: RoomType = "Regular Classroom"


class AutoGenerateExamRequest(BaseModel):
    department_id: str
    academic_year_id: str
    semester_id: str
    exam_dates: List[date] = Field(min_length=1)
    time_slots: List[ExamTimeSlotSchema] = Field(min_length=1)
    selected_room_ids: List[str] = Field(min_length=1)
    candidates: List[AutoExamCandidateItem] = Field(min_length=1)
    supervisor_pool_ids: List[str] = []
    timezone: str = "Africa/Addis_Ababa"


class AutoPublishExamRequest(BaseModel):
    department_id: str
    publish_immediately: bool = True
    examinations: List[CreateExaminationRequest] = Field(min_length=1)


class LecturerLoginRequest(BaseModel):
    username_or_email: str = Field(min_length=2, max_length=120)
    password: str = Field(min_length=6, max_length=128)


class CourseMaterialRequest(BaseModel):
    course_id: str
    title: str = Field(min_length=2, max_length=160)
    description: str = Field(default="", max_length=500)
    file_type: Literal["PDF", "Slides", "Lab Sheet", "Lecture Notes"] = "PDF"
    storage_path: str = Field(min_length=3, max_length=300)
    is_published: bool = True


class AssignmentRequest(BaseModel):
    course_id: str
    title: str = Field(min_length=2, max_length=160)
    instructions: str = Field(min_length=2, max_length=2000)
    attachment_path: Optional[str] = None
    due_date: date
    total_points: int = Field(ge=1, le=200)
    status: Literal["draft", "published", "closed"] = "draft"


class StudentAnnouncementRequest(BaseModel):
    course_id: str
    title: str = Field(min_length=2, max_length=160)
    message: str = Field(min_length=2, max_length=2000)


class TimetableChangeRequestPayload(BaseModel):
    timetable_entry_id: str
    requested_day: str
    requested_start_time: time
    requested_end_time: time
    requested_classroom_id: str
    reason: str = Field(min_length=5, max_length=1000)


class ChangeRequestReviewPayload(BaseModel):
    decision: Literal["approved", "rejected"]
    reviewer_note: str = Field(default="", max_length=500)


class LecturerProfileUpdateRequest(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)
    office_number: str = Field(min_length=2, max_length=40)
    phone: Optional[str] = Field(default=None, max_length=40)
    bio: Optional[str] = Field(default=None, max_length=600)


class CreateStudentRequest(BaseModel):
    department_id: Optional[str] = None
    student_group_id: str
    student_code: str = Field(min_length=3, max_length=40)
    full_name: str = Field(min_length=2, max_length=120)
    username: Optional[str] = Field(default=None, min_length=2, max_length=60)
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    program: str = Field(default="B.Sc. Degree Program", max_length=120)


class StudentSelfRegisterRequest(BaseModel):
    department_id: str
    student_group_id: str
    student_code: str = Field(min_length=3, max_length=40)
    full_name: str = Field(min_length=2, max_length=120)
    username: str = Field(min_length=2, max_length=60)
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    program: str = Field(default="B.Sc. Degree Program", max_length=120)


class StudentLoginRequest(BaseModel):
    username_or_email: str = Field(min_length=2, max_length=120)
    password: str = Field(min_length=6, max_length=128)


class StudentAcademicReportCreate(BaseModel):
    lecturer_id: str
    course_id: str
    category: Literal[
        "Class attendance issue",
        "Course delivery concern",
        "Timetable or class issue",
        "Communication concern",
        "Other academic concern",
    ]
    description: str = Field(min_length=10, max_length=2000)
    submitted_date: date


class StudentAcademicReportUpdate(BaseModel):
    status: Literal["Submitted", "Received", "Under Review", "Resolved"]
    department_response: Optional[str] = Field(default=None, max_length=1200)


class StudentProfileUpdate(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)
    phone: Optional[str] = Field(default=None, max_length=40)
    bio: Optional[str] = Field(default=None, max_length=600)
    language_preference: Literal["en", "am", "om"] = "en"
