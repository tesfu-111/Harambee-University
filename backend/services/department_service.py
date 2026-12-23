import re
from typing import Any, Dict, Optional
from fastapi import HTTPException, status
from supabase import Client
from auth import AuthenticatedActor
from models import CreateDepartmentRequest


def _derive_code(name: str, explicit_code: Optional[str]) -> str:
    if explicit_code and explicit_code.strip():
        return explicit_code.strip().upper()[:12]
    words = [w for w in re.split(r"\s+", name.strip()) if w]
    if len(words) >= 2:
        return "".join(w[0] for w in words[:4]).upper()
    return re.sub(r"[^A-Za-z0-9]", "", name).upper()[:4] or "DEPT"


def provision_department_with_head(
    supabase: Client,
    actor: AuthenticatedActor,
    payload: CreateDepartmentRequest,
) -> Dict[str, Any]:
    created_dept_id: Optional[str] = None
    created_auth_user_id: Optional[str] = None

    try:
        code = _derive_code(payload.department_name, payload.department_code)

        # 1. Insert department record
        dept_res = (
            supabase.table("departments")
            .insert({
                "name": payload.department_name.strip(),
                "code": code,
                "office_number": payload.office_number.strip(),
                "is_active": True,
            })
            .execute()
        )
        if not dept_res.data:
            raise RuntimeError("Failed to create department row.")
        dept = dept_res.data[0]
        created_dept_id = dept["id"]

        # 2. Create Department Head account in Supabase Authentication
        auth_res = supabase.auth.admin.create_user({
            "email": payload.head_email.lower().strip(),
            "password": payload.head_password,
            "email_confirm": True,
            "user_metadata": {
                "full_name": payload.head_full_name.strip(),
                "role": "department_head",
                "department_id": created_dept_id,
                "office_number": payload.office_number.strip(),
            },
        })
        if not auth_res or not auth_res.user:
            raise RuntimeError("Supabase Auth user creation returned empty user.")
        created_auth_user_id = auth_res.user.id

        # 3. Create linked profile row with department_head role + department_id
        supabase.table("profiles").insert({
            "id": created_auth_user_id,
            "full_name": payload.head_full_name.strip(),
            "email": payload.head_email.lower().strip(),
            "role": "department_head",
            "department_id": created_dept_id,
            "office_number": payload.office_number.strip(),
            "is_active": True,
        }).execute()

        # 4. Connect department head_user_id back to profile
        supabase.table("departments").update({
            "head_user_id": created_auth_user_id,
        }).eq("id", created_dept_id).execute()

        # 5. Provision default Years 1–5 student cohorts for the new department
        supabase.table("student_groups").insert([
            {
                "department_id": created_dept_id,
                "name": f"{code} Year {yr} · Section A",
                "year_level": yr,
                "section": "Section A",
                "student_count": 40,
            }
            for yr in range(1, 6)
        ]).execute()

        # 6. Generate recovery / password setup link for welcome email
        recovery_link_sent = False
        try:
            supabase.auth.admin.generate_link({
                "type": "recovery",
                "email": payload.head_email.lower().strip(),
            })
            recovery_link_sent = True
        except Exception:
            recovery_link_sent = False

        # 7. Record action in audit_logs
        supabase.table("audit_logs").insert({
            "actor_id": actor.user_id,
            "actor_role": actor.role,
            "action": "CREATED_DEPARTMENT_WITH_HEAD",
            "target_type": "department",
            "department_id": created_dept_id,
            "detail": (
                f"Created {payload.department_name} ({code}) and linked head "
                f"{payload.head_full_name} ({payload.office_number})."
            ),
        }).execute()

        return {
            "department": {**dept, "head_user_id": created_auth_user_id},
            "department_head_user_id": created_auth_user_id,
            "recovery_link_sent": recovery_link_sent,
        }

    except Exception as exc:
        # Roll back partial records safely so no orphan department or unlinked account remains
        if created_auth_user_id:
            try:
                supabase.table("profiles").delete().eq("id", created_auth_user_id).execute()
            except Exception:
                pass
            try:
                supabase.auth.admin.delete_user(created_auth_user_id)
            except Exception:
                pass
        if created_dept_id:
            try:
                supabase.table("departments").delete().eq("id", created_dept_id).execute()
            except Exception:
                pass

        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Atomic department provisioning failed and was rolled back: {exc}",
        )


def provision_lecturer_account(
    supabase: Client,
    actor: AuthenticatedActor,
    payload: Any,
) -> Dict[str, Any]:
    if actor.role not in ("super_admin", "department_head"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only Super Admin or Department Head can register lecturers.",
        )

    target_dept_id = (
        payload.department_id
        if actor.role == "super_admin" and payload.department_id
        else actor.department_id
    )
    if not target_dept_id:
        raise HTTPException(status_code=400, detail="department_id is required.")
    if actor.role == "department_head" and target_dept_id != actor.department_id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Department Heads can only register lecturers within their own department.",
        )

    clean_email = payload.email.lower().strip()
    derived_username = (payload.username or clean_email.split("@")[0]).lower().strip()
    created_auth_user_id: Optional[str] = None
    created_lecturer_id: Optional[str] = None

    try:
        auth_resp = supabase.auth.admin.create_user({
            "email": clean_email,
            "password": payload.password,
            "email_confirm": True,
            "user_metadata": {
                "full_name": payload.full_name,
                "username": derived_username,
                "role": "lecturer",
                "department_id": target_dept_id,
            },
        })
        created_auth_user_id = auth_resp.user.id

        supabase.table("profiles").upsert({
            "id": created_auth_user_id,
            "full_name": payload.full_name.strip(),
            "username": derived_username,
            "email": clean_email,
            "role": "lecturer",
            "department_id": target_dept_id,
            "office_number": payload.office_number.strip(),
            "is_active": True,
        }).execute()

        lec_row = (
            supabase.table("lecturers")
            .insert({
                "user_id": created_auth_user_id,
                "department_id": target_dept_id,
                "username": derived_username,
                "full_name": payload.full_name.strip(),
                "email": clean_email,
                "specialization": payload.specialization.strip(),
                "office_number": payload.office_number.strip(),
                "is_active": True,
            })
            .execute()
            .data[0]
        )
        created_lecturer_id = lec_row["id"]

        supabase.table("audit_logs").insert({
            "actor_id": actor.user_id,
            "actor_role": actor.role,
            "action": "PROVISIONED_LECTURER_ACCOUNT",
            "target_type": "account",
            "department_id": target_dept_id,
            "detail": f"Provisioned lecturer {payload.full_name} (@{derived_username}) with automatic Lecturer Portal access.",
        }).execute()

        return {
            "lecturer": lec_row,
            "user_id": created_auth_user_id,
            "portal_ready": True,
        }
    except Exception as exc:
        if created_lecturer_id:
            try:
                supabase.table("lecturers").delete().eq("id", created_lecturer_id).execute()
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
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Atomic lecturer provisioning failed and was rolled back: {exc}",
        )


def provision_student_account(
    supabase: Client,
    actor: AuthenticatedActor,
    payload: Any,
) -> Dict[str, Any]:
    if actor.role not in ("super_admin", "department_head"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only Super Admin or Department Head can register students.",
        )

    target_dept_id = (
        payload.department_id
        if actor.role == "super_admin" and payload.department_id
        else actor.department_id
    )
    if not target_dept_id:
        raise HTTPException(status_code=400, detail="department_id is required.")

    grp = supabase.table("student_groups").select("*").eq("id", payload.student_group_id).single().execute().data
    if not grp or grp["department_id"] != target_dept_id:
        raise HTTPException(status_code=400, detail="Student group must belong to the target department.")

    clean_email = payload.email.lower().strip()
    derived_username = (payload.username or clean_email.split("@")[0]).lower().strip()
    created_auth_user_id: Optional[str] = None
    created_student_id: Optional[str] = None

    try:
        auth_resp = supabase.auth.admin.create_user({
            "email": clean_email,
            "password": payload.password,
            "email_confirm": True,
            "user_metadata": {
                "full_name": payload.full_name,
                "username": derived_username,
                "role": "student",
                "department_id": target_dept_id,
            },
        })
        created_auth_user_id = auth_resp.user.id

        supabase.table("profiles").upsert({
            "id": created_auth_user_id,
            "full_name": payload.full_name.strip(),
            "username": derived_username,
            "email": clean_email,
            "role": "student",
            "department_id": target_dept_id,
            "is_active": True,
        }).execute()

        stu_row = (
            supabase.table("students")
            .insert({
                "user_id": created_auth_user_id,
                "department_id": target_dept_id,
                "student_group_id": grp["id"],
                "student_code": payload.student_code.strip().upper(),
                "username": derived_username,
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
            "actor_id": actor.user_id,
            "actor_role": actor.role,
            "action": "PROVISIONED_STUDENT_ACCOUNT",
            "target_type": "account",
            "department_id": target_dept_id,
            "detail": f"Provisioned student {payload.full_name} ({payload.student_code}) with Student Portal access.",
        }).execute()

        return {"student": stu_row, "user_id": created_auth_user_id, "portal_ready": True}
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
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Atomic student provisioning failed and was rolled back: {exc}",
        )
