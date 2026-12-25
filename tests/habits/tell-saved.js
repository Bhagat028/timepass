// What saved-days.swift prints: totals, drifts and habits, no list of visits.
function tellSaved({ days, today }) {
  const input = Habits.whole(days, today);
  const round = x => Math.round(x * 10) / 10, size = r => r.end - r.start;
  const shift = (day, by) => { const d = new Date(`${day}T12:00:00Z`); d.setUTCDate(d.getUTCDate() + by); return d.toISOString().slice(0, 10); };
  const last = input.length ? input[input.length - 1].day : '2026-01-05';
  const monday = shift(last, -((new Date(`${last}T12:00:00Z`).getUTCDay() + 6) % 7));
  const week = from => { const w = Habits.week(input, from); w.days.forEach(d => { delete d.rows; }); w.days = w.days.map(d => ({ ...d, total: round(d.total), work: round(d.work), lost: round(d.lost) })); w.topics = w.topics.map(([n, m]) => [n, round(m)]); w.lostTo = w.lostTo.slice(0, 8).map(([n, m]) => [n, round(m)]); return w; };
  const found = Habits.find(input), weeks = [0, -7, -14, -21].map(by => week(shift(monday, by)));
  const unsorted = {};
  input.slice(-14).forEach(d => d.rows.filter(r => r.kind === 'unsorted').forEach(r => { unsorted[r.name] = round((unsorted[r.name] || 0) + size(r)); }));
  return JSON.stringify({ counted: found.days.length, habits: found.habits.map(h => ({ ...h, told: Habits.tell(h) })), lean: Habits.lean(input), weeks,
    notSorted: Object.entries(unsorted).sort((a, b) => b[1] - a[1]).slice(0, 10) });
}
