// What an AI needs to plan a day or a week, written out for it to read. The habits and
// drifts come from habits.js, so the AI and the pages never tell different numbers.
window.Planner = (() => {
  const { placeName } = window.Story, Habits = window.Habits, { median, whole, counted, HANDS_OFF_SEEN } = Habits;
  const MIDNIGHT = 24 * 60, SHOWN = 14, AHEAD = 7;
  const sum = list => list.reduce((a, b) => a + b, 0);
  const long = minutes => { const m = Math.round(minutes); return m < 60 ? `${m}m` : `${Math.floor(m / 60)}h${m % 60 ? ` ${m % 60}m` : ''}`; };
  const clock = minutes => { const m = (Math.round(minutes) % MIDNIGHT + MIDNIGHT) % MIDNIGHT; return `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`; };
  // Names come from outside; a line break in one could pass for a line of the report.
  const label = name => String(name).replace(/\s+/g, ' ').trim().slice(0, 120);
  const step = (day, by) => { const d = new Date(`${day}T12:00:00Z`); d.setUTCDate(d.getUTCDate() + by); return d.toISOString().slice(0, 10); };
  const dated = day => `${['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][new Date(`${day}T12:00:00Z`).getUTCDay()]} ${day}`;
  const inside = (rows, task, kind) => sum(rows.filter(r => !kind || r.kind === kind).map(r => Math.max(0, Math.min(r.end, task.end) - Math.max(r.start, task.start))));
  const size = plan => sum(plan.map(t => t.end - t.start));

  function dayLine(d, plan) {
    const first = d.rows[0].start, last = Math.max(...d.rows.map(r => r.end));
    return `- ${dated(d.day)}: work ${long(d.work)}, lost ${long(d.lost)}${d.unsorted >= 5 ? `, not sorted ${long(d.unsorted)}` : ''}, ${d.drifts} drift${d.drifts === 1 ? '' : 's'}, at the Mac between ${clock(first)} and ${clock(last)}`
      + (plan.length ? `, planned ${long(size(plan))} in ${plan.length} task${plan.length === 1 ? '' : 's'}` : ', no plan saved');
  }

  // Each task by its name, with what the Mac saw while it was planned.
  function taskLines(days, plans) {
    const tasks = new Map();
    days.forEach(({ day, rows }) => (plans[day] || []).forEach(task => {
      const id = label(task.name).toLowerCase(), minutes = task.end - task.start, seen = inside(rows, task);
      if (!tasks.has(id)) tasks.set(id, { name: label(task.name), runs: [] });
      tasks.get(id).runs.push({ minutes, done: task.done, seen: seen >= minutes * .2, work: inside(rows, task, 'work'), lost: inside(rows, task, 'distraction') });
    }));
    return [...tasks.values()].sort((a, b) => b.runs.length - a.runs.length || sum(b.runs.map(r => r.minutes)) - sum(a.runs.map(r => r.minutes))).slice(0, 25).map(({ name, runs }) => {
      const seen = runs.filter(r => r.seen), done = runs.filter(r => r.done).length;
      return `- ${name}: planned ${runs.length === 1 ? 'once' : `${runs.length} times`}, ${long(median(runs.map(r => r.minutes)))}${runs.length > 1 ? ' each' : ''}; ticked off ${done} of ${runs.length}; `
        + (seen.length ? `work ${long(median(seen.map(r => r.work)))} and lost ${long(median(seen.map(r => r.lost)))} in that time${seen.length < runs.length ? `, not seen at the Mac ${runs.length - seen.length} of ${runs.length}` : ''}` : 'not seen at the Mac');
    });
  }

  // How the plan each day began with had changed by its end.
  function changes(plans, first, today) {
    let kept = 0, moved = 0, gone = 0, days = 0;
    Object.keys(first).filter(day => day < today && plans[day]).forEach(day => {
      days++;
      const left = [...plans[day]];
      first[day].forEach(task => {
        const same = left.filter(t => t.name === task.name), at = same.find(t => t.start === task.start) || same[0];
        if (!at) { gone++; return; }
        left.splice(left.indexOf(at), 1);
        if (at.start === task.start) kept++; else moved++;
      });
    });
    const all = kept + moved + gone;
    return all ? `Of ${all} tasks that stood in the plan when the day began (${days} day${days === 1 ? '' : 's'}): ${kept} kept their time, ${moved} moved, ${gone} taken out.` : null;
  }

  const planned = (plan, now = -1) => plan.map(t => `  - ${clock(t.start)}–${clock(t.end)} ${label(t.name)}${t.done ? ' [done]' : t.end <= now ? ' [its time is over, not ticked off]' : ''}`);

  function report({ today, now, days = [], plans = {}, first = {}, upcoming = null }) {
    const past = whole(days, today), { seen, skipped } = counted(past, today), names = seen.map(d => d.day);
    const lines = [`# Facts to plan with, ${dated(today)}, ${clock(now)}`];
    if (!seen.length) lines.push(`No past day with an hour or more recorded${skipped ? ' and mostly sorted' : ''} yet, so nothing is known about a usual day.`);
    else {
      const withPlan = seen.filter(d => plans[d.day]?.length);
      lines.push(`From the last 28 days, ${seen.length} with an hour or more recorded. Today is not counted. A drift is 2 minutes or more on a distraction.${skipped ? ` ${skipped} more days are left out, as most of their time was never sorted into work or distraction.` : ''}`,
        '', '## A usual day',
        `Work ${long(median(seen.map(d => d.work)))}, lost ${long(median(seen.map(d => d.lost)))}, ${Math.round(median(seen.map(d => d.drifts)))} drifts. At the Mac from about ${clock(median(seen.map(d => d.rows[0].start)))} to ${clock(median(seen.map(d => Math.max(...d.rows.map(r => r.end)))))}.`);
      if (seen.some(d => d.day < HANDS_OFF_SEEN)) lines.push(`Before ${HANDS_OFF_SEEN} the Mac did not record videos or courses watched without touching it. For those days, lost time is "at least" the time told here: say so.`);
      if (withPlan.length) lines.push(`On the ${withPlan.length} days with a plan: ${long(median(withPlan.map(d => size(plans[d.day]))))} planned, ${long(median(withPlan.map(d => d.work)))} worked.`);
      const { habits, days: used } = Habits.find(past);
      const told = habits.map(h => ({ helps: h.helps, ...Habits.tell(h) })), say = t => `- ${t.title}. ${t.proof}${t.cost ? ` ${t.cost}` : ''}`;
      const good = told.filter(t => t.helps), bad = told.filter(t => !t.helps), { now: week, deepest, weak, sure, chats, times, work, isSunday } = Habits.advice(past, today);
      lines.push('', '## What helps', ...(good.length ? good.map(say) : ['Nothing clear yet.']));
      lines.push('', '## Where time slips away', ...(bad.length ? bad.map(say) : ['Nothing clear yet.']));
      if (used.length < Habits.NEEDS.best) lines.push('', `Best and weak hours need ${Habits.NEEDS.best} days that are mostly sorted; there are ${used.length}. Do not guess them.`);
      if (week.seen) {
        const top = [...work.stretches].sort((a, b) => b.minutes - a.minutes).slice(0, 5);
        lines.push('', `## Deep work, the week from ${week.from}`, `Deep work is 25 minutes or more of coding, design, writing, learning or AI tools without a drift. ${long(work.deep)} of ${long(week.work)} of work was deep.`,
          ...top.map(s => `- ${dated(s.day)} ${clock(s.start)}–${clock(s.end)}: ${long(s.minutes)} on ${s.places.slice(0, 2).map(([place]) => label(place)).join(' and ')}${s.ended?.place ? `, ended by ${label(s.ended.place)}` : ''}`));
      }
      const tips = [];
      if (deepest) tips.push(`- Keep ${clock(deepest.from)}–${clock(deepest.to)} free for deep work. It held more of it than any other 90 minutes, on ${deepest.days} of ${deepest.of} days.`);
      if (chats && times) tips.push(`- Open ${chats.places.map(label).join(', ')} twice a day, at ${times.map(clock).join(' and ')}, for ${chats.slot}m each. ${isSunday ? 'This' : 'Last'} week they were opened about ${Math.round(chats.visits)} times a day, for ${long(chats.minutes)} in all.`);
      if (weak) tips.push(`- Plan nothing hard for ${clock(weak.from)}–${clock(weak.to)}. More of the time is lost then, mostly to ${label(weak.place)}.${sure ? '' : ' Not certain yet: say so.'}`);
      if (tips.length) lines.push('', '## Timepass suggests', ...tips);
      const places = new Map();
      seen.forEach(d => d.rows.filter(r => r.kind === 'distraction').forEach(r => { const p = placeName(r.name); places.set(p, (places.get(p) || 0) + r.end - r.start); }));
      const lostTo = [...places].sort((a, b) => b[1] - a[1]).filter(([, m]) => m >= 5).slice(0, 5);
      if (lostTo.length) lines.push('', '## Time was lost to', ...lostTo.map(([place, m]) => `- ${label(place)}: ${long(m)}`));
      lines.push('', `## Day by day, the last ${SHOWN} days`, ...seen.filter(d => d.day >= step(today, -SHOWN)).map(d => dayLine(d, plans[d.day] || [])));
    }
    const tasks = taskLines(past.filter(d => names.includes(d.day)), plans), changed = changes(plans, first, today);
    if (tasks.length) lines.push('', '## Past tasks', 'The Mac sees apps, not which task the work was for. Time it did not see is unknown: a video, a call or real time away. Do not call it rest.', ...tasks);
    if (changed) lines.push(changed);

    const ahead = [];
    for (let i = 0; i < AHEAD; i++) {
      const day = step(today, i), plan = upcoming?.days?.[day] || (i ? [] : plans[today] || []);
      if (plan.length) ahead.push(`- ${dated(day)}${i ? '' : ' (today)'}: ${long(size(plan))} planned`, ...planned(plan, i ? -1 : now));
      else ahead.push(`- ${dated(day)}${i ? '' : ' (today)'}: nothing known`);
    }
    lines.push('', '## Already planned', upcoming ? `As Timepass saw it on ${upcoming.saved}. The planner itself may be newer.` : 'Only today is known.', ...ahead);
    return lines.join('\n');
  }
  return { report };
})();
