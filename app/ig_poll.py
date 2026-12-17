"""Instagram'ni SERVERSIZ tekshirish: bir marta ishga tushadi, yangi komentlar va direktlarga javob beradi.

GitHub Actions har 10 daqiqada shuni ishga tushiradi (.github/workflows/instagram.yml).
Webhook, HTTPS, server, ma'lumotlar bazasi kerak emas:
  - komentga javob berilganmi -> komentning javoblarida bizning javobimiz bormi, shunga qaraydi
  - direktga javob berilganmi -> suhbatdagi oxirgi xabar kimniki, shunga qaraydi

Sinash (hech narsa yubormaydi, faqat ko'rsatadi):
  DRY_RUN=true python -m app.ig_poll
"""
import asyncio
import logging
import os
from datetime import datetime, timedelta, timezone

from . import ai, config, db
from .platforms import instagram, telegram

log = logging.getLogger("ig_poll")
DRY_RUN = config.flag("DRY_RUN")
MAX_AGE = timedelta(hours=float(os.getenv("MAX_AGE_HOURS", "24")))
MEDIA_LIMIT = int(os.getenv("MEDIA_LIMIT", "10"))
stats = {"comments": 0, "dms": 0, "sent": 0, "escalated": 0, "ignored": 0}


def _fresh(ts: str | None) -> bool:
    if not ts:
        return False
    t = datetime.strptime(ts, "%Y-%m-%dT%H:%M:%S%z")
    return datetime.now(timezone.utc) - t < MAX_AGE


async def _act(kind: str, author: str, text: str, history: list[dict], context: str, send):
    stats["dms" if kind == "dm" else "comments"] += 1
    draft = await ai.draft_reply("instagram", kind, author, text, history, context)
    action, reply = draft["action"], draft["reply"].strip()
    tag = "DIREKT" if kind == "dm" else "KOMENT"
    print(f"\n[{tag}] @{author}: {text}\n  -> {action}: {reply or '-'}  ({draft['reason']})")
    if action == "ignore" or (action == "reply" and not reply):
        stats["ignored"] += 1
        return
    if action == "escalate":
        stats["escalated"] += 1
        if config.TELEGRAM_BOT_TOKEN and config.OWNER_TELEGRAM_ID and not DRY_RUN:
            await telegram.notify_owner(
                f"⚠️ Instagram {tag.lower()} — sizning javobingiz kerak\n@{author}: «{text}»\n"
                f"Sabab: {draft['reason']}" + (f"\nAI taklifi: {reply}" if reply else "")
            )
        return
    if DRY_RUN:
        return
    await send(reply)
    stats["sent"] += 1


async def check_comments(me: dict):
    media = await instagram.req("GET", f"{me['user_id']}/media", params={
        "fields": "id,caption,timestamp", "limit": MEDIA_LIMIT,
    })
    for m in media.get("data", []):
        comments = await instagram.req("GET", f"{m['id']}/comments", params={
            "fields": "id,text,timestamp,username,from,replies{username,from}", "limit": 50,
        })
        for c in comments.get("data", []):
            author = c.get("username") or (c.get("from") or {}).get("username", "")
            if author == me["username"] or not _fresh(c.get("timestamp")):
                continue
            replies = (c.get("replies") or {}).get("data", [])
            if any(r.get("username") == me["username"] for r in replies):
                continue  # allaqachon javob berilgan
            cid = c["id"]
            await _act("comment", author, c.get("text", ""), [{"direction": "in", "text": c.get("text", "")}],
                       f"Post matni: {(m.get('caption') or '')[:400]}",
                       lambda t, cid=cid: instagram.reply_comment(cid, t))


async def check_dms(me: dict):
    convs = await instagram.req("GET", "me/conversations", params={
        "platform": "instagram", "fields": "updated_time,messages.limit(10){message,from,created_time}",
    })
    for conv in convs.get("data", []):
        msgs = (conv.get("messages") or {}).get("data", [])  # yangi -> eski
        if not msgs:
            continue
        last = msgs[0]
        sender = last.get("from") or {}
        if sender.get("id") in (me["user_id"], me.get("id")) or sender.get("username") == me["username"]:
            continue  # oxirgi xabar bizniki -> javob berilgan
        if not _fresh(last.get("created_time")):
            continue  # Instagram 24 soatdan eski suhbatga javob berishga ruxsat bermaydi
        history = [
            {"direction": "out" if (x.get("from") or {}).get("username") == me["username"] else "in",
             "text": x.get("message") or "[rasm/video]"}
            for x in reversed(msgs)
        ]
        rid = sender["id"]
        await _act("dm", sender.get("username", rid), last.get("message") or "[rasm/video yubordi]",
                   history, "", lambda t, rid=rid: instagram.send_dm(rid, t))


async def run():
    db.init()
    try:
        me = await instagram.req("GET", "me", params={"fields": "user_id,username"})
    except RuntimeError as e:
        raise SystemExit(f"❌ Instagram token ishlamadi. IG_ACCESS_TOKEN ni tekshiring "
                         f"(IGAA... bilan boshlanadigan, 'API setup with Instagram login' bo'limidagi token).\n{e}")
    config.IG_USER_ID = me["user_id"]
    print(f"Instagram: @{me['username']} (id {me['user_id']}){'  [DRY_RUN — hech narsa yuborilmaydi]' if DRY_RUN else ''}")
    for step in (check_comments, check_dms):
        try:
            await step(me)
        except Exception as e:
            log.error("%s xatosi: %s", step.__name__, e)
    print(f"\nNatija: {stats}")


if __name__ == "__main__":
    logging.basicConfig(level=logging.WARNING, format="%(levelname)s %(name)s: %(message)s")
    asyncio.run(run())
