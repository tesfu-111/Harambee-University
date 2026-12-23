import os
from dataclasses import dataclass
from typing import Optional
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from supabase import Client, create_client

security = HTTPBearer()


def get_supabase_admin() -> Client:
    return create_client(os.environ["SUPABASE_URL"], os.environ["SUPABASE_SERVICE_ROLE_KEY"])


@dataclass
class AuthenticatedActor:
    user_id: str
    email: str
    full_name: str
    role: str
    department_id: Optional[str]


async def get_current_actor(
    credentials: HTTPAuthorizationCredentials = Depends(security),
) -> AuthenticatedActor:
    supabase = get_supabase_admin()
    user_resp = supabase.auth.get_user(credentials.credentials)
    if not user_resp or not user_resp.user:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token")
    profile = (
        supabase.table("profiles")
        .select("id, full_name, email, role, department_id, is_active")
        .eq("id", user_resp.user.id)
        .single()
        .execute()
        .data
    )
    if not profile or not profile.get("is_active", False):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Account is deactivated")
    return AuthenticatedActor(
        user_id=profile["id"],
        email=profile["email"],
        full_name=profile["full_name"],
        role=profile["role"],
        department_id=profile.get("department_id"),
    )


def require_super_admin(actor: AuthenticatedActor = Depends(get_current_actor)) -> AuthenticatedActor:
    if actor.role != "super_admin":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Super Admin permission required.")
    return actor
