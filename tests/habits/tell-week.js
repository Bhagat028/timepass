// sh tests/habits/saved-days.sh tests/habits/tell-week.js : last week in detail, to choose
// what the Week page should say. Prints app and site names, times and counts only.
function tellSaved({ days, today }) {
  const round = x => Math.round(x * 10) / 10, sum = l => l.reduce((a, b) => a + b, 0), size = r => r.end - r.start;
  const clock = m => `${Math.floor(m / 60)}:${String(Math.floor(m % 60)).padStart(2, '0')}`;
  const over = (r, a, b) => Math.max(0, Math.min(r.end, b) - Math.max(r.start, a));
  const top = (list, n) => { const m = new Map(); list.forEach(([k, v]) => m.set(k, (m.get(k) || 0) + v)); return [...m].sort((a, b) => b[1] - a[1]).slice(0, n).map(([k, v]) => [k, round(v)]); };
  // An editor filed under "Other" until the topics are put right.
  const right = days.map(d => ({ day: d.day, rows: d.rows.map(r => r.kind === 'work' && r.topic === 'Other' && /^T3 Code/.test(r.name) ? { ...r, topic: 'Coding' } : r) }));
  const past = Habits.whole(right, today), { seen } = Habits.counted(past, today), usable = seen.map(d => ({ ...d, deep: Habits.deepWork(d.rows) }));
  const say = s => [clock(s.start), clock(s.end), Math.round(s.minutes), s.places.slice(0, 4).map(([p, m]) => [p, Math.round(m)]), s.topics[0][0], s.ended && [s.ended.why, s.ended.place]];
  const now = Habits.week([{ day: today, rows: (right.find(d => d.day === today) || { rows: [] }).rows }], today).days;
  // Every place outside the deep stretches: minutes, separate visits, days, usual minutes a visit, and its hours.
  const places = (list, keep) => {
    const all = new Map();
    list.forEach(d => { const own = new Set((d.deep || Habits.deepWork(d.rows)).flatMap(s => s.rows)); let last = null;
      d.rows.forEach(r => { if (!keep(r) || own.has(r)) { last = r; return; }
        const p = all.get(r.place) || { minutes: 0, visits: 0, days: new Set(), topic: r.topic, hours: Array(28).fill(0) }; all.set(r.place, p);
        p.minutes += size(r); p.days.add(d.day); if (!last || last.place !== r.place || r.start - last.end > 1) p.visits += 1;
        p.hours[Math.floor(r.start / 60)] += size(r); last = r; }); });
    return [...all].sort((a, b) => b[1].minutes - a[1].minutes).slice(0, 18).map(([name, p]) => [name, p.topic, Math.round(p.minutes), p.visits, p.days.size, top(p.hours.map((m, h) => [h, m]), 4)]);
  };
  const lastWeek = usable.filter(d => d.day >= '2026-12-14' && d.day <= '2026-12-20'), work = r => r.kind === 'work', lost = r => r.kind === 'distraction', unsorted = r => r.kind === 'unsorted';
  // For each time a protected block could start: on how many days there was deep work in it, how much, and what was lost in it.
  const windows = [60, 90, 120].map(length => [length, Array.from({ length: 34 }, (_, i) => 480 + i * 30).map(from => {
    const at = usable.map(d => ({ deep: sum(d.deep.flatMap(s => s.rows).map(r => over(r, from, from + length))), here: sum(d.rows.map(r => over(r, from, from + length))), work: sum(d.rows.filter(work).map(r => over(r, from, from + length))) }));
    const took = top(usable.flatMap(d => d.rows.filter(lost).map(r => [r.place, over(r, from, from + length)])).filter(([, m]) => m), 3);
    return [clock(from), at.filter(x => x.deep >= 20).length, at.filter(x => x.here >= 20).length, round(sum(at.map(x => x.deep)) / usable.length), round(sum(at.map(x => x.work)) / usable.length), took];
  }).sort((a, b) => b[3] - a[3]).slice(0, 7)]);
  const deep = usable.flatMap(d => d.deep.map(s => ({ ...s, day: d.day }))), wide = [[480, 720], [720, 900], [900, 1080], [1080, 1260], [1260, 1560]];
  return JSON.stringify({ usable: usable.length, week: lastWeek.map(d => [d.day, Math.round(d.work), d.deep.map(say)]), today: now.map(d => [Math.round(d.work), Habits.deepWork(d.rows).map(say)]),
    startedIn: wide.map(([a, b]) => { const own = deep.filter(s => s.start >= a && s.start < b); return [clock(a), clock(b), own.length, new Set(own.map(s => s.day)).size, Math.round(Habits.median(own.map(s => s.minutes))), own.filter(s => s.minutes >= 45).length]; }),
    long: deep.filter(s => s.minutes >= 45).map(s => [s.day, ...say(s).slice(0, 3)]), windows,
    otherWork: places(lastWeek, work), otherWorkByTopic: top(lastWeek.flatMap(d => { const own = new Set(d.deep.flatMap(s => s.rows)); return d.rows.filter(r => work(r) && !own.has(r)).map(r => [r.topic, size(r)]); }), 12),
    lost: places(lastWeek, lost), unsorted: places(lastWeek, unsorted).slice(0, 8), lostToday: places(now, lost).slice(0, 6),
    drifts: top(lastWeek.flatMap(d => Habits.slipsOf(d.rows).map(s => [s.place, 1])), 8),
    // Deep stretches that a distraction ended, over all the days: which one, and how long it then took to be back at work.
    ended: Object.entries(deep.filter(s => s.ended).reduce((all, s) => { const k = `${s.ended.why}: ${s.ended.place}`, d = usable.find(x => x.day === s.day), back = Habits.deepWork(d.rows, { least: 5 }).find(x => x.start > s.end); (all[k] = all[k] || []).push(back ? Math.round(back.start - s.end) : null); return all; }, {})) });
}
