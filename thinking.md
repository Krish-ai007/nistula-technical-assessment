# Part 3 — Thinking Question

## The Scenario
It is 3am. A guest at Villa B1 sends a WhatsApp message:
> "There is no hot water and we have guests arriving for breakfast in 4 hours. This is unacceptable. I want a refund for tonight."

---

## Question A — The Immediate Response

**The AI message sent within 60 seconds:**

> Hi [Guest Name], I'm so sorry — this is absolutely not acceptable and I completely understand your frustration, especially with guests arriving in a few hours.
>
> I've flagged this as urgent right now. Our caretaker has been alerted and will call you within the next 15 minutes to resolve the hot water issue immediately.
>
> I want to assure you this will be sorted well before your breakfast. We'll follow up on the refund request first thing in the morning — that conversation is not forgotten.
>
> — The Nistula Team

**Why this wording:** The reply leads with empathy rather than explanation, because at 3am a guest in distress needs to feel heard first. It gives a concrete commitment (15 minutes, a callback) rather than a vague "we'll look into it" — vagueness at 3am turns frustration into rage. The refund is acknowledged but not promised, keeping the company's options open while not dismissing the guest.

---

## Question B — The System Design

Beyond sending the message, the platform should trigger the following in parallel:

**Immediate (< 60 seconds):**
- Classify as `complaint`, set `action = escalate` — skip auto-send queue entirely
- Create an escalation ticket tagged `URGENT` + `maintenance` + `hot_water`
- Send a push notification + SMS to the on-call caretaker with the guest's name, villa, and issue
- Send an alert to the duty manager's phone (WhatsApp + SMS, both channels)
- Log the full event: timestamp, message text, AI confidence (expected ~0.50 for complaints), action taken

**Within 5 minutes:**
- If the caretaker has not acknowledged the alert → re-send to backup caretaker
- Update the conversation status to `escalated` in the dashboard so any agent who opens it sees the urgency immediately

**If no human responds within 30 minutes:**
- Automatically send a follow-up message to the guest: *"Our team is on their way to resolve this. We apologise for the delay in reaching you — someone will be with you very shortly."*
- Escalate the ticket to the next level (property manager / owner)
- Send an email alert to the Nistula operations email with full context

**Morning:**
- Flag the conversation for manager review to handle the refund request
- Attach the full incident log to the reservation record

---

## Question C — The Learning

If this is the third hot water complaint at Villa B1 in two months, the system has already failed twice at the prevention layer. The data exists — it just hasn't been acted on.

**What the system should do now:**
- Auto-tag this complaint in the pattern detection log: `villa-b1` + `hot_water` = 3 occurrences in 60 days
- Trigger a maintenance alert to the property manager: *"Hot water complaints at Villa B1 have crossed the recurrence threshold (3 in 60 days). Maintenance inspection required before next check-in."*
- Block auto-approval of the next booking at Villa B1 until a maintenance sign-off is logged

**What I would build to prevent a fourth complaint:**

1. **Recurring maintenance scheduler** — After the first complaint, automatically schedule a hot water system check before the next check-in. After the third, make it mandatory and block the booking calendar until it's marked complete.

2. **Pre-departure checklist** — Caretaker completes a digital checklist 2 hours before every check-in (hot water ✓, AC ✓, pool pump ✓). This checklist is logged in the system. If it's not submitted, the duty manager is notified before the guest arrives.

3. **Pattern dashboard** — A simple view showing recurring issue types by property over 30/60/90 days. Not an AI feature — just a sorted list. The goal is to make patterns visible to humans who can act on them, not to automate the fix.

The core insight is that reactive messaging (3am apologies) is a symptom of a broken maintenance loop. The right fix is not a better AI reply — it is making the caretaker's pre-check-in inspection non-optional and giving the operations team one clear place to see which properties are trending toward complaints.