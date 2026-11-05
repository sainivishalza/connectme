"""Removes what seed.py added and puts the account's profile back as it was (local dev only).

Run: py remove.py     (needs the backup that seed.py wrote to .state/)
"""
import json, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.join(HERE, ".state")
DOMAIN = "dummy.example.test"
ACCOUNT = os.environ.get("DEMO_ACCOUNT", "reporter@example.test")


def sql(q, out=False):
    r = subprocess.run(["docker", "exec", "dating-app-postgres-1", "psql", "-U", "connectme", "-d", "connectme", "-At", "-v", "ON_ERROR_STOP=1", "-c", q], capture_output=True, text=True)
    if r.returncode:
        sys.exit(r.stderr.strip()[:300])
    return r.stdout.strip() if out else None


rep = sql(f"select id from users where email='{ACCOUNT}'", True)
if not rep:
    sys.exit("no such account: " + ACCOUNT)
backup = os.path.join(STATE, "account_backup.json")
if not os.path.exists(backup):
    sys.exit("no backup found, so the account's profile is left as it is; nothing removed")
snap = json.load(open(backup))
p = snap["profile"]

# the conversations first (messages live in MongoDB, keyed by match)
matches = sql(f"select id from matches where user1_id in (select id from users where email like '%@{DOMAIN}') or user2_id in (select id from users where email like '%@{DOMAIN}')", True).split()
if matches:
    mongo = [l.split("=", 1)[1].strip() for l in open(os.path.join(HERE, "..", "..", "..", ".env"), encoding="utf-8") if l.startswith("MONGO_URL=")][0]
    ids = ",".join(f'"{m}"' for m in matches)
    subprocess.run(["docker", "exec", "dating-app-mongo-1", "mongosh", mongo, "--quiet", "--eval", f'db.getCollection("chat_messages").deleteMany({{match_id: {{$in: [{ids}]}}}})'], capture_output=True)

sql("delete from hotels where name like '%(demo)'")
sql(f"delete from groups where created_by in (select id from users where email like '%@{DOMAIN}')")
sql(f"delete from users where email like '%@{DOMAIN}'")  # likes, matches, invitations, gifts, follows go with them


def lit(v):
    return "NULL" if v is None else "'" + str(v).replace("'", "''") + "'"


tags = "ARRAY[" + ",".join(lit(t) for t in (p.get("tags") or [])) + "]::text[]"
sql(f"update profiles set bio={lit(p.get('bio'))}, intro={lit(p.get('intro'))}, looking_for={lit(p.get('looking_for'))}, mood={lit(p.get('mood'))}, tags={tags}, photos='{json.dumps(p.get('photos') or [])}'::jsonb where user_id='{rep}'")
sql(f"delete from profile_details where user_id='{rep}'")
sql(f"delete from profile_prompts where user_id='{rep}'")
for r in json.loads(snap.get("prompts") or "[]"):
    sql(f"insert into profile_prompts (user_id, slot, prompt_key, answer) values ('{rep}',{r['slot']},{lit(r['prompt_key'])},{lit(r['answer'])})")
if snap.get("details"):
    d = json.loads(snap["details"])
    cols = [c for c in d if c not in ("user_id", "updated_at") and d[c] is not None]
    vals = []
    for c in cols:
        v = d[c]
        vals.append("ARRAY[" + ",".join(lit(x) for x in v) + "]" if isinstance(v, list) else lit(v))
    sql(f"insert into profile_details (user_id, {', '.join(cols)}) values ('{rep}', {', '.join(vals)})")
print("demo data removed; the account's profile is back as it was")
