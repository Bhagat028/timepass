// node tests/habits/check.js : habits that are there are found, and days without any stay quiet.
const fs = require('fs'), path = require('path'), assert = require('assert');
global.window = global;
['story.js', 'habits.js'].forEach(f => (0, eval)(fs.readFileSync(path.join(__dirname, '../..', f), 'utf8')));
const { makeDays } = require('./days.js');

const ids = days => Habits.find(days).habits.map(h => h.id);
assert.deepEqual(ids(makeDays({ seed: 7, count: 4, habits: true })), [], 'four days are not a habit');
assert.deepEqual(ids([]), []);

// A late night belongs to the evening before, not to the next morning.
const row = (name, kind, start, end) => ({ key: name, name, kind, topic: 'Other', start, end });
const nights = Array.from({ length: 9 }, (_, i) => ({ day: `2026-12-0${i + 1}`, rows: [
  row('youtube.com', 'distraction', 5, 40), row('Antigravity', 'work', 540, 660), row('youtube.com', 'distraction', 1380, 1440)] }));
const late = Object.fromEntries(Habits.find(nights).habits.map(h => [h.id, h]));
assert.equal(late.first.place, 'Antigravity');
assert.equal(late.last.place, 'YouTube');

// A week in totals: quick looks are lost time but no drift, and two parts with under a minute between them are one drift.
const monday = { day: '2026-12-14', rows: [row('Antigravity', 'work', 540, 600), row('youtube.com', 'distraction', 600, 605), row('Finder', 'unsorted', 605, 605.5),
  row('youtube.com', 'distraction', 605.5, 610), row('Antigravity', 'work', 610, 640), row('WhatsApp', 'distraction', 640, 641)] };
const told = Habits.week([{ ...monday, day: '2026-12-13' }, monday, { ...monday, day: '2026-12-21' }], '2026-12-14');
assert.deepEqual([told.seen, told.drifts, told.work, told.lost], [1, 1, 90, 10.5], 'one Monday, one drift');
assert.deepEqual(told.lostTo, [['YouTube', 9.5], ['WhatsApp', 1]]);
assert.equal(told.topics.reduce((all, [, minutes]) => all + minutes, 0) + told.breaks + told.personal + told.unsorted + told.lost, told.total, 'the parts add up');
assert.equal(Habits.against(told, told), null, 'one day is not a week');
const seven = days => ({ seen: 7, lost: 700, drifts: 70, work: 2100, days: days.map(day => ({ day })) });
assert.ok(Habits.against(seven(['2026-12-20']), seven(['2026-12-13'])), 'two old weeks are compared');
assert.ok(Habits.against(seven(['2027-01-10']), seven(['2027-01-03'])), 'and two new ones');
assert.equal(Habits.against(seven(['2026-12-27']), seven(['2026-12-20'])), null, 'a week with hands-off time counted is not held against one without');

// Deep work: 25 minutes of it, where a short look aside is forgiven and a drift is not.
const on = (minutes, name = 'Antigravity', kind = 'work', topic = 'Coding') => ({ ...row(name, kind, 0, minutes), topic, place: name });
const lay = parts => { let at = 540; return parts.map(p => { if (typeof p === 'number') { at += p; return null; } const r = { ...p, start: at, end: at + p.end }; at = r.end; return r; }).filter(Boolean); };
const deepOf = (...parts) => Habits.deepWork(lay(parts)).map(s => Math.round(s.minutes * 2) / 2);
assert.deepEqual(deepOf(on(25)), [25]);
assert.deepEqual(deepOf(on(24)), []);
assert.deepEqual(deepOf(on(13), on(.5, 'WhatsApp', 'distraction', 'Messages & email'), on(13)), [26], 'a quick look is forgiven, and not counted');
assert.deepEqual(deepOf(on(20), on(2, 'YouTube', 'distraction', 'Video & films'), on(20)), [], 'a drift is not');
assert.deepEqual(deepOf(on(10), on(10, 'Claude', 'work', 'AI tools'), on(10, 'Figma', 'work', 'Design')), [30], 'moving between apps is not a break');
assert.deepEqual(deepOf(on(13), 4, on(13)), [26]);
assert.deepEqual(deepOf(on(13), 6, on(13)), []);
assert.deepEqual(deepOf(on(40, 'Mail', 'work', 'Messages & email')), []);
assert.deepEqual(deepOf(...Array.from({ length: 30 }, () => [on(1), on(.9, 'Mail', 'work', 'Messages & email')]).flat()), [], 'half of the time elsewhere is not deep');
assert.deepEqual(deepOf(on(30), ...Array.from({ length: 30 }, () => [on(.5), on(1.5, 'Mail', 'work', 'Messages & email')]).flat()).length, 1, 'a calm half hour counts, whatever comes after it');
const busy = Array.from({ length: 200 }, (_, i) => [on(1 + i % 4), on((i * 7 % 30) / 10, i % 3 ? 'Mail' : 'WhatsApp', i % 3 ? 'work' : 'distraction', 'Messages & email')]).flat();
const deepIn = options => Habits.deepWork(lay(busy), { least: 10, ...options }).reduce((a, s) => a + s.minutes, 0);
assert.ok(deepIn({ aside: 3, look: 3 }) >= deepIn({ aside: 2, look: 2 }) && deepIn({ aside: 2, look: 2 }) >= deepIn({ aside: 1, look: 1 }), 'forgiving more never finds less here');
assert.equal(Story.placeName('\u200eWhatsApp'), Story.placeName('web.whatsapp.com'), 'one WhatsApp, not two');
assert.deepEqual(['localhost', 'localhost:3773', 'stackoverflow.com', 'T3 Code (Beta)'].map(Story.placeName), ['Your local site', 'Your local site', 'Stack Overflow', 'T3 Code']);

// Ten days: deep work at 2pm, a chat open every half hour, and a drift at 6pm.
const usualDay = day => ({ day, rows: [row('LinkedIn', 'work', 510, 512), row('Antigravity', 'work', 512, 530), ...Array.from({ length: 14 }, (_, i) => row(i % 2 ? 'LinkedIn' : 'Mail', 'work', 540 + i * 20, 542 + i * 20)).flatMap((r, i, all) => [
  { ...r, topic: i % 2 ? 'Social media' : 'Messages & email' }, { ...row('Antigravity', 'work', r.end, all[i + 1]?.start ?? 815), topic: 'Coding' }]),
  { ...row('Antigravity', 'work', 840, 930), topic: 'Coding' }, { ...row('Finder', 'work', 930, 1080), topic: 'Mac & files' }, row('youtube.com', 'distraction', 1080, 1140)] });
const ten = Array.from({ length: 10 }, (_, i) => usualDay(`2026-12-${String(i + 7).padStart(2, '0')}`)), ofTen = Habits.counted(ten, '2026-12-17').seen;
const best = Habits.bestDeep(ofTen), tenWeek = Habits.week(ten, '2026-12-07'), chatty = Habits.chats(tenWeek);
assert.equal(Habits.bestDeep(ofTen.slice(0, 7)), null, 'a week is too short to know the best hours');
assert.deepEqual([best.from, best.to, best.days], [840, 930, 10]);
assert.deepEqual(chatty.places.sort(), ['LinkedIn', 'Mail'], 'YouTube is not a chat');
const [early, late2] = Habits.chatTimes(ofTen, 30, best, { from: 1020, to: 1200 });
assert.ok(late2 === 930 && early <= 750, `right after the deep work, and well before it: ${early} and ${late2}`);
assert.ok(!Habits.chatTimes(ofTen, 30, best, { from: 900, to: 1140 })?.includes(930), 'not in the weak hours');
const parts = Habits.workParts(tenWeek, chatty.places);
assert.ok(Math.abs(parts.deep + parts.short.minutes + parts.chats.minutes + parts.rest.minutes - tenWeek.work) < 1e-6, 'the parts of the work add up');
let guessed = 0;
for (let seed = 1; seed <= 200; seed++) if (Habits.lean(makeDays({ seed, count: 14, habits: false })).weak) guessed++;
assert(guessed / 200 <= .3, `weak hours are told by chance too often: ${guessed} of 200`);

const runs = +process.argv[2] || 400, chance = { hours: 0, before: 0, first: 0, last: 0, best: 0, back: 0, safe: 0 }, hit = { ...chance };
for (let seed = 1; seed <= runs; seed++) {
  ids(makeDays({ seed, count: 14, habits: false })).forEach(id => { if (id in chance) chance[id]++; });
  ids(makeDays({ seed, count: 14, habits: true })).forEach(id => { if (id in hit) hit[id]++; });
}
console.log(`of ${runs} fortnights without habits, wrongly told:`, chance);
console.log(`of ${runs} fortnights with habits, found:`, hit);
assert(hit.hours / runs > .5 && hit.first / runs > .9 && hit.best / runs > .2, 'habits that are there are mostly found');
Object.entries(chance).forEach(([id, times]) => assert(times / runs <= .05, `${id} is told by chance too often`));
