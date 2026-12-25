// Made-up days shaped like real ones: long names, many switches, few plans, late nights.
const APPS = [['app.claude-duet', 'Claude Duet', 'work', 'AI tools', 5], ['com.google.antigravity', 'Antigravity', 'work', 'Coding', 3],
  ['site:github.com', 'github.com', 'work', 'Coding', 2], ['com.adobe.AfterEffects', 'Adobe After Effects 2026', 'work', 'Design', 2],
  ['com.apple.finder', 'Finder', 'unsorted', 'Mac & files', 2], ['com.leomehlig.today', 'Structured', 'work', 'Writing & planning', 1],
  ['com.google.Chrome', 'Google Chrome (site unknown)', 'unsorted', 'Other', 1]];
const LOST = [['site:youtube.com', 'youtube.com', 'distraction', 'Video & films', 3], ['net.whatsapp.WhatsApp', 'WhatsApp', 'distraction', 'Messages & email', 2],
  ['site:instagram.com', 'instagram.com', 'distraction', 'Social media', 1]];

function makeDays({ seed, count, habits }) {
  let state = seed * 7919 + 13;
  const rnd = () => { state = (state + 0x6D2B79F5) | 0; let t = Math.imul(state ^ (state >>> 15), 1 | state); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  const PLAIN = APPS.slice(0, 4);
  const pick = list => { let at = rnd() * list.reduce((a, x) => a + x[4], 0); return list.find(x => (at -= x[4]) < 0) || list[0]; };
  const long = mean => .25 + -Math.log(1 - rnd()) * mean;
  return Array.from({ length: count }, (_, i) => {
    const day = new Date(Date.UTC(2026, 11, 23 - count + i)).toISOString().slice(0, 10), rows = [];
    // Skip about one day in ten: hardly at the Mac.
    const quiet = rnd() < .1, off = rnd() < .15;
    let at = 440 + rnd() * 100, end = quiet ? at + 40 : 1290 + rnd() * 140, last = null;
    const add = (app, minutes) => { rows.push({ key: app[0], name: app[1], kind: app[2], topic: app[3], start: at, end: at + minutes }); at += minutes; last = app; };
    if (habits && !off) add(LOST[1], 4 + long(5));
    while (at < end) {
      if (rnd() < .035) { at += 10 + long(50); continue; }
      const calm = habits && at >= 540 && at < 660;
      const drift = habits && !off && at >= 900 && at < 1020, fromDuet = habits && last === APPS[0];
      if (rnd() < (drift ? .4 : calm ? .02 : fromDuet ? .2 : habits && last === APPS[1] ? .02 : .08)) add(drift ? LOST[0] : pick(LOST), long(drift ? 12 : 6)); else if (habits && LOST.includes(last) && rnd() < .4) add(APPS[1], long(4)); else add(pick(calm ? PLAIN : APPS), long(calm ? 8 : 4));
    }
    return { day, rows: rows.filter(r => r.start < 1440).map(r => ({ ...r, end: Math.min(1440, r.end) })) };
  });
}
module.exports = { makeDays };
