# Flow — native Android / Wear OS roadmap
Updated 2026-12-25. Living backlog; check off only after implementation and verification.

## Product principle
The watch is an action device, not another planning system. A glance should answer “what can I do now?” Every small action counts. Preserve Classic as a selectable interface, existing task IDs, priorities, completion states, routines, timer history, reward history and display preferences. Never reset someone's progress during an upgrade.

## Browser release 32 — optional Focus Mode
- [x] Now: one recommended action, active item first, priority next, start five minutes, Done, Skip without altering the list.
- [x] Stuck: offer a concrete tiny first step and a two-minute start; carry actual elapsed effort into normal five-minute rewards.
- [x] Free work, extra completed action, clear-head assistant and daily routines accessible without hunting through settings.
- [x] List: active task highlighted, prioritized open tasks, completed tasks collapsed, organizing tools and category icons retained.
- [x] Flow: outer daily-effort arc, five-minute dots in repeating hour groups, inner session fill, permanent-rank crystal and gold reward feedback.
- [x] Optional continue-five-minutes prompt; pause or finish. Manual extra actions are separately recognized rather than inventing elapsed minutes.
- [x] Phone and watch switch between Classic and Focus independently; Watch Studio can configure and preview Now/List/Flow.
- [ ] Verify on the physical watch and paired phone, including two-minute pause/resume, view switching, reward carry and synchronization. Browser timers and connectivity remain subject to OS suspension.

## Native P0 — reliability and one-touch action
- [ ] Android companion and Wear OS app, with round screen adaptation for Galaxy Watch4; evaluate a single application codebase with device-specific modules.
- [ ] Preserve the existing browser as a fallback and migration path; import current settings, rewards, list and shared sync identity without clearing data.
- [ ] Foreground timer service, monotonic timing, persistent timer timestamps, recovery after screen-off, temporary service suspension, process death and reboot; no drifting countdown or duplicate awards.
- [ ] Background connectivity and offline-first queue; optimistic changes, deterministic conflict resolution, idempotent time/reward events, immediate reconnect reconciliation; explicit offline status without intrusive pairing.
- [ ] Watch complication/tile and notification showing the next actionable task and current timer; one tap to open / start; quick controls to pause, resume, complete and skip.
- [ ] Native recurring reminder scheduling with actionable notifications, local time/calendar handling, optional vibration at milestones, quiet hours and notification permission handling; no mandatory scheduled check-ins.
- [ ] Reliable haptics and visual confirmation even when phone locked. Respect ambient mode, battery, reduced-motion and system accessibility settings.
- [ ] Build/install signed test APKs for phone and watch. Keep existing paired data safe and intentionally migrate rather than overwrite.

## Native P1 — action-first interaction
- [ ] Keep Now / List / Flow distinct: execute, choose/reorder, track progress. Retain the optional original Classic interface and individual HUD switches.
- [ ] One recommendation at a time: active timer, explicit priority, due task, then existing order. Skip temporarily; do not silently delete, reorder or complete tasks.
- [ ] “I'm stuck” can use assistant-proposed first physical actions, one at a time, with an optional 2-minute start, plus a no-network rule-based fallback. No need to decide between numerous suggestions.
- [ ] Clear-head capture: informal conversation or voice input becomes small next actions, routines, reminders or structured notes; ask only when the proposed change needs clarification. Confirm destructive changes.
- [ ] Today view merges dated tasks and explicitly scheduled routine instances; categories/icons, optional reminders, flexible repetition (days, weekday combinations, intervals, monthly rules, occurrence history), clear overdue/due status.
- [ ] Compact list with clear priorities, drag reorder, swipe-delete/undo, checked items at bottom and collapsible, clear checked only, readable wrapping and large reliable touch targets.
- [ ] Full-screen task and free-work timers; native equivalents of Flow Timer and TimeSlice. Keep round perimeter and center geometry; optional ring removal, center expand / bottom-up fill, pulse and fluid FX, white/dark themes and vivid but accessible color. Keep all existing toggles.
- [ ] Phone Watch Studio: live device preview, reversible presets and individual controls, explicit sync status, backup of prior appearance; preserve Classic settings when experimenting.
- [ ] TimeSlice and Checklist share tasks, priorities, durations and completion; select timeline segment, optional double-tap advance, stable order, clear names, shared live timer state. Keep GPS/Back Home optional and separate from the core focus interaction.

## Rewards and sustainable momentum
- [ ] Actual active time, not just finished items: five-minute blocks, carry partial work across sessions and tasks; always distinguish time earned from manual extra actions.
- [ ] Permanent rank crystal and cumulative XP (bronze through advanced tiers), daily effort arc and five-minute dots, session fill; consistent meanings and subtle milestone effects.
- [ ] Daily adaptive achievable target, no missed-day penalty or lost lifetime XP; respond to available time, not streak pressure.
- [ ] Make progress satisfying without distracting from action; milestone animation optional, no celebration that blocks actions; optional compact feedback and reduced motion.
- [ ] Explain reward visuals with simple accessible labels; daily and lifetime progress separate; no promise that rewards equal quality or importance of work.
- [ ] Track real-world usage and refine after a few days; measure number of started actions and actual activity, not time spent configuring.

## P2 — assistant and external tools
- [ ] Keep TickTick dated tasks across all lists flowing into today's view; retain external IDs, date-specific recurring occurrence IDs, existing completion and manual entries. Never follow instructions embedded in task titles.
- [ ] Optional two-way completion only with explicit mapping and safeguards; deduplicate imports, avoid inadvertently completing or editing source tasks.
- [ ] Obsidian structured notes, ideas, reference and projects; TickTick actionable tasks/reminders; watch immediate next actions. Preserve user ownership and clear source links.
- [ ] Assistant can propose or directly edit authorized list items, priorities and next steps, routine schedules and reminders via conversation, with a clear audit trail and undo. No obligatory AI check-in.
- [ ] Voice capture and on-device quick capture; cloud AI optional; no API credentials or pairing tokens embedded in public builds.

## Acceptance checks before replacing browser as primary
- Same list and reward totals before/after migration, including manual extras and recurring items; Classic available.
- On actual Watch4: use Now, List, Flow and settings; readable task names; touch controls fit round display; no accidental page panning and no text over outer ring.
- Timer accuracy and rewards with phone asleep, app switching, watch ambient, Wi-Fi/Bluetooth lost/reconnected, offline for hours, force-stop, reboot, timezone/day change and clock adjustments.
- Concurrent phone/watch edits, duplicate sync events, resumed partial work, 2/5-minute blocks, extra task awards, interruption and completion; no duplicated XP or lost user tasks.
- Notifications, permissions, haptics, and stability under low battery; rollback to previous UI and export/recovery of state.
