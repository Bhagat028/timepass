// node tests/planner/check.js : what an AI is told to plan with, from a made-up messy month.
const fs = require('fs'), path = require('path'), assert = require('assert');
global.window = global;
['story.js', 'habits.js', 'planner.js'].forEach(f => (0, eval)(fs.readFileSync(path.join(__dirname, '../..', f), 'utf8')));
const { makeDays } = require('../habits/days.js');

const today = '2026-12-23', days = makeDays({ seed: 7, count: 28, habits: true }), plans = {}, first = {};
const task = (name, start, end, done = false) => ({ name, start, end, done });
days.forEach(({ day }, i) => {
  if (i % 3 === 0) return;
  plans[day] = [task('Client video: second cut\nwith the long name', 600, 720, i % 2 === 0), task('Gym', 1140, 1200, true)];
  first[day] = [task('Client video: second cut\nwith the long name', i % 2 ? 540 : 600, i % 2 ? 660 : 720), task('Gym', 1140, 1200), task('Read', 1260, 1290)];
});
const input = { today, now: 640, days: [...days, { day: today, rows: [{ key: 'x', name: 'youtube.com', kind: 'distraction', topic: 'Video & films', start: 10, end: 300 }] }],
  plans, first, upcoming: { saved: '2026-12-23 10:40', days: { [today]: [task('Call', 600, 630), task('Edit', 660, 720)], '2026-12-25': [task('Dinner', 1140, 1260)] } } };
const text = Planner.report(input);
if (process.argv.includes('--show')) console.log(text);

const has = (part, why) => assert(text.includes(part), `${why}: ${part}`);
has(`${days.filter(d => d.rows.reduce((a, r) => a + r.end - r.start, 0) >= 60).length} with an hour`, 'today is not one of the days');
// The very sentences of the Week page.
const told = Habits.find(days).habits.map(Habits.tell);
assert(told.length >= 3, 'the made-up month has habits');
const withLateNight = Planner.report({ ...input, days });
told.forEach(t => assert(withLateNight.includes(t.title), t.title));
const week = Habits.week(days, '2026-12-16').days.find(d => d.day === '2026-12-18');
assert(text.match(/- Fri 2026-12-18:.*/)[0].includes(`${week.drifts} drift`), 'drifts are counted as on the Week page');
assert(!/^with the long name/m.test(text), 'a name cannot begin a line of its own');
has('Client video: second cut with the long name: planned', 'tasks are told by name');
has('taken out.', 'the plan of the morning is compared');
has('10:00–10:30 Call [its time is over, not ticked off]', 'today');
has('- Fri 2026-12-25: 2h planned', 'the days ahead');
has('- Thu 2026-12-24: nothing known', 'an empty day is not called free');

has('"at least"', 'old days missed some videos');

const empty = Planner.report({ today, now: 600 });
assert(empty.includes('nothing is known about a usual day') && !/NaN|undefined/.test(empty + text), 'nothing saved yet');
const few = Planner.report({ today, now: 600, days: days.slice(-4) });
assert(few.includes('Do not guess them') && !/NaN|undefined|Infinity/.test(few), 'four days are not a habit');
const messy = days.map((d, i) => i < 14 ? { ...d, rows: d.rows.map(r => ({ ...r, kind: 'unsorted' })) } : d);
const later = Planner.report({ ...input, days: messy });
assert(/\d+ more days are left out/.test(later) && !later.includes('NaN'), 'days that were never sorted do not count');
const calm = makeDays({ seed: 3, count: 9, habits: false }), unsure = Planner.report({ today, now: 600, days: calm });
assert(!Habits.advice(calm, today).weak || Habits.advice(calm, today).sure || unsure.includes('Not certain yet'), 'a guess is told as one');
const week2 = Habits.advice(Habits.whole(days, today), today), at = m => `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`;
assert(week2.deepest, 'the made-up month has good hours for deep work');
has(`Keep ${at(week2.deepest.from)}–${at(week2.deepest.to)} free for deep work`, 'the same hours as on the Week page');
console.log('planner: all checks passed,', text.length, 'characters');
