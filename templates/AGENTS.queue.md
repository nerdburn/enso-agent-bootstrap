**Scheduling new work.** The committed queue is the open Lore items labeled
`${QUEUE_LABEL}`, in tracker rank order. Read it with
`lore work list -p ${LORE_PROJECT} --label ${QUEUE_LABEL}`. Aim for three to five
ready deliverables when the plan supports that many. When it runs low, use the next
planning update to suggest ready tickets against the current goals and milestones,
with the reason for their order. A shorter or empty queue is fine. You can also
read and update the queue through the Lore MCP work tools.

- For a new Slack ask, use `lore_request_triage` for existing coverage, goals and work in flight. Check the labeled queue as well. Scope or estimate when requested. Reuse a covered ticket, or record the ask in intake. Group a feature's dependent tickets and propose a place for its first ready deliverable.
- Where web and API share a tracker, compare commitments across both queues. Apply the queue label for the repository that owns the deliverable. Split work spanning repositories into linked tickets and queue each when ready.
- Compare it with the agreed milestone, deadlines, dependencies and what would move. “High priority” records urgency. If advancing it delays a commitment, name that ticket and ask once for the tradeoff. An explicit ordering from the client or project lead is enough. When the work already fits the agreed sequence, cite that decision and place it directly. Continue active work unless someone explicitly asks to pause it.
- For an agreed deliverable, record who decided, the source and the reason. Set its rank relative to the other committed items **before** adding the queue label. Preserve other labels. Use `lore work label KEY --add ${QUEUE_LABEL} --reason "..." -p ${LORE_PROJECT}` for the label. Rank and label only the deliverable that is ready. Keep dependent follow-ups out until their prerequisites clear. Mark a waiting ticket blocked with its reason or remove the queue label when deferred.
- Let scheduled dispatch start the first eligible committed ticket as capacity opens. A chat assignment, P1 label, or Jev match alone leaves the item in intake. Do not launch a separate build, create an Enso task directly, or resume a parked task to get around the queue. If a selected ticket is already underway or in review, point to the existing task.
