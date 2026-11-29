# Vacation Bidding App: Proposal

Nov 28, 2026 · @Asa

## Summary

A small web app that runs annual vacation bidding in seniority order, so nobody has to be at work to take their turn. Each person is notified when they are up, picks their days on their phone, the manager approves, and the next person is notified automatically.

It replaces a paper binder process that Dash's unit starts every March and that takes about two months to get through everyone. The idea came from Dash, who works under this process today. The first goal is a working pilot on Dash's unit; the second is to see whether privately owned skilled nursing facilities would pay for it.

## The problem

Vacation bidding is slow because every step needs a specific person to be physically at work. Today it runs like this:

- Each person gets a set number of vacation days based on seniority.
- The most senior person writes their requested days in a binder.
- The manager reviews and approves them.
- Only then can the next person in seniority order go.

Each handoff waits on someone's next shift, and on the manager's. Across a whole unit that adds up to roughly two months, starting in March. It costs staff a long wait to know their time off, and it costs the manager extra work, sometimes extra trips in. According to Dash, many hospitals run bidding the same way.

## The solution

Keep the exact same rules, and remove the binder and the need to be on site. The app holds the seniority list, each person's day allotment, and a shared calendar of what has already been taken.

- **Same process, no new policy.** Seniority order and manager approval stay as they are, which makes it easy to adopt.
- **Turns happen anywhere.** A text or email says "you're up" with a link; the person bids from their phone.
- **Approval is one tap.** The manager sees the request against the calendar and approves or sends it back.
- **The queue moves itself.** Approval immediately notifies the next person, with no one chasing anyone.
- **Everyone can see where things stand.** Who is up, how many people are ahead of you, and which days are already gone.

## How a bidding round works

1. **Setup.** The manager enters the staff list, seniority order, each person's day allotment, and how many people can be off on the same day.
2. **Open.** The manager opens the round. The most senior person is notified.
3. **Bid.** That person sees the calendar with unavailable days marked, picks up to their allotment, and submits.
4. **Review.** The manager is notified and approves, or sends it back with a note for the person to revise.
5. **Advance.** On approval the days lock in and the next person is notified.
6. **Timeout.** If someone does not bid within a set window, the app reminds them, then lets the manager skip them so the queue keeps moving. They can still bid later from what is left.
7. **Close.** When the last person is approved, the manager exports the final calendar.

## Users and features

Version 1 has two kinds of user, and the manager profile does all the setup.

| Role | What they do in the app |
| --- | --- |
| Manager | Enters staff, seniority and allotments; sets daily off limits and blackout dates; opens the round; approves or returns bids; skips or reorders when needed; exports the result |
| Staff | Gets notified on their turn; sees available days; submits a bid; sees their place in the queue and their approved days |

What version 1 needs to include:

- Manager setup screens, with staff import from a spreadsheet
- Sign-in by emailed or texted link, so staff have no password to manage
- Calendar showing taken and capped days
- Bid submission that enforces the person's allotment
- Approve or return with a note
- Text and email notifications, plus reminders
- Turn timeout with manager skip
- A log of who bid and who approved what, and when
- Export of the final calendar to a spreadsheet or PDF

## Out of scope for version 1

The app does one job, the annual bid. These stay out until the pilot proves the core:

- Integration with timekeeping or payroll systems
- Shift scheduling, shift swaps and day-to-day time-off requests
- Multiple units or facilities under one account
- Native phone apps; a mobile-friendly website is enough
- Any patient information, which the app never needs

## Market

The realistic buyer is a privately owned skilled nursing facility, not a large hospital. This is Dash's read from inside the industry, and it has not been tested with any buyer yet.

| Segment | Fit | Why |
| --- | --- | --- |
| Privately owned skilled nursing facilities | Best | The manager personally absorbs the extra work and trips in, and one owner can say yes |
| Dash's own unit | Pilot, not revenue | Real users and a real bidding round to prove it works |
| Large hospital systems | Poor | Timekeeping is already handled by a large vendor, and this is a quality-of-life fix that nobody there has budget to buy |

Pricing is undecided. A flat yearly fee per facility fits a tool that is used once a year. Before any sales effort, check whether the scheduling software these facilities already use has a bidding feature.

## Build plan and pilot

The natural deadline is the next bidding round, which starts in March 2027. That leaves about three months.

1. **Confirm the rules (December).** Dash answers the open questions below so the app matches how bidding really works.
2. **Build the prototype (December to January).** The core loop first: setup, bid, approve, advance, notify. The build itself is small.
3. **Dry run (February).** A handful of coworkers run a fake round to find confusing screens and missed rules.
4. **Pilot (March 2027).** Dash's unit runs the real bid in the app, if the manager agrees, with the binder as a fallback.
5. **Decide (after the pilot).** Compare how long the round took against the usual two months, then decide whether to pitch skilled nursing facilities.

The pilot succeeds if the round finishes in a fraction of the usual time and the manager would choose to use it again.

## Risks and open questions

The biggest risk is permission, not software: a manager or hospital may not allow an unofficial tool for an official process.

- **Permission.** The pilot needs the manager's agreement, and possibly the hospital's.
- **Written rules.** Bidding rules may be set by policy or a union contract. The app has to follow them exactly.
- **Employee data.** The app stores names, contact details and seniority. That is not patient data, but it still needs care.
- **Low willingness to pay.** It saves time once a year, so the price ceiling is low.

Questions for Dash before building:

- [ ] How many people bid in one round on your unit?
- [ ] How is the day allotment set for each seniority level?
- [ ] How many people can be off on the same day, and does it vary by role or shift?
- [ ] Is it one pass through the list, or several passes with a limit per pass?
- [ ] Are there blackout dates or special rules for holidays?
- [ ] On what grounds does the manager reject a bid, and what happens next?
- [ ] What happens today when someone is out when their turn comes?
- [ ] How are seniority ties broken?
- [ ] Would your manager be open to trying this in March?
