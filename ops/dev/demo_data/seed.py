"""Demo data for a test account (default reporter@example.test), local dev database only.

Creates ten members at @dummy.example.test with photos, bios, status lines, details and
prompts; likes, matches, group invitations, a hotel stay with guests and a board, gifts and
followers for the phone account. Re-runnable: it clears its own members first. A backup of
the phone account's profile is written once, before anything changes. See unseed_dummy.py.
"""
import io, json, math, os, random, secrets, subprocess, sys, urllib.error, urllib.request, uuid
from PIL import Image, ImageDraw, ImageFilter

API = "http://127.0.0.1:8080"
HERE = os.path.dirname(os.path.abspath(__file__))
PW = os.environ.get("DEMO_PW") or sys.exit("set DEMO_PW to a throwaway password for the demo members")
DOMAIN = "dummy.example.test"
STATE = os.path.join(HERE, ".state")  # backups of the account being filled; not committed
os.makedirs(STATE, exist_ok=True)
ACCOUNT = os.environ.get("DEMO_ACCOUNT", "reporter@example.test")


def sql(q, out=False):
    r = subprocess.run(["docker", "exec", "dating-app-postgres-1", "psql", "-U", "connectme", "-d", "connectme", "-At", "-v", "ON_ERROR_STOP=1", "-c", q], capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError(r.stderr.strip()[:300] + "\n  in: " + q[:160])
    return r.stdout.strip() if out else None


def call(method, path, body=None, token=None, raw=None, headers=None):
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    h = {"Content-Type": "application/json"} if raw is None and body is not None else {}
    if headers:
        h.update(headers)
    if token:
        h["Authorization"] = "Bearer " + token
    h["X-Forwarded-For"] = f"10.{secrets.randbelow(255)}.{secrets.randbelow(255)}.{secrets.randbelow(255)}"
    req = urllib.request.Request(API + path, data=data, method=method, headers=h)
    import time
    for attempt in range(6):
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                b = r.read()
                return r.status, (json.loads(b) if b else None)
        except urllib.error.HTTPError as e:
            b = e.read()
            try:
                return e.code, json.loads(b)
            except Exception:
                return e.code, b.decode(errors="replace")[:200]
        except (ConnectionError, urllib.error.URLError, OSError):
            # the server drops connections when one address sends too much: wait and try again
            print("  (connection dropped, waiting 20 s)")
            time.sleep(20)
    raise RuntimeError("the server kept refusing: " + method + " " + path)


# ---------------------------------------------------------------- photos
PALETTES = [
    ((255, 167, 127), (236, 94, 142)), ((60, 90, 140), (150, 190, 230)), ((200, 150, 110), (90, 60, 80)),
    ((40, 120, 100), (220, 200, 140)), ((120, 80, 160), (240, 170, 200)), ((210, 120, 70), (60, 40, 70)),
    ((70, 130, 170), (240, 220, 190)), ((150, 60, 80), (250, 190, 120)), ((50, 80, 60), (190, 220, 170)),
    ((90, 90, 130), (250, 200, 160)),
]


def portrait(pal, variant, seed):
    rnd = random.Random(seed * 31 + variant)
    w, h = 800, 1000
    c1, c2 = pal if variant != 1 else (pal[1], pal[0])
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        t = y / h
        for x in range(w):
            u = x / w
            k = t * 0.7 + u * 0.3
            px[x, y] = tuple(int(c1[i] * (1 - k) + c2[i] * k) for i in range(3))
    d = ImageDraw.Draw(img, "RGBA")
    if variant == 0:  # a figure
        d.ellipse((w * 0.32, h * 0.2, w * 0.68, h * 0.46), fill=(255, 255, 255, 70))
        d.ellipse((w * 0.18, h * 0.5, w * 0.82, h * 1.15), fill=(255, 255, 255, 55))
    elif variant == 1:  # a horizon and a sun
        d.ellipse((w * 0.55, h * 0.18, w * 0.85, h * 0.18 + w * 0.3), fill=(255, 255, 255, 90))
        d.rectangle((0, h * 0.62, w, h), fill=(0, 0, 0, 55))
        for i in range(5):
            y = h * (0.66 + i * 0.07)
            d.line((0, y, w, y + rnd.randint(-20, 20)), fill=(255, 255, 255, 40), width=3)
    else:  # soft circles
        for _ in range(7):
            r = rnd.randint(70, 240)
            x, y = rnd.randint(0, w), rnd.randint(0, h)
            d.ellipse((x - r, y - r, x + r, y + r), fill=(255, 255, 255, rnd.randint(25, 60)))
    img = img.filter(ImageFilter.GaussianBlur(5))
    out = io.BytesIO()
    img.save(out, "JPEG", quality=88)
    return out.getvalue()


def multipart(data):
    b = "----" + uuid.uuid4().hex
    body = (f"--{b}\r\nContent-Disposition: form-data; name=\"photo\"; filename=\"p.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n").encode() + data + f"\r\n--{b}--\r\n".encode()
    return body, {"Content-Type": f"multipart/form-data; boundary={b}"}


# ---------------------------------------------------------------- people
PEOPLE = [
    # key, name, gender, age, intro, status, tags, details, prompts, distance m, bearing
    ("amara", "Amara", "woman", 28, "Architect by day, ceramics by night.", "Free this weekend", ["ceramics", "architecture", "coffee"],
     dict(height_cm=168, job_title="Architect", education="master", hometown="Lagos", zodiac="libra", goal="long_term", kids="open", drinking="social", exercise="sometimes", pets="cat", languages=["en", "zh"]),
     [("perfect_sunday", "Farmers market, then a long lunch that turns into dinner."), ("green_flag", "Someone who is kind to waiters.")], 1200, 40),
    ("leo", "Leo", "man", 31, "Chef who is always testing a new ramen broth.", "Up for a coffee", ["cooking", "ramen", "running"],
     dict(height_cm=182, job_title="Chef", education="trade", hometown="Osaka", zodiac="leo", goal="long_term", kids="want", drinking="social", exercise="often", pets="dog", languages=["en", "ja"]),
     [("comfort_food", "My grandmother's miso soup, no contest."), ("date_idea", "Cook together, then argue about the seasoning.")], 2600, 110),
    ("sofia", "Sofia", "woman", 27, "Marine biologist. Yes, I will tell you about octopuses.", "Out tonight", ["diving", "octopuses", "film"],
     dict(height_cm=165, job_title="Marine biologist", education="doctorate", hometown="Lisbon", zodiac="gemini", goal="figuring_out", kids="unsure", drinking="social", exercise="often", pets="none", languages=["en", "pt", "es"]),
     [("geek_out", "How octopuses solve puzzles and why they dream."), ("best_trip", "A research boat off the Azores. Zero signal, perfect.")], 3900, 200),
    ("marcus", "Marcus", "man", 34, "Jazz pianist, terrible at small talk.", "Just here to chat", ["jazz", "piano", "vinyl"],
     dict(height_cm=185, job_title="Musician", education="bachelor", hometown="New Orleans", zodiac="virgo", goal="long_term", kids="open", drinking="social", exercise="sometimes", pets="cat", languages=["en", "fr"]),
     [("song_on_repeat", "Anything by Bill Evans, mostly Peace Piece."), ("unpopular_opinion", "Live music is better with the phones away.")], 5200, 300),
    ("yuki", "Yuki", "woman", 29, "Illustrator. Will draw you as a houseplant.", "Travelling", ["drawing", "plants", "tea"],
     dict(height_cm=160, job_title="Illustrator", education="bachelor", hometown="Kyoto", zodiac="cancer", goal="short_term", kids="dont_want", drinking="never", exercise="sometimes", pets="cat", languages=["en", "ja"]),
     [("simple_pleasure", "The first sip of tea when it is still too hot."), ("hidden_talent", "I can draw a decent horse with my eyes closed.")], 700, 250),
    ("daniel", "Daniel", "man", 32, "Paramedic, climber, early riser.", "Busy this week", ["climbing", "hiking", "photography"],
     dict(height_cm=178, job_title="Paramedic", education="college", hometown="Cape Town", zodiac="aries", goal="casual", kids="open", drinking="social", exercise="often", pets="dog", languages=["en"]),
     [("weekend_plan", "On a rock somewhere, or asleep after one."), ("morning_person", "Morning person, sorry.")], 8300, 15),
    ("priya", "Priya", "woman", 26, "Pastry chef. Everything is better with cardamom.", "Free this weekend", ["baking", "cardamom", "yoga"],
     dict(height_cm=163, job_title="Pastry chef", education="trade", hometown="Mumbai", zodiac="taurus", goal="long_term", kids="want", drinking="social", exercise="sometimes", pets="none", languages=["en", "hi"]),
     [("comfort_food", "Warm gulab jamun at midnight."), ("little_thing", "A kitchen that smells like bread.")], 1900, 330),
    ("omar", "Omar", "man", 30, "Data nerd with a motorbike and a plan to see everything.", "Up for a coffee", ["motorbikes", "maps", "football"],
     dict(height_cm=180, job_title="Data scientist", education="master", hometown="Cairo", zodiac="sagittarius", goal="figuring_out", kids="open", drinking="never", exercise="often", pets="none", languages=["en", "ar"]),
     [("dream_trip", "The Pamir Highway, on two wheels."), ("learning", "Portuguese. Slowly and badly.")], 11200, 160),
    ("elena", "Elena", "woman", 33, "Midwife and amateur astronomer.", "Out tonight", ["stars", "hiking", "books"],
     dict(height_cm=170, job_title="Midwife", education="bachelor", hometown="Athens", zodiac="pisces", goal="long_term", kids="have", drinking="social", exercise="sometimes", pets="dog", languages=["en", "el"]),
     [("perfect_sunday", "A hill, a thermos and a very clear sky."), ("green_flag", "Curiosity about everything.")], 6400, 80),
    ("theo", "Theo", "man", 28, "Bookshop owner. I will recommend you something.", "Just here to chat", ["books", "poetry", "tea"],
     dict(height_cm=176, job_title="Bookseller", education="master", hometown="Dublin", zodiac="capricorn", goal="friends", kids="unsure", drinking="social", exercise="never", pets="cat", languages=["en", "es"]),
     [("won_over_by", "Hand me a book you love and tell me why."), ("fun_fact", "I have read the same novel four times.")], 14800, 275),
]


def offset(lat, lng, meters, bearing):
    d = meters / 6371000.0
    b = math.radians(bearing)
    la1, lo1 = math.radians(lat), math.radians(lng)
    la2 = math.asin(math.sin(la1) * math.cos(d) + math.cos(la1) * math.sin(d) * math.cos(b))
    lo2 = lo1 + math.atan2(math.sin(b) * math.sin(d) * math.cos(la1), math.cos(d) - math.sin(la1) * math.sin(la2))
    return math.degrees(la2), math.degrees(lo2)


def main():
    # --- backup the phone account's profile, once ---------------------------------------
    REP = sql(f"select id from users where email='{ACCOUNT}'", True)
    assert REP, "no such account: " + ACCOUNT
    bk = os.path.join(STATE, "account_backup.json")
    if not os.path.exists(bk):
        snap = {
            "profile": json.loads(sql(f"select row_to_json(p) from profiles p where user_id='{REP}'", True)),
            "details": sql(f"select row_to_json(d) from profile_details d where user_id='{REP}'", True) or None,
            "prompts": sql(f"select coalesce(json_agg(row_to_json(x)), '[]'::json) from (select slot, prompt_key, answer from profile_prompts where user_id='{REP}' order by slot) x", True),
        }
        json.dump(snap, open(bk, "w"), indent=1)
        print("backed up the phone account's profile")
    lat = float(sql(f"select ST_Y(location::geometry) from profiles where user_id='{REP}'", True))
    lng = float(sql(f"select ST_X(location::geometry) from profiles where user_id='{REP}'", True))

    # Registering is limited to 10 an hour, so an earlier run's members are kept unless --reset is given.
    have = int(sql(f"select count(*) from users where email like '%@{DOMAIN}'", True))
    # --- clear any earlier run ----------------------------------------------------------
    demo_hotels = "select id from hotels where name like '%(demo)'"
    sql(f"delete from hotel_board_posts where hotel_id in ({demo_hotels})")
    sql(f"delete from hotel_checkins where hotel_id in ({demo_hotels})")
    sql(f"delete from hotels where name like '%(demo)'")
    sql(f"delete from groups where created_by in (select id from users where email like '%@{DOMAIN}')")

    ids, tokens, refs = {}, {}, {}
    for n, (key, name, gender, age, intro, status, tags, details, prompts, dist, bearing) in enumerate(PEOPLE):
        email = f"{key}@{DOMAIN}"
        dob = f"{2026 - age}-0{1 + n % 9}-1{n % 9}"
        done = sql(f"select count(*) from users u join profiles p on p.user_id=u.id where u.email='{email}' and jsonb_array_length(p.photos)>=3 and p.onboarded_at is not null", True) == "1"
        if done and "--reset" not in sys.argv:
            st, r = call("POST", "/auth/login", {"email": email, "password": PW})
            assert st == 200, (key, "login", st, r)
            tokens[key] = r["access_token"]
            ids[key] = sql(f"select id from users where email='{email}'", True)
            refs[key] = sql(f"select public_ref from profiles where user_id='{ids[key]}'", True)
            print("member kept:", name)
            continue
        sql(f"delete from users where email='{email}'")
        st, r = call("POST", "/auth/register", {"email": email, "password": PW, "date_of_birth": dob})
        assert st in (200, 201, 204), (key, st, r)
        sql(f"update users set is_verified=true where email='{email}'")
        st, r = call("POST", "/auth/login", {"email": email, "password": PW})
        assert st == 200, (key, st, r)
        tok = r["access_token"]
        tokens[key] = tok
        st, me = call("PATCH", "/users/me", {"display_name": name, "bio": intro + " " + prompts[0][1], "intro": intro, "mood": status, "gender": gender, "looking_for": "everyone", "tags": tags}, tok)
        assert st == 200, (key, "profile", st, me)
        refs[key] = me["ref"]
        ids[key] = sql(f"select id from users where email='{email}'", True)
        la, lo = offset(lat, lng, dist, bearing)
        st, r = call("PUT", "/users/me/location", {"lat": la, "lng": lo}, tok)
        assert st in (200, 204), (key, "location", st, r)
        st, r = call("PUT", "/users/me/details", details, tok)
        assert st in (200, 204), (key, "details", st, r)
        st, r = call("PUT", "/users/me/prompts", {"prompts": [{"key": k, "answer": a} for k, a in prompts]}, tok)
        if st not in (200, 204):
            st, r = call("PUT", "/users/me/prompts", [{"key": k, "answer": a} for k, a in prompts], tok)
        assert st in (200, 204), (key, "prompts", st, r)
        for v in range(3):
            body, h = multipart(portrait(PALETTES[n % len(PALETTES)], v, n))
            st, r = call("POST", "/users/me/photos", raw=body, token=tok, headers=h)
            assert st in (200, 201), (key, "photo", st, r)
        call("POST", "/users/me/onboarded", token=tok)
        print("member ready:", name)

    # --- the phone account: photos moved from one member's spare uploads, plus a fuller profile
    donor = "amara"
    for v in range(3):
        body, h = multipart(portrait(PALETTES[3], v, 99))
        st, r = call("POST", "/users/me/photos", raw=body, token=tokens[donor], headers=h)
        assert st in (200, 201), ("donor photo", st, r)
    photos = json.loads(sql(f"select photos from profiles where user_id='{ids[donor]}'", True))
    moved, kept = photos[-3:], photos[:-3]
    sql(f"update profiles set photos='{json.dumps(kept)}'::jsonb where user_id='{ids[donor]}'")
    sql(f"update profiles set photos='{json.dumps(moved)}'::jsonb, bio='Reporter by trade, wanderer by weekend. I test things so you do not have to.', intro='Always on the way to somewhere new.', looking_for='everyone', tags=ARRAY['travel','coffee','film','hiking'], onboarded_at=coalesce(onboarded_at, now()) where user_id='{REP}'")
    sql(f"delete from profile_details where user_id='{REP}'")
    sql(f"insert into profile_details (user_id, height_cm, job_title, education, hometown, zodiac, goal, kids, drinking, exercise, pets, languages) values ('{REP}', 170, 'Reporter', 'bachelor', 'Guangzhou', 'capricorn', 'long_term', 'open', 'social', 'sometimes', 'dog', ARRAY['en','zh'])")
    sql(f"delete from profile_prompts where user_id='{REP}'")
    sql(f"insert into profile_prompts (user_id, slot, prompt_key, answer) values ('{REP}',1,'best_trip','A night train with strangers and a shared bag of oranges.'),('{REP}',2,'perfect_sunday','Slow breakfast, a long walk, and an unplanned dinner.'),('{REP}',3,'looking_for','Someone curious who laughs easily.')")
    print("phone account: photos, bio, details and prompts added")

    def uid(k):
        return ids[k]

    # --- likes: four members like the phone account (its Likes you tab) -----------------
    for k in ["priya", "daniel", "elena", "theo"]:
        sql(f"insert into swipes (actor_id, target_id, action) values ('{uid(k)}','{REP}','like') on conflict do nothing")

    # --- matches: three members the phone account matched with --------------------------
    for k, score, why in [("amara", 86, ["Both love coffee", "Similar goals"]), ("leo", 79, ["Both enjoy cooking", "Open to kids"]), ("sofia", 72, ["Both love film", "Curious minds"])]:
        a, b = sorted([uid(k), REP])
        sql(f"insert into swipes (actor_id, target_id, action) values ('{uid(k)}','{REP}','like'),('{REP}','{uid(k)}','like') on conflict do nothing")
        sql(f"insert into matches (user1_id, user2_id, status, mode, origin, style, compat_score, compat_reasons, scored_at) values ('{a}','{b}','matched','open','swipe','chat',{score},'{json.dumps(why)}'::jsonb, now()) on conflict do nothing")

    # --- groups: two invitations and one the phone account has joined ---------------------
    def group(key_owner, name, typ, activity, size, members, invite_rep=True, join_rep=False):
        la, lo = offset(lat, lng, 3000, 90)
        gid = sql(f"insert into groups (name, type, activity, created_by, target_size, location, status, description) values ('{name}','{typ}','{activity}','{uid(key_owner)}',{size}, ST_SetSRID(ST_MakePoint({lo},{la}),4326)::geography,'open','') returning id", True).splitlines()[0]
        sql(f"insert into group_members (group_id, user_id, role) values ('{gid}','{uid(key_owner)}','owner')")
        for m in members:
            sql(f"insert into group_members (group_id, user_id, role) values ('{gid}','{uid(m)}','member')")
        if join_rep:
            sql(f"insert into group_members (group_id, user_id, role) values ('{gid}','{REP}','member')")
        if invite_rep:
            sql(f"insert into group_invites (group_id, inviter_id, invitee_id, status) values ('{gid}','{uid(key_owner)}','{REP}','pending')")
        return gid

    group("marcus", "Friday dinner crew", "group", "dinner", 4, ["yuki", "daniel"])
    group("omar", "Sunday hike up Baiyun", "group", "hiking", 5, ["elena"])
    group("theo", "Live jazz night", "group", "concert", 3, ["marcus"], invite_rep=False, join_rep=True)
    print("groups: 2 invitations, 1 joined")

    # --- a hotel stay with guests, a board and a drink ----------------------------------
    hid = sql(f"insert into hotels (name, address, geofence) values ('The Pearl River Hotel (demo)', 'Demo street 1', ST_Buffer(ST_SetSRID(ST_MakePoint({lng},{lat}),4326)::geography, 700)) returning id", True).splitlines()[0]
    chk = {}
    for k, mood in [("sofia", "company"), ("leo", "business"), ("priya", "company"), ("omar", "guide"), ("amara", "company")]:
        chk[k] = sql(f"insert into hotel_checkins (user_id, hotel_id, auto_delete_at, traveler_mood) values ('{uid(k)}','{hid}', now() + interval '3 days','{mood}') returning id", True).splitlines()[0]
    chk["rep"] = sql(f"insert into hotel_checkins (user_id, hotel_id, auto_delete_at, traveler_mood) values ('{REP}','{hid}', now() + interval '3 days','company') returning id", True).splitlines()[0]
    for k, msg in [("sofia", "Anyone up for a late swim?"), ("omar", "Happy to show first-timers around the old town tomorrow."), ("leo", "Found a great noodle place two streets away. Join me?"), ("priya", "Rooftop sunset at 6, bring a friend.")]:
        sql(f"insert into hotel_board_posts (hotel_id, checkin_id, user_id, message) values ('{hid}','{chk[k]}','{uid(k)}','{msg}')")
    sql(f"insert into hotel_drinks (checkin_id, from_id, to_id) values ('{chk['sofia']}','{uid('sofia')}','{REP}')")
    print("hotel stay with 5 guests, a board and a drink")

    # --- gifts and followers -------------------------------------------------------------
    for k, gift, coins in [("amara", "rose", 10), ("leo", "drink", 15), ("sofia", "champagne", 50), ("priya", "rose", 10)]:
        sql(f"insert into gifts_sent (from_user, to_user, gift_id, coins) values ('{uid(k)}','{REP}','{gift}',{coins})")
    for k in ["amara", "leo", "marcus", "yuki", "elena"]:
        sql(f"insert into follows (follower_id, followee_id) values ('{uid(k)}','{REP}') on conflict do nothing")
    for k in ["amara", "sofia"]:
        sql(f"insert into follows (follower_id, followee_id) values ('{REP}','{uid(k)}') on conflict do nothing")
    print("gifts and followers added")

    json.dump({"ids": ids, "refs": refs, "hotel": hid}, open(os.path.join(STATE, "demo_state.json"), "w"), indent=1)
    print("done")


main()
