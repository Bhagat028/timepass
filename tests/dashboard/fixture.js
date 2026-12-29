// Made-up day and week, in the shape the app sends. The names are the ones in
// the dashboard pictures. Nothing here was recorded from a real Mac.
const place = (name, app, site) => ({ name: name, app: app || null, site: site || null });

const Xcode = place('Xcode', 'com.apple.dt.Xcode');
const Terminal = place('Terminal', 'com.apple.Terminal');
const GitHub = place('GitHub', null, 'github.com');
const ChatGPT = place('ChatGPT', null, 'chatgpt.com');
const Safari = place('Safari', 'com.apple.Safari');
const StackOverflow = place('Stack Overflow', null, 'stackoverflow.com');
const GoogleDocs = place('Google Docs', null, 'docs.google.com');
const Notes = place('Notes', 'com.apple.Notes');
const Slack = place('Slack', null, 'slack.com');
const Mail = place('Mail', 'com.apple.mail');
const Zoom = place('Zoom', null, 'zoom.us');
const Reddit = place('Reddit', null, 'reddit.com');
const YouTube = place('YouTube', null, 'youtube.com');
const X = place('X', null, 'x.com');
const Break = place('Break');

const block = (start, end, kind, where) => ({ start: start, end: end, kind: kind, place: where });
const task = (id, name, start, end, kind, state, said, did) => ({ id: id, name: name, start: start, end: end, kind: kind, state: state, said: said, did: did });

const dayBlocks = [
  block(480, 520, 'communication', Mail),
  block(520, 545, 'distraction', YouTube),
  block(545, 668, 'coding', Xcode),
  block(675, 690, 'break', Break),
  block(690, 702, 'distraction', Reddit),
  block(702, 750, 'research', Safari),
  block(750, 790, 'break', Break),
  block(795, 822, 'writing', GoogleDocs),
  block(830, 848, 'distraction', YouTube),
  block(848, 870, 'communication', Slack),
  block(870, 881, 'coding', Xcode),
  block(881, 884, 'distraction', X),
  block(884, 892, 'coding', Terminal)
];

const dayPlan = [
  task('inbox', 'Inbox', 480, 510, 'communication', 'done', 1800, 1800),
  task('checkout', 'Build checkout page', 510, 630, 'coding', 'done', 7200, 8100),
  task('payments', 'Research payment APIs', 630, 690, 'research', 'short', 3600, 2880),
  task('launch', 'Write launch notes', 690, 750, 'writing', 'done', 3600, 2100),
  task('lunch', 'Lunch', 750, 795, 'break', 'done', 2700, 2700),
  task('reviews', 'Reply to reviews', 795, 870, 'communication', 'short', 4500, 1320),
  task('fix', 'Fix checkout', 870, 930, 'coding', 'now', 3600, 1320),
  task('review', 'Review launch notes', 930, 990, 'writing', 'later', 3600, 0),
  task('tomorrow', 'Plan tomorrow', 1005, 1050, 'writing', 'later', 2700, 0)
];

const day = {
  date: '2026-12-23', today: true, earliest: '2026-11-02', latest: '2026-12-27',
  blocks: dayBlocks,
  plan: dayPlan,
  totals: { deep: 13080, shallow: 4440, drifted: 3480, break: 3300 },
  drifts: [
    { start: 520, seconds: 1500, place: YouTube, when: 'after', task: 'Inbox' },
    { start: 690, seconds: 720, place: Reddit, when: 'after', task: 'Build checkout page' },
    { start: 830, seconds: 1080, place: YouTube, when: 'after', task: 'Write launch notes' },
    { start: 881, seconds: 180, place: X, when: 'during', task: 'Fix checkout' }
  ],
  pattern: { times: 4, longest: { place: YouTube, seconds: 1500 }, usual: 'At a task change', line: '3 of 4 drifts started right when one task ended.' }
};

const dayReply = { view: 'day', day: day };

const quietDay = {
  view: 'day',
  day: Object.assign({}, day, { plan: [], drifts: [], pattern: { times: 0, longest: null, usual: null, line: null } })
};

const emptyDay = {
  view: 'day',
  day: {
    date: '2026-12-22', today: false, earliest: '2026-11-02', latest: '2026-12-23',
    blocks: [], plan: [], totals: { deep: 0, shallow: 0, drifted: 0, break: 0 },
    drifts: [], pattern: { times: 0, longest: null, usual: null, line: null }
  }
};

const kinds = [
  { kind: 'coding', seconds: 70320 },
  { kind: 'research', seconds: 43680 },
  { kind: 'writing', seconds: 38700 },
  { kind: 'break', seconds: 16500 },
  { kind: 'communication', seconds: 12600 },
  { kind: 'distraction', seconds: 12180 }
];

const places = [
  { place: Xcode, kind: 'coding', seconds: 27720, change: 1140 },
  { place: Terminal, kind: 'coding', seconds: 22560, change: -1260 },
  { place: GoogleDocs, kind: 'writing', seconds: 19740, change: 900 },
  { place: Safari, kind: 'research', seconds: 19560, change: 1920 },
  { place: Notes, kind: 'writing', seconds: 16980, change: -1200 },
  { place: ChatGPT, kind: 'research', seconds: 15240, change: 120 },
  { place: GitHub, kind: 'coding', seconds: 12720, change: 120 },
  { place: StackOverflow, kind: 'research', seconds: 8880, change: -1080 },
  { place: ChatGPT, kind: 'coding', seconds: 7320, change: 1140 },
  { place: Reddit, kind: 'distraction', seconds: 6600, change: -840 },
  { place: Slack, kind: 'communication', seconds: 5580, change: 1020 },
  { place: Mail, kind: 'communication', seconds: 5280, change: -1320 },
  { place: YouTube, kind: 'distraction', seconds: 4440, change: -600 },
  { place: ChatGPT, kind: 'writing', seconds: 1980, change: null },
  { place: Zoom, kind: 'communication', seconds: 1740, change: null },
  { place: X, kind: 'distraction', seconds: 1140, change: null }
];

// A different shape each day, so the week grids are not seven copies of one row.
function dayPattern(seed) {
  const work = [Xcode, Terminal, GitHub, Safari, ChatGPT, GoogleDocs, Notes, Slack, Mail];
  const kindsOf = ['coding', 'coding', 'coding', 'research', 'research', 'writing', 'writing', 'communication', 'communication'];
  const out = [];
  let t = 8 * 60 + (seed % 3) * 15;
  for (let i = 0; i < 18; i++) {
    const at = (i * 3 + seed) % work.length;
    const mins = 20 + ((i * 5 + seed * 7) % 25);
    if (i === 6) out.push(block(t, t + 40, 'break', Break));
    else if (i === 4 || (seed === 4 && i % 5 === 0)) out.push(block(t, t + 15, 'distraction', i % 2 ? YouTube : Reddit));
    else out.push(block(t, t + mins, kindsOf[at], work[at]));
    t = out[out.length - 1].end + (i % 4 === 3 ? 10 : 0);
    if (t > 18 * 60) break;
  }
  return out;
}

const labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const shifts = [8, 10, 7, 6, 14, 3, 2];
const distracted = [3, 2, 2, 3, 2, 1, 1];
const days = labels.map((label, i) => ({
  date: '2026-12-' + String(14 + i),
  label: label,
  blocks: dayPattern(i),
  shifts: shifts[i],
  distractions: distracted[i]
}));

const week = {
  start: '2026-12-14', end: '2026-12-20', earliest: '2026-11-02', latest: '2026-12-27',
  total: 193980, before: 187200,
  kinds: kinds, days: days,
  note: 'Friday had the most interruptions, with 14 changes of work type and 2 distractions.',
  places: places
};

const weekReply = { view: 'week', week: week };

const emptyWeek = {
  view: 'week',
  week: {
    start: '2026-12-14', end: '2026-12-20', earliest: null, latest: null,
    total: 0, before: null, kinds: [], note: null, places: [],
    days: labels.map((label, i) => ({ date: '2026-12-' + String(14 + i), label: label, blocks: [], shifts: 0, distractions: 0 }))
  }
};

const oneDayWeek = {
  view: 'week',
  week: Object.assign({}, week, {
    before: null,
    note: null,
    days: days.map((row, i) => i === 0 ? row : Object.assign({}, row, { blocks: [], shifts: 0, distractions: 0 }))
  })
};

module.exports = { dayReply: dayReply, weekReply: weekReply, quietDay: quietDay, emptyDay: emptyDay, emptyWeek: emptyWeek, oneDayWeek: oneDayWeek };
