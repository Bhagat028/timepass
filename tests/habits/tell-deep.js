// sh tests/habits/saved-days.sh tests/habits/tell-deep.js : how much deep work each way of
// counting it finds in the saved days. Prints totals, times and app names only.
function tellSaved({ days, today }) {
  const all = ['Coding', 'AI tools', 'Design', 'Learning', 'Writing & planning'], round = x => Math.round(x * 10) / 10, sum = l => l.reduce((a, b) => a + b, 0);
  const size = r => r.end - r.start, clock = m => `${Math.floor(m / 60)}:${String(Math.floor(m % 60)).padStart(2, '0')}`;
  const top = (list, n = 8) => { const m = new Map(); list.forEach(([k, v]) => m.set(k, (m.get(k) || 0) + v)); return [...m].sort((a, b) => b[1] - a[1]).slice(0, n).map(([k, v]) => [k, round(v)]); };
  // An editor filed under "Other" until the topics are put right.
  const right = list => list.map(d => ({ day: d.day, rows: d.rows.map(r => r.kind === 'work' && r.topic === 'Other' && /^T3 Code/.test(r.name) ? { ...r, topic: 'Coding' } : r) }));
  const look = input => {
    const past = Habits.whole(input, today), { seen } = Habits.counted(past, today);
    const count = options => {
      const by = seen.map(d => Habits.deepWork(d.rows, options)), minutes = by.map(x => sum(x.map(s => s.minutes))), flat = by.flat();
      return [round(sum(minutes) / 60 / seen.length), flat.length, minutes.filter(m => !m).length, round(Habits.median(flat.map(s => s.minutes))), round(Math.max(0, ...flat.map(s => s.minutes)))];
    };
    const tries = (name, values) => Object.fromEntries(values.map(v => [v, count({ [name]: v })]));
    const base = seen.map(d => ({ day: d.day, rows: d.rows, work: d.work, list: Habits.deepWork(d.rows) })), deep = base.flatMap(d => d.list), total = sum(deep.map(s => s.minutes));
    const inside = base.flatMap(d => d.list.flatMap(s => d.rows.filter(r => r.start >= s.start && r.end <= s.end && !s.rows.includes(r))));
    const ended = list => top(list.map(s => [s.ended ? `${s.ended.why}: ${s.ended.place}` : 'still on', 1]), 12);
    const hours = Array(28).fill(0), worked = Array(28).fill(0);
    const fill = (into, rows) => rows.forEach(r => { for (let h = Math.floor(r.start / 60); h < Math.min(28, r.end / 60); h++) into[h] += Math.max(0, Math.min(r.end, h * 60 + 60) - Math.max(r.start, h * 60)); });
    deep.forEach(s => fill(hours, s.rows)); base.forEach(d => fill(worked, d.rows.filter(r => r.kind === 'work')));
    const now = Habits.week([{ day: today, rows: (input.find(d => d.day === today) || { rows: [] }).rows }], today).days[0];
    return { days: [seen.length, seen[0] && seen[0].day, seen.length && seen.at(-1).day], workADay: round(sum(seen.map(d => d.work)) / 60 / seen.length),
      columns: 'hours a day, stretches, days without, usual minutes, longest', least: tries('least', [15, 20, 25, 30, 45]), look: tries('look', [.25, .5, 1, 2]), aside: tries('aside', [.5, 1, 2, 3, 5]),
      away: tries('away', [3, 5, 10]), share: tries('share', [.7, .8, .9]), without: Object.fromEntries(all.map(t => [t, count({ topics: all.filter(x => x !== t) })])),
      topics: top(deep.flatMap(s => s.topics), 6), places: top(deep.flatMap(s => s.places), 10), mainTopic: round(Habits.median(deep.map(s => s.topics[0][1] / s.minutes)) * 100),
      nearlyAllAI: deep.filter(s => s.topics[0][0] === 'AI tools' && s.topics[0][1] >= s.minutes * .9).length,
      looksAnHour: { lost: round(inside.filter(r => r.kind === 'distraction').length / total * 60), other: round(inside.filter(r => r.kind !== 'distraction').length / total * 60) }, looksAt: top(inside.map(r => [`${r.kind}: ${r.place}`, 1]), 8),
      ended: ended(deep), nearly: ended(base.flatMap(d => Habits.deepWork(d.rows, { least: 12 }).filter(s => s.minutes < 25))), hours: hours.map(Math.round), worked: worked.map(Math.round),
      byDay: base.slice(-16).map(d => [d.day, Math.round(d.work), d.list.map(s => [clock(s.start), clock(s.end), Math.round(s.minutes), s.topics[0][0], s.ended && `${s.ended.why}: ${s.ended.place}`])]),
      today: now && { work: Math.round(now.work), deep: Habits.deepWork(now.rows).map(s => [clock(s.start), clock(s.end), Math.round(s.minutes), s.places.slice(0, 3).map(([p, m]) => `${p} ${Math.round(m)}`), s.ended && `${s.ended.why}: ${s.ended.place}`]) } };
  };
  return JSON.stringify({ asSaved: look(days), withT3AsCoding: look(right(days)) });
}
