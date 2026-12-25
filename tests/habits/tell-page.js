// sh tests/habits/saved-days.sh tests/habits/tell-page.js : what the Week page says on this
// Mac's own days. Prints app and site names, times and counts only.
function tellSaved({ days, today }) {
  const round = x => Math.round(x * 10) / 10;
  // An editor filed under "Other" until the topics are put right.
  const right = days.map(d => ({ day: d.day, rows: d.rows.map(r => r.kind === 'work' && r.topic === 'Other' && /^T3 Code/.test(r.name) ? { ...r, topic: 'Coding' } : r) }));
  const past = Habits.whole(right, today), { now, seen, deepest, weak, chats, times, work } = Habits.advice(past, today);
  const rows = now.days.flatMap(d => d.rows), slips = now.days.flatMap(d => Habits.slipsOf(d.rows));
  const part = p => ({ minutes: round(p.minutes), places: p.places.slice(0, 12).map(([name, m]) => [name, round(m)]) });
  const deepIn = (from, to) => round(seen.reduce((sum, d) => sum + Habits.deepWork(d.rows).flatMap(s => s.rows).reduce((a, r) => a + Math.max(0, Math.min(r.end, to) - Math.max(r.start, from)), 0), 0) / seen.length);
  return JSON.stringify({ today, days: seen.length, deepest, weak, chats, times,
    deepByHalfHour: Array.from({ length: 28 }, (_, i) => 540 + i * 30).map(at => [`${Math.floor(at / 60)}:${at % 60 || '00'}`, deepIn(at, at + 30)]),
    week: { from: now.from, seen: now.seen, work: round(now.work), lost: round(now.lost), drifts: now.drifts },
    deep: { minutes: round(work.deep), stretches: [...work.stretches].sort((a, b) => b.minutes - a.minutes).map(s => [s.day, Math.floor(s.start), Math.floor(s.end), Math.round(s.minutes), s.places.slice(0, 3).map(([p, m]) => [p, Math.round(m)]), s.ended && [s.ended.why, s.ended.place]]) },
    short: part(work.short), chatWork: part(work.chats), rest: part(work.rest),
    pulls: now.lostTo.slice(0, 5).map(([place, minutes]) => ({ place, minutes: round(minutes), drifts: slips.filter(s => s.place === place).length,
      work: round(rows.filter(r => r.kind === 'work' && r.place === place).reduce((sum, r) => sum + r.end - r.start, 0)),
      sites: new Set(rows.filter(r => r.place === place).map(r => r.key.split('#')[0])).size })) });
}
