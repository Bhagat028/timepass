// node tests/dashboard/check.js : the dashboard sums, grids and boxes stay honest.
const fs = require('fs'), path = require('path'), assert = require('assert');
global.window = global;
(0, eval)(fs.readFileSync(path.join(__dirname, '../../dashboard.js'), 'utf8'));
const { dayReply, weekReply } = require('./fixture.js');
const D = Dashboard;

const near = (a, b, note) => assert.ok(Math.abs(a - b) < 0.05, (note || '') + ' ' + a + ' vs ' + b);
const area = r => r.w * r.h;
function overlap(a, b) {
  const w = Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x);
  const h = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y);
  return w > 0.05 && h > 0.05;
}
function inside(r, box) {
  assert.ok(r.x >= box.x - 0.05 && r.y >= box.y - 0.05, 'left of the box');
  assert.ok(r.x + r.w <= box.x + box.w + 0.05 && r.y + r.h <= box.y + box.h + 0.05, 'past the box');
}

assert.equal(D.fmtDur(0), '0m');
assert.equal(D.fmtDur(-40), '0m');
assert.equal(D.fmtDur(NaN), '0m');
assert.equal(D.fmtDur(58 * 60), '58m');
assert.equal(D.fmtDur(13080), '3h 38m');
assert.equal(D.fmtDur(3600), '1h');
assert.equal(D.fmtDur(90), '2m');
assert.equal(D.fmtClock(0), '12:00 AM');
assert.equal(D.fmtClock(480), '8:00 AM');
assert.equal(D.fmtClock(520), '8:40 AM');
assert.equal(D.fmtClock(750), '12:30 PM');
assert.equal(D.fmtClock(23 * 60), '11:00 PM');
assert.equal(D.fmtHour(7 * 60), '7 AM');
assert.equal(D.fmtHour(12 * 60), '12 PM');
assert.equal(D.fmtHour(23 * 60), '11 PM');
assert.equal(D.fmtChange(null), null);
assert.equal(D.fmtChange(1140), '↑ 19m');
assert.equal(D.fmtChange(-1260), '↓ 21m');
assert.equal(D.fmtChange(0), 'same');
assert.equal(D.fmtChange(-40), 'same');
assert.equal(D.fmtLong(193980).text, '53 hours 53 minutes');
assert.equal(D.fmtLong(60).text, '0 hours 1 minute');
assert.equal(D.dayTitle('2026-12-23', true), 'Today, December 23');
assert.equal(D.dayTitle('2026-12-23', false), 'Wednesday, December 23');
assert.equal(D.weekTitle('2026-12-14', '2026-12-20'), 'December 14 – 20');
assert.equal(D.weekTitle('2026-12-28', '2027-01-03'), 'December 28 – January 3');
assert.equal(D.addDays('2026-12-31', 1), '2027-01-01');
assert.equal(D.mondayOf('2026-12-14'), '2026-12-14');
assert.equal(D.mondayOf('2026-12-20'), '2026-12-14');
assert.equal(D.mondayOf('2026-12-23'), '2026-12-21');
assert.equal(D.atBound('2026-12-23', null, null, -1), true);
assert.equal(D.atBound('2026-12-23', null, null, 1), true);
assert.equal(D.atBound('2026-12-23', '2026-11-02', '2026-12-27', 1), false);
assert.equal(D.atBound('2026-12-27', '2026-11-02', '2026-12-27', 1), true);
assert.equal(D.atBound('2026-11-02', '2026-11-02', '2026-12-27', -1), true);

const open = D.hourRange([]);
assert.deepEqual(open, { start: 7 * 60, end: 23 * 60 });
const wide = D.hourRange([{ start: 390, end: 410 }, { start: 1390, end: 1400 }]);
assert.equal(wide.start, 6 * 60);
assert.equal(wide.end, 24 * 60);

const slots = D.squares([], 'coding', open);
assert.equal(slots.length, 64);
assert.ok(slots.every(s => s.frac === 0 && s.seconds === 0), 'an empty day has empty squares');
const coding = D.squares(dayReply.day.blocks, 'coding', open);
assert.equal(coding.length, 64);
const at = start => coding.find(s => s.start === start);
near(at(540).frac, 10 / 15, 'a square that is only partly coding');
assert.equal(at(555).frac, 1);
near(at(660).frac, 8 / 15, 'the last coding square of the morning');
assert.equal(at(675).frac, 0);

const heat = D.heatCells([], open);
assert.equal(heat.length, 192);
assert.ok(heat.every(c => c.tone === '' && c.frac === 0), 'no heat without blocks');
const warm = D.heatCells(dayReply.day.blocks, open);
const cell = start => warm.find(c => c.start === start);
assert.equal(cell(520).tone, 'drift');
assert.equal(cell(675).tone, '');
assert.equal(cell(545).tone, 'deep');
assert.equal(cell(850).tone, 'mid');

const spans = D.distractionSpans(dayReply.day.blocks, open);
assert.deepEqual(spans.map(s => [s.start, s.end]), [[520, 545], [690, 702], [830, 848], [881, 884]]);
assert.equal(D.distractionSpans([], open).length, 0);

const front = D.frontSquares(dayReply.day.blocks, open);
assert.equal(front.find(s => s.start === 480).kind, 'communication');
assert.equal(front.find(s => s.start === 555).kind, 'coding');
assert.equal(D.frontSquares([], open).every(s => s.kind === ''), true);

const pct = D.percents(weekReply.week.kinds.map(k => k.seconds));
assert.deepEqual(pct, [36, 23, 20, 9, 6, 6]);
assert.equal(D.percents([]).length, 0);
assert.deepEqual(D.percents([0, 0]), [0, 0]);
assert.equal(D.percents([1, 1, 1]).reduce((s, n) => s + n, 0), 100);
const ring = D.donut(weekReply.week.kinds);
assert.deepEqual(ring.map(s => s.percent), [36, 23, 20, 9, 6, 6]);
ring.forEach((seg, i) => { if (i) assert.ok(seg.start >= ring[i - 1].end - 0.001, 'donut slices overlap'); });
assert.equal(D.donut([]).length, 0);

assert.equal(D.tileShows(10, 10), 'logo');
assert.equal(D.tileShows(40, 18), 'logo');
assert.equal(D.tileShows(100, 20), 'name');
assert.equal(D.tileShows(60, 40), 'name');
assert.equal(D.tileShows(200, 80), 'full');

const box = { x: 2, y: 4, w: 300, h: 180 };
const codingPlaces = weekReply.week.places.filter(p => p.kind === 'coding').map(p => ({ key: p.place.name + p.seconds, value: p.seconds }));
const tiles = D.treemap(codingPlaces, box);
assert.equal(tiles.length, codingPlaces.length);
tiles.forEach(tile => inside(tile, box));
for (let i = 0; i < tiles.length; i++) for (let j = i + 1; j < tiles.length; j++) assert.ok(!overlap(tiles[i], tiles[j]), 'tiles overlap');
near(tiles.reduce((s, tile) => s + area(tile), 0), box.w * box.h, 'tiles fill their box');
assert.deepEqual(D.treemap([], box), []);
assert.deepEqual(D.treemap([{ key: 'a', value: 0 }], box), []);
const alone = D.treemap([{ key: 'only', value: 5 }], box);
assert.equal(alone.length, 1);
near(alone[0].w, box.w, 'one tile uses the width');
near(alone[0].h, box.h, 'one tile uses the height');

const laid = D.flow(weekReply.week, 400);
assert.ok(laid.left && laid.mid.length === 5, 'break stays out of the flow');
near(laid.mid.reduce((s, n) => s + n.h, 0), laid.left.h, 'kinds add up to the whole');
near(laid.right.reduce((s, n) => s + n.h, 0), laid.left.h, 'places add up to the whole');
laid.mid.forEach(node => {
  const used = laid.links.filter(link => link.from === node.kind).reduce((s, link) => s + link.h, 0);
  near(used, node.h, node.kind + ' ribbons');
});
laid.right.forEach(node => {
  const used = laid.links.filter(link => link.to === node.key && link.from !== 'all').reduce((s, link) => s + link.h, 0);
  near(used, node.h, node.name + ' ribbons');
});
const odd = D.flow({
  kinds: [{ kind: 'coding', seconds: 100 }, { kind: 'writing', seconds: 50 }],
  places: [{ place: { name: 'Xcode', app: null, site: null }, kind: 'coding', seconds: 40 }]
}, 200);
near(odd.right.reduce((s, n) => s + n.h, 0), odd.mid[0].h, 'a short place list is scaled up to its kind');
assert.equal(D.flow({ kinds: [], places: [] }, 200).left, null);
assert.equal(D.flow(weekReply.week, 0).left, null);

for (let i = 0; i < laid.mid.length; i++) for (let j = i + 1; j < laid.mid.length; j++) {
  assert.ok(!overlap({ x: 0, y: laid.mid[i].y, w: 10, h: laid.mid[i].h }, { x: 0, y: laid.mid[j].y, w: 10, h: laid.mid[j].h }), 'kind nodes overlap');
}

// A real week: dozens of places, most of them a minute or two.
const many = [];
for (let i = 0; i < 40; i++) many.push({ place: { name: 'site' + i + '.example', app: null, site: 'site' + i + '.example' }, kind: i % 2 ? 'coding' : 'distraction', seconds: i < 6 ? 7200 - i * 600 : 60 + i, change: null });
const kept = D.fewer(many.filter(row => row.kind === 'coding'), 6, 600);
assert.equal(kept.length, 4, 'three large ones and one row for the rest');
assert.equal(kept[3].more, 17, 'which says how many it stands for');
near(kept.reduce((s, row) => s + row.seconds, 0), many.filter(row => row.kind === 'coding').reduce((s, row) => s + row.seconds, 0), 'nothing is dropped');
assert.equal(D.fewer(many.slice(0, 2), 1, 0).length, 2, 'one left over keeps its name');
assert.deepEqual(D.fewer([], 6, 0), []);
assert.equal(D.fewer([{ seconds: 5, kind: 'other', place: { name: 'a' } }, { seconds: 4, kind: 'other', place: { name: 'b' } }, { seconds: 3, kind: 'other', place: { name: 'c' } }], 6, 100)[0].place.name, 'a', 'the largest shows even when all are small');
const tidy = D.tidyPlaces([
  { place: { name: 'in.pinterest.com', app: null, site: 'in.pinterest.com' }, kind: 'distraction', seconds: 100, change: 10 },
  { place: { name: 'pinterest.com', app: null, site: 'pinterest.com' }, kind: 'distraction', seconds: 50, change: -4 },
  { place: { name: 'pinterest.com', app: null, site: 'pinterest.com' }, kind: 'research', seconds: 30, change: null }
], place => 'Pinterest');
assert.equal(tidy.length, 2, 'one row per name and kind');
assert.equal(tidy[0].seconds, 150);
assert.equal(tidy[0].change, 6);
assert.equal(tidy[1].change, null, 'an unknown week before stays unknown');
const crowded = D.flow({ kinds: [{ kind: 'coding', seconds: 20 * 3600 }, { kind: 'distraction', seconds: 20 * 3600 }], places: many }, 500);
assert.ok(crowded.right.length <= 10, 'a crowded week is a short list (' + crowded.right.length + ')');
assert.equal(crowded.right.filter(node => node.more).length, 2, 'with one row for the rest of each kind');
near(crowded.right.reduce((s, n) => s + n.h, 0), crowded.left.h, 'and still adds up to the whole');
crowded.right.forEach(node => {
  const used = crowded.links.filter(link => link.to === node.key).reduce((s, link) => s + link.h, 0);
  near(used, node.h, node.name + ' ribbons');
});

// What the week's rows say at their ends, and what the clock says of the whole week.
const morning = [{ start: 540, end: 600, kind: 'coding' }, { start: 600, end: 620, kind: 'distraction' }, { start: 620, end: 650, kind: 'break' }];
assert.deepEqual(D.dayEdges(morning), { start: 540, end: 650, seconds: 6600 });
assert.equal(D.dayEdges([]), null);
assert.equal(D.focusShare(morning), 75, 'an hour of work against twenty minutes of drift; the break takes no side');
assert.equal(D.focusShare([{ start: 0, end: 30, kind: 'break' }]), null, 'nothing to judge by');
const clock = D.hourFocus([{ blocks: morning }, { blocks: [{ start: 570, end: 630, kind: 'writing' }, { start: 900, end: 1020, kind: 'distraction' }] }]);
assert.equal(clock.length, 24);
assert.equal(clock[9].work, 90, 'two days laid over each other');
assert.equal(clock[10].work, 30);
assert.equal(clock[10].drift, 20);
assert.equal(clock[15].drift, 60);
assert.deepEqual(D.bestWindow(clock, 'work'), { from: 8, to: 10, share: 1, percent: 100 });
assert.equal(D.bestWindow(clock, 'drift').from, 14, 'the two hours with most drift');
assert.equal(D.bestWindow(D.hourFocus([]), 'work'), null, 'too little to say');
assert.equal(D.median([3, 1, 2]), 2);
assert.equal(D.median([4, 1, 2, 3]), 2.5);
assert.equal(D.median([]), null);
const thin = D.donut([{ kind: 'coding', seconds: 99 }, { kind: 'break', seconds: 1 }]);
assert.ok(thin[1].end > thin[1].start, 'a small kind is still an arc, not a dot');

assert.equal(D.monotonePath([]), '');
assert.ok(D.monotonePath([{ x: 1, y: 2 }]).indexOf('M 1 2') === 0);
assert.ok(D.monotonePath([{ x: 0, y: 0 }, { x: 1, y: 2 }, { x: 2, y: 1 }]).indexOf('C ') > 0, 'a line of best fit is a curve');

console.log('dashboard: all checks passed');
