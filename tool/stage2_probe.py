import requests
import json
import sys

BASE_URL = 'https://dhcdvlcapsruhomrozxg.supabase.co'
ANON_KEY = 'sb_publishable_eQzfDHfE5SWTnUVsZ9-gkQ_ZrmeGx5H'
EMAIL = 'test.user.alpha.2026@mailinator.com'
PASSWORD = 'Password123!#'

headers_anon = {
    'apikey': ANON_KEY,
    'Content-Type': 'application/json'
}

print(f"=== STAGE 2 NETWORK PROBE ON {BASE_URL} ===")

# 1. Sign in
auth_resp = requests.post(
    f"{BASE_URL}/auth/v1/token?grant_type=password",
    headers=headers_anon,
    json={"email": EMAIL, "password": PASSWORD}
)

if auth_resp.status_code != 200:
    print(f"FAILED TO SIGN IN: {auth_resp.status_code} - {auth_resp.text}")
    sys.exit(1)

auth_data = auth_resp.json()
access_token = auth_data['access_token']
user = auth_data['user']
user_id = user['id']
print(f"1. Signed in successfully! User ID: {user_id}")
print(f"   User Metadata: {user.get('user_metadata')}")

headers_auth = {
    'apikey': ANON_KEY,
    'Authorization': f"Bearer {access_token}",
    'Content-Type': 'application/json'
}

# 2. Inspect profile columns in public.profiles
profile_resp = requests.get(
    f"{BASE_URL}/rest/v1/profiles?id=eq.{user_id}&select=*",
    headers=headers_auth
)
print(f"\n2. GET /rest/v1/profiles status: {profile_resp.status_code}")
print(f"   Profile data: {profile_resp.text}")

# 3. Test updating first_name in public.profiles
update_resp = requests.patch(
    f"{BASE_URL}/rest/v1/profiles?id=eq.{user_id}",
    headers={**headers_auth, 'Prefer': 'return=representation'},
    json={"first_name": "Amelie-Verified", "updated_at": "2026-10-14T00:00:00Z"}
)
print(f"\n3. PATCH /rest/v1/profiles (first_name) status: {update_resp.status_code}")
print(f"   Response: {update_resp.text}")

# Restore first_name
restore_resp = requests.patch(
    f"{BASE_URL}/rest/v1/profiles?id=eq.{user_id}",
    headers={**headers_auth, 'Prefer': 'return=representation'},
    json={"first_name": "Amelie", "updated_at": "2026-10-14T00:00:00Z"}
)
print(f"   Restored first_name status: {restore_resp.status_code}")

# 4. Test updating phone in public.profiles
phone_update_resp = requests.patch(
    f"{BASE_URL}/rest/v1/profiles?id=eq.{user_id}",
    headers={**headers_auth, 'Prefer': 'return=representation'},
    json={"phone": "+1 555-0199"}
)
print(f"\n4. PATCH /rest/v1/profiles (phone column) status: {phone_update_resp.status_code}")
print(f"   Response: {phone_update_resp.text}")

# 5. Test updating user_metadata phone in auth.users
meta_update_resp = requests.put(
    f"{BASE_URL}/auth/v1/user",
    headers=headers_auth,
    json={"data": {"phone": "+1 555-0199"}}
)
print(f"\n5. PUT /auth/v1/user (user_metadata) status: {meta_update_resp.status_code}")
print(f"   Response: {meta_update_resp.text}")

# 6. Test wrong password reauthentication
reauth_fail_resp = requests.post(
    f"{BASE_URL}/auth/v1/token?grant_type=password",
    headers=headers_anon,
    json={"email": EMAIL, "password": "WrongPassword999!"}
)
print(f"\n6. Re-auth with wrong password status: {reauth_fail_resp.status_code}")
print(f"   Response: {reauth_fail_resp.text}")

# 7. Test correct password reauthentication
reauth_ok_resp = requests.post(
    f"{BASE_URL}/auth/v1/token?grant_type=password",
    headers=headers_anon,
    json={"email": EMAIL, "password": PASSWORD}
)
print(f"\n7. Re-auth with correct password status: {reauth_ok_resp.status_code}")
print(f"   Response: {reauth_ok_resp.status_code == 200}")

# 8. Test password update and rollback
NEW_PASS = "TempPassword2026!#"
pw_update_resp = requests.put(
    f"{BASE_URL}/auth/v1/user",
    headers=headers_auth,
    json={"password": NEW_PASS}
)
print(f"\n8. PUT /auth/v1/user (update password) status: {pw_update_resp.status_code}")
print(f"   Response: {pw_update_resp.text}")

# Verify login with NEW password
new_auth_resp = requests.post(
    f"{BASE_URL}/auth/v1/token?grant_type=password",
    headers=headers_anon,
    json={"email": EMAIL, "password": NEW_PASS}
)
print(f"   Verify login with NEW password: {new_auth_resp.status_code} (should be 200)")

# ROLLBACK password back to PASSWORD immediately
new_token = new_auth_resp.json()['access_token']
headers_new_auth = {
    'apikey': ANON_KEY,
    'Authorization': f"Bearer {new_token}",
    'Content-Type': 'application/json'
}
pw_revert_resp = requests.put(
    f"{BASE_URL}/auth/v1/user",
    headers=headers_new_auth,
    json={"password": PASSWORD}
)
print(f"   Rollback password to original status: {pw_revert_resp.status_code}")

# Verify original password works again
orig_auth_resp = requests.post(
    f"{BASE_URL}/auth/v1/token?grant_type=password",
    headers=headers_anon,
    json={"email": EMAIL, "password": PASSWORD}
)
print(f"   Verify login with original password: {orig_auth_resp.status_code} (should be 200)")

# 9. Test signOut others endpoint
final_token = orig_auth_resp.json()['access_token']
logout_others_resp = requests.post(
    f"{BASE_URL}/auth/v1/logout?scope=others",
    headers={
        'apikey': ANON_KEY,
        'Authorization': f"Bearer {final_token}",
        'Content-Type': 'application/json'
    }
)
print(f"\n9. POST /auth/v1/logout?scope=others status: {logout_others_resp.status_code}")
print(f"   Response: '{logout_others_resp.text}'")

# Check if current session token is still valid after scope=others
check_me_resp = requests.get(
    f"{BASE_URL}/auth/v1/user",
    headers={
        'apikey': ANON_KEY,
        'Authorization': f"Bearer {final_token}"
    }
)
print(f"   Current session valid after scope=others: {check_me_resp.status_code} (should be 200)")
print("=== PROBE COMPLETE ===")
