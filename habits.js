// Habits read from the saved days, with nothing to fill in by hand. A habit is only
// told when it came back on enough different days that chance is a poor explanation.
window.Habits = (() => {
  const { placeName } = window.Story;
  // Before this day, use of the Mac without touching it was not recorded, such as a video.
  const HANDS_OFF_SEEN = '2026-12-24';
  const DAY_STARTS = 4 * 60, WINDOW = 28;
  // Days a habit needs before it may be told, and slips where it counts those.
  const NEEDS = { hours: 10, before: 10, first: 7, last: 7, length: 5, stretch: 7, best: 10, safe: 10, back: 10 }, SLIPS = 15;
  const sum = list => list.reduce((a, b) => a + b, 0);
  const median = list => { const s = [...list].sort((a, b) => a - b), m = s.length >> 1; return !s.length ? 0 : s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2; };
  const most = names => {
    const counts = new Map();
    names.forEach(name => counts.set(name, (counts.get(name) || 0) + 1));
    return [...counts].sort((a, b) => b[1] - a[1])[0] || ['', 0];
  };
  // Every reading of the saved days is one of these: something that pulls away, or something that helps.
  const HELPS = ['best', 'back', 'safe', 'stretch'];
  // How likely it is to win this many days or more if every day were a coin toss.
  const byChance = (wins, days) => {
    let term = .5 ** days, total = 0;
    for (let k = 0; k <= days; k++) { if (k >= wins) total += term; term *= (days - k) / (k + 1); }
    return total;
  };
  const overlap = (row, from, to) => Math.max(0, Math.min(row.end, to) - Math.max(row.start, from));
  const minutesIn = (rows, from, to) => sum(rows.map(row => overlap(row, from, to)));
  const isLost = row => row.kind === 'distraction';

  // What happens after midnight belongs to the evening before.
  function livedDays(days) {
    const lived = new Map(), names = days.map(d => d.day);
    const before = day => { const d = new Date(`${day}T12:00:00Z`); d.setUTCDate(d.getUTCDate() - 1); return d.toISOString().slice(0, 10); };
    const put = (day, row) => { if (!lived.has(day)) lived.set(day, []); lived.get(day).push(row); };
    days.forEach(({ day, rows }) => rows.forEach(row => {
      const own = { ...row, place: placeName(row.name) };
      if (own.start < DAY_STARTS) put(before(day), { ...own, start: own.start + 1440, end: own.end + 1440 }); else put(day, own);
    }));
    return [...lived].filter(([day]) => names.includes(day)).sort((a, b) => a[0] < b[0] ? -1 : 1)
      .map(([day, rows]) => ({ day, rows: rows.sort((a, b) => a.start - b.start) }));
  }

  // Runs of lost time. Less than a minute elsewhere is still the same slip.
  function slipsOf(rows) {
    const slips = [];
    rows.forEach((row, index) => {
      if (!isLost(row)) return;
      const last = slips.at(-1);
      if (last && row.start - last.end <= 1) { last.end = row.end; last.minutes += row.end - row.start; last.to = index; return; }
      const from = rows.slice(0, index).reverse().find(r => !isLost(r));
      slips.push({ start: row.start, end: row.end, minutes: row.end - row.start, place: row.place, to: index,
        before: from && row.start - from.end <= 1 ? from.place : null });
    });
    return slips.filter(s => s.minutes >= 2).map(s => {
      const next = rows[s.to + 1];
      return { ...s, left: !next || next.start - s.end >= 5, next: next && next.start - s.end <= 1 && !isLost(next) ? next.place : null };
    });
  }

  function find(input) {
    const days = livedDays(input).map(d => ({ ...d, slips: slipsOf(d.rows), total: sum(d.rows.map(r => r.end - r.start)) }))
      // A short day, or one that is mostly not sorted, says nothing either way.
      .filter(d => d.total >= 60 && sum(d.rows.filter(r => r.kind === 'unsorted').map(r => r.end - r.start)) <= d.total / 2)
      .slice(-WINDOW);
    const found = [], count = days.length, slips = days.flatMap(d => d.slips);
    const helps = id => HELPS.includes(id);
    const add = (id, facts) => found.push({ id, helps: helps(id), days: count, ...facts });
    // Minutes over the whole time looked at, days without it included, for one week.
    const first = days[0]?.day, span = input.filter(d => d.day >= first).slice(-WINDOW).length;
    const weekly = minutes => minutes / span * 7;

    // The two hours that lose more of their time than the rest of the same day.
    const windows = [];
    for (let from = 7 * 60; from <= 24 * 60; from += 60) {
      const to = from + 120, seen = [];
      days.forEach(d => {
        const lost = d.rows.filter(isLost), here = minutesIn(d.rows, from, to), rest = d.total - here;
        if (here < 20 || rest < 60) return;
        const lostHere = minutesIn(lost, from, to), lostRest = sum(lost.map(r => r.end - r.start)) - lostHere;
        seen.push({ day: d.day, lost: lostHere, here, rest, lostRest, yes: lostHere / here > lostRest / rest });
      });
      if (seen.length < NEEDS.hours) continue;
      const yes = seen.filter(s => s.yes), share = sum(seen.map(s => s.lost)) / sum(seen.map(s => s.here));
      const other = sum(seen.map(s => s.lostRest)) / sum(seen.map(s => s.rest)), minutes = median(yes.map(s => s.lost));
      if (byChance(yes.length, seen.length) > .05 / 9 || share < other * 1.5 || minutes < 10) continue;
      windows.push({ from, to, yes: yes.map(s => s.day), of: seen.length, minutes, gap: share - other });
    }
    const worst = windows.sort((a, b) => b.gap - a.gap)[0];
    if (worst) {
      const taken = new Map();
      days.forEach(d => d.rows.filter(isLost).forEach(r => taken.set(r.place, (taken.get(r.place) || 0) + overlap(r, worst.from, worst.to))));
      // What stood right before the first slip in there, and how long since the last break.
      const starts = days.map(d => {
        const slip = d.slips.find(s => s.start >= worst.from && s.start < worst.to);
        if (!slip) return null;
        const past = d.rows.filter(r => r.end <= slip.start + .01), rest = past.findLastIndex((r, i) => i && r.start - past[i - 1].end >= 5);
        return { before: slip.before, since: past.length ? slip.start - past[Math.max(0, rest)].start : 0 };
      }).filter(Boolean);
      const [door, times] = most(starts.map(s => s.before).filter(Boolean));
      add('hours', { ...worst, place: [...taken].sort((a, b) => b[1] - a[1])[0][0], week: weekly(sum(days.map(d => minutesIn(d.rows.filter(isLost), worst.from, worst.to)))),
        door: times * 2 >= starts.length ? door : null, doorTimes: times, starts: starts.length, since: median(starts.map(s => s.since)) });
    }

    // The app that slips start from more often, for the time spent in it, than the others.
    const places = [...new Set(days.flatMap(d => d.rows.filter(r => !isLost(r)).map(r => r.place)))].map(place => {
      const seen = days.map(d => {
        const own = d.rows.filter(r => !isLost(r)), here = sum(own.filter(r => r.place === place).map(r => r.end - r.start));
        const rest = sum(own.map(r => r.end - r.start)) - here, known = d.slips.filter(s => s.before), from = known.filter(s => s.before === place).length;
        return { day: d.day, here, rest, from, other: known.length - from };
      }).filter(s => s.here >= 20 && s.rest >= 20 && s.from + s.other > 0);
      return { place, seen, yes: seen.filter(s => s.from / s.here > s.other / s.rest) };
    }).filter(p => p.seen.length >= NEEDS.before);
    const door = places.filter(p => byChance(p.yes.length, p.seen.length) <= .05 / places.length && sum(p.seen.map(s => s.from)) >= 10
      && sum(p.seen.map(s => s.from)) / sum(p.seen.map(s => s.here)) >= 1.5 * sum(p.seen.map(s => s.other)) / sum(p.seen.map(s => s.rest)))
      .sort((a, b) => b.yes.length / b.seen.length - a.yes.length / a.seen.length)[0];
    if (door) add('before', { place: door.place, yes: door.yes.map(s => s.day), of: door.seen.length,
      to: most(slips.filter(s => s.before === door.place).map(s => s.place))[0],
      waits: days.some(d => d.rows.some(r => r.place === door.place && r.topic === 'AI tools')),
      week: weekly(sum(slips.filter(s => s.before === door.place).map(s => s.minutes))) });

    // The app that slips start from much less than its share of the time says.
    const safe = places.map(p => {
      const seen = sum(p.seen.map(s => s.from));
      const share = s => s.here / (s.here + s.rest), all = s => s.from + s.other;
      const due = sum(p.seen.map(s => share(s) * all(s))), spread = Math.sqrt(sum(p.seen.map(s => share(s) * (1 - share(s)) * all(s))));
      return { place: p.place, seen, due, sure: (due - seen) / spread, of: p.seen.length, minutes: sum(p.seen.map(s => s.here)) };
    }).filter(p => p.sure >= 3 && p.seen <= p.due * .5).sort((a, b) => b.sure - a.sure)[0];
    if (safe) add('safe', { ...safe, week: weekly(safe.minutes) });

    // Where a slip ends, more often than the time spent there would give.
    const homes = [...new Set(slips.map(s => s.next).filter(Boolean))].map(place => {
      const seen = days.map(d => {
        const own = d.rows.filter(r => !isLost(r)), here = sum(own.filter(r => r.place === place).map(r => r.end - r.start)), next = d.slips.filter(s => s.next);
        return { day: d.day, share: here / (sum(own.map(r => r.end - r.start)) || 1), times: next.filter(s => s.next === place).length, of: next.length };
      }).filter(s => s.of >= 2 && s.share > 0);
      return { place, seen, yes: seen.filter(s => s.times / s.of > s.share), times: sum(seen.map(s => s.times)), all: sum(seen.map(s => s.of)) };
    }).filter(p => p.seen.length >= NEEDS.back);
    const home = homes.filter(p => byChance(p.yes.length, p.seen.length) <= .05 / homes.length && p.times * 3 >= p.all).sort((a, b) => b.times - a.times)[0];
    if (home) add('back', { place: home.place, times: home.times, slips: home.all, yes: home.yes.map(s => s.day), of: home.seen.length });

    // The two hours with more work in them than the other two-hour parts of the same day.
    const bests = [];
    for (let from = 7 * 60; from <= 22 * 60; from += 60) {
      const seen = days.map(d => {
        const work = d.rows.filter(r => r.kind === 'work'), parts = [];
        for (let at = from % 120 + 6 * 60; at < 26 * 60; at += 120) if (at !== from && minutesIn(d.rows, at, at + 120) >= 60) parts.push(minutesIn(work, at, at + 120));
        return { day: d.day, here: minutesIn(d.rows, from, from + 120), work: minutesIn(work, from, from + 120), rest: median(parts), parts: parts.length };
      }).filter(s => s.here >= 20 && s.parts >= 3);
      const yes = seen.filter(s => s.work > s.rest), minutes = median(seen.map(s => s.work));
      if (seen.length < NEEDS.best || byChance(yes.length, seen.length) > .05 / 9 || minutes < 40 || minutes < median(seen.map(s => s.rest)) * 1.2) continue;
      bests.push({ from, to: from + 120, yes: yes.map(s => s.day), of: seen.length, minutes, gap: minutes - median(seen.map(s => s.rest)) });
    }
    const best = bests.sort((a, b) => b.gap - a.gap)[0];
    if (best && !(worst && best.from < worst.to && worst.from < best.to)) add('best', best);

    // How the day opens and closes. Passing through an app is not opening the day with it.
    const edge = (id, pick) => {
      const seen = days.map(d => ({ day: d.day, row: pick(d.rows.filter(r => r.end - r.start >= 2)) })).filter(s => s.row);
      const [place, times] = most(seen.map(s => s.row.place));
      if (seen.length < NEEDS[id] || times < 5 || times / seen.length < .6) return;
      const yes = seen.filter(s => s.row.place === place);
      add(id, { place, lost: yes.filter(s => isLost(s.row)).length * 2 > yes.length, yes: yes.map(s => s.day), of: seen.length,
        at: median(yes.map(s => id === 'first' ? s.row.start : s.row.end)),
        minutes: median(yes.map(s => s.row.end - s.row.start)), week: weekly(sum(yes.map(s => s.row.end - s.row.start))) });
    };
    edge('first', rows => rows[0]);
    edge('last', rows => rows.at(-1));

    // How long a slip goes on once it is no longer a quick look.
    const long = slips.filter(s => s.minutes > 5), on = days.filter(d => d.slips.some(s => s.minutes > 5));
    if (slips.length >= SLIPS && on.length >= NEEDS.length && long.length * 2 >= slips.length) {
      const [place, times] = most(long.map(s => s.place));
      add('length', { place: times * 2 >= long.length ? place : null, minutes: median(long.map(s => s.minutes)), long: long.length, slips: slips.length,
        left: long.filter(s => s.left).length, week: weekly(sum(long.map(s => s.minutes))), yes: on.map(d => d.day), of: count });
    }

    // The longest time without a slip on a usual day.
    if (count >= NEEDS.stretch) {
      const best = days.map(d => {
        let longest = 0, start = null, edgeAt = null;
        d.rows.forEach(r => {
          const slip = d.slips.some(s => r.start >= s.start && r.end <= s.end);
          if (slip) { start = null; return; }
          if (start === null || r.start - edgeAt > 5) start = r.start;
          edgeAt = r.end;
          longest = Math.max(longest, r.end - start);
        });
        return longest;
      });
      if (median(best) >= 10) add('stretch', { minutes: median(best), of: count, yes: days.map(d => d.day) });
    }
    return { habits: found, days: days.map(d => d.day) };
  }

  const clock = minutes => {
    const at = ((Math.round(minutes / 10) * 10) % 1440 + 1440) % 1440, h = Math.floor(at / 60), m = at % 60;
    return `${h % 12 || 12}${m ? `:${String(m).padStart(2, '0')}` : ''} ${h < 12 ? 'AM' : 'PM'}`;
  };
  const long = minutes => { const m = Math.round(minutes); return m < 60 ? `${m} min` : `${Math.floor(m / 60)}h${m % 60 ? ` ${m % 60}m` : ''}`; };
  const near = minutes => long(minutes < 60 ? Math.round(minutes / 5) * 5 || Math.round(minutes) : Math.round(minutes / 15) * 15);
  // One sentence, what was measured, what it costs, what it may mean, and one thing to try.
  // `maybe` is a guess from fixed rules, and is always shown as one. `block` is a rule the app can set.
  function tell(h) {
    const of = h.yes ? `${h.yes.length} of ${h.of} days` : '', cost = h.week && !h.helps ? `It takes about ${near(h.week)} a week.` : '';
    switch (h.id) {
      case 'hours': return { title: `You drift most from ${clock(h.from)} to ${clock(h.to)}`, proof: `${of}, mostly on ${h.place}.`, cost,
        cause: [h.door && `${h.doorTimes} of ${h.starts} times it began right after ${h.door}.`, h.since >= 60 && `By then you had been on the Mac for about ${near(h.since)} in one go.`].filter(Boolean).join(' '),
        maybe: h.since >= 75 ? 'This may be when you get tired and need a real break.' : 'This may be a low point in your day.',
        try: h.since >= 75 ? `Take 10 minutes away from the Mac at ${clock(h.from)}.` : `Put easy work here.`, block: [h.place, h.from, h.to] };
      case 'before': return { title: `You often drift right after ${h.place}`, proof: `${of}, more than after other apps. Then comes ${h.to}.`, cost,
        maybe: h.waits ? 'You may be waiting for an answer, and look for something to do.' : 'When one thing is done, it may not be clear what comes next.',
        try: h.waits ? 'Pick one small job to do while you wait.' : `Pick your next step before you leave ${h.place}.` };
      case 'first': return { title: `You start the day with ${h.place}`, proof: `${of}, around ${clock(h.at)}.`, cost: h.lost ? cost : '',
        maybe: h.lost ? 'Other people may be setting the start of your day.' : 'This may be your way into the day.',
        try: h.lost ? `Open your first task before ${h.place}.` : 'Keep it.' };
      case 'last': return { title: `You end the day on ${h.place}`, proof: `${of}, until around ${clock(h.at)}.`, cost: h.lost ? cost : '',
        maybe: h.lost ? 'You may be too tired to stop.' : 'Work may be running into your evening.',
        try: h.lost ? `Block ${h.place} from ${clock(h.at - 60)}.` : 'Choose a time to stop.' };
      case 'length': return { title: `Once ${h.place ? `on ${h.place}` : 'you drift'} for 5 minutes, you usually stay for ${long(h.minutes).replace(' min', '')}`, proof: `${h.long} of ${h.slips} times you drifted, it went past 5 minutes.`, cost: '',
        maybe: 'Stopping may be harder for you than not starting.', try: 'Go back when the panel asks you, at 2 min.' };
      case 'best': return { title: `You do the most work from ${clock(h.from)} to ${clock(h.to)}`, proof: `${of}. About ${near(h.minutes)} of work each time.`,
        maybe: 'This may be when your head is clearest.', try: 'Put your hardest task here.' };
      case 'back': return { title: `${h.place} brings you back`, proof: `After ${h.times} of ${h.slips} drifts, you went back to it.`,
        maybe: 'A clear thing to open may be what gets you out.', try: `Open ${h.place} when you notice a drift.` };
      case 'safe': return { title: `You rarely drift from ${h.place}`, proof: `Only ${h.seen} drifts began there. For the time you spend in it, about ${Math.round(h.due)} would be normal.`,
        maybe: 'This kind of work may hold you.', try: `Start with ${h.place} when it is hard to begin.` };
      case 'stretch': return { title: `You can go ${near(h.minutes)} without a drift`, proof: `Your longest calm stretch on a usual day.`,
        maybe: 'After that you may need a break.', try: `Plan a break after ${near(Math.max(10, h.minutes * .8))}.` };
    }
  }

  const biggest = (list, name, minutes) => {
    const all = new Map();
    list.forEach(x => all.set(name(x), (all.get(name(x)) || 0) + minutes(x)));
    return [...all].sort((a, b) => b[1] - a[1]);
  };
  const size = row => row.end - row.start;
  // Work that asks for thought. Planning the day is not doing it, so a planner is left out.
  const FOCUS = ['Coding', 'AI tools', 'Design', 'Learning', 'Writing & planning'], PLANNERS = ['com.leomehlig.today'];
  const DEEP = { least: 25, look: 2, aside: 2, away: 5, share: .8, topics: FOCUS };
  // Deep work: `least` minutes of such work, holding `share` of the time from its first
  // minute to its last. It ends with `look` minutes on distractions, `aside` on anything
  // else that is not such work, or `away` with the hands off the Mac. Less than that does
  // not end it, but is not counted either. `ended` is what did.
  function deepWork(rows, options = {}) {
    const { least, look, aside, away, share, topics } = { ...DEEP, ...options };
    const isFocus = r => r.kind === 'work' && topics.includes(r.topic) && !PLANNERS.includes(r.key);
    const chains = [];
    let now = null, other = [];
    const end = facts => { now.ended = facts; now = null; other = []; };
    rows.forEach((row, index) => {
      if (now && row.start - rows[index - 1].end >= away) end({ why: 'hands off', place: '' });
      if (isFocus(row)) {
        if (!now) chains.push(now = { rows: [], ended: null });
        now.rows.push(row); other = [];
      } else if (now) {
        other.push(row);
        const lost = other.filter(isLost), rest = other.filter(r => !isLost(r)), isLook = sum(lost.map(size)) >= look;
        if (isLook || sum(rest.map(size)) >= aside) {
          const [place] = biggest(isLook ? lost : rest, r => r.place, size)[0], main = other.find(r => r.place === place);
          end({ why: main.kind, place, topic: main.topic });
        }
      }
    });
    // The longest part of a chain that holds enough of such work, then the same before and after it.
    const found = [];
    const cut = (list, ended) => {
      const until = [0]; list.forEach(r => until.push(until.at(-1) + size(r)));
      let best = null;
      list.forEach((first, i) => { for (let j = list.length - 1; j >= i; j--) {
        const minutes = until[j + 1] - until[i];
        if (minutes < least || (best && minutes <= best.minutes)) break;
        if (minutes >= (list[j].end - first.start) * share) { best = { i, j, minutes }; break; }
      } });
      if (!best) return;
      cut(list.slice(0, best.i), { why: 'pieces', place: '' });
      const own = list.slice(best.i, best.j + 1), last = best.j === list.length - 1;
      found.push({ start: own[0].start, end: own.at(-1).end, minutes: best.minutes, rows: own, ended: last ? ended : { why: 'pieces', place: '' },
        topics: biggest(own, r => r.topic, size), places: biggest(own, r => r.place, size) });
      cut(list.slice(best.j + 1), ended);
    };
    chains.forEach(chain => cut(chain.rows, chain.ended));
    return found;
  }

  // Seven days from `from` on, told in totals. A drift is a slip of 2 minutes or more,
  // which is also when the panel asks about it.
  function week(input, from) {
    const end = new Date(`${from}T12:00:00Z`); end.setUTCDate(end.getUTCDate() + 7);
    const days = livedDays(input).filter(d => d.day >= from && d.day < end.toISOString().slice(0, 10)).map(d => {
      const lost = d.rows.filter(isLost);
      return { day: d.day, rows: d.rows, total: sum(d.rows.map(size)), work: sum(d.rows.filter(r => r.kind === 'work').map(size)), lost: sum(lost.map(size)), drifts: slipsOf(d.rows).length };
    });
    const rows = days.flatMap(d => d.rows), seen = days.filter(d => d.total >= 60);
    return { from, days, seen: seen.length, total: sum(days.map(d => d.total)), work: sum(days.map(d => d.work)), lost: sum(days.map(d => d.lost)),
      drifts: sum(days.map(d => d.drifts)), workDay: median(seen.map(d => d.work)),
      breaks: sum(rows.filter(r => r.kind === 'break').map(size)), personal: sum(rows.filter(r => r.kind === 'personal').map(size)), unsorted: sum(rows.filter(r => r.kind === 'unsorted').map(size)),
      // Work alone, so that these add up to `work`, and with the other four to `total`.
      topics: biggest(rows.filter(r => r.kind === 'work'), r => r.topic, size), lostTo: biggest(rows.filter(isLost), r => r.place, size) };
  }

  // The days of the last four weeks that say something about a usual day.
  function counted(past, today) {
    const start = new Date(`${today}T12:00:00Z`), all = [];
    for (let back = 28; back > 0; back -= 7) {
      const from = new Date(start); from.setUTCDate(from.getUTCDate() - back);
      all.push(...week(past, from.toISOString().slice(0, 10)).days);
    }
    const long = all.filter(d => d.day < today && d.total >= 60).map(d => ({ ...d, unsorted: sum(d.rows.filter(r => r.kind === 'unsorted').map(size)) }));
    // A day that is mostly not sorted has too little work and lost time to go by.
    const seen = long.filter(d => d.unsorted <= d.total / 2);
    return { seen, skipped: long.length - seen.length };
  }

  // Lost time in these days is only the least it can have been.
  const atLeast = w => w.days.some(d => d.day < HANDS_OFF_SEEN);

  // How one week went against the one before, as an average day. Weeks with few days seen are not compared.
  function against(now, before) {
    if (now.seen < 4 || before.seen < 4) return null;
    // Counting more than before is not the same as losing more.
    if (atLeast(before) && now.days.some(d => d.day >= HANDS_OFF_SEEN)) return null;
    const change = key => now[key] / now.seen - before[key] / before.seen;
    return { lost: change('lost'), drifts: change('drifts'), work: change('work') };
  }

  // How the last two weeks went, where no habit is sure yet. `weak`: the four hours that
  // lost more of their time than the rest of the day, on too many days for a coin toss.
  // In days with no pattern it still shows up about one time in four, so it is told as
  // not sure. `strong`: the two hours that held the most work, which is only a count.
  function lean(input) {
    const days = livedDays(input).slice(-14).map(d => ({ ...d, total: sum(d.rows.map(size)), lost: sum(d.rows.filter(isLost).map(size)) })).filter(d => d.total >= 60);
    if (days.length < 8) return { weak: null, strong: null };
    const weaks = [], strongs = [];
    for (let from = 7 * 60; from <= 22 * 60; from += 60) {
      const to = from + 240, seen = days.map(d => {
        const here = minutesIn(d.rows, from, to), lost = minutesIn(d.rows.filter(isLost), from, to);
        return { here, lost, rest: d.total - here, lostRest: d.lost - lost };
      }).filter(s => s.here >= 20 && s.rest >= 60);
      const total = key => sum(seen.map(s => s[key])), share = total('lost') / total('here'), other = total('lostRest') / total('rest');
      const worse = seen.filter(s => s.lost / s.here > s.lostRest / s.rest).length;
      if (seen.length >= 8 && byChance(worse, seen.length) <= .1 && share >= other * 1.25) {
        const [place] = biggest(days.flatMap(d => d.rows.filter(isLost)), r => r.place, r => overlap(r, from, to))[0];
        weaks.push({ from, to, place, of: seen.length, worse, gap: share - other, week: total('lost') / days.length * 7 });
      }
      const minutes = median(days.map(d => minutesIn(d.rows.filter(r => r.kind === 'work'), from, from + 120)));
      if (minutes >= 30) strongs.push({ from, to: from + 120, minutes });
    }
    const weak = weaks.sort((a, b) => b.gap - a.gap)[0] || null;
    return { weak, strong: strongs.filter(s => !weak || s.to <= weak.from || s.from >= weak.to).sort((a, b) => b.minutes - a.minutes)[0] || null };
  }

  // The best and the weak hours: the habit where it is sure, else how the last two weeks went.
  function hours(habits, input = []) {
    const has = id => habits.find(h => h.id === id), best = has('best'), worst = has('hours'), lately = lean(input);
    const apart = (a, b) => !a || !b || a.to <= b.from || a.from >= b.to;
    return { best, worst, good: best || (apart(lately.strong, worst) ? lately.strong : null), bad: worst || (apart(lately.weak, best) ? lately.weak : null) };
  }

  // Today is not over, so it says nothing about a usual day. Only its hours after
  // midnight count, for the evening before.
  function whole(days, today) {
    const past = days.filter(d => d.day < today).map(d => ({ day: d.day, rows: [...d.rows] }));
    const last = past.at(-1), now = days.find(d => d.day === today), before = new Date(`${today}T12:00:00Z`);
    before.setUTCDate(before.getUTCDate() - 1);
    if (now && last?.day === before.toISOString().slice(0, 10)) {
      last.rows.push(...now.rows.filter(r => r.start < DAY_STARTS).map(r => ({ ...r, start: r.start + 1440, end: r.end + 1440 })));
    }
    return past;
  }

  // The 90 minutes that held the most deep work, from the days `counted` gives. It
  // takes 8 days, and 20 minutes or more of it on at least 5 of them.
  function bestDeep(seen) {
    if (seen.length < 8) return null;
    const deep = seen.map(d => deepWork(d.rows).flatMap(s => s.rows)), found = [];
    for (let from = 8 * 60; from <= 22 * 60 + 30; from += 30) {
      const minutes = deep.map(rows => minutesIn(rows, from, from + 90));
      found.push({ from, to: from + 90, days: minutes.filter(m => m >= 20).length, of: seen.length, minutes: sum(minutes) / seen.length });
    }
    const best = found.sort((a, b) => b.minutes - a.minutes)[0];
    return best.days >= 5 ? best : null;
  }

  // Messages, and the part of social and sales sites that is used for work: each look is
  // short and comes back all day. `places` are the ones worth putting into two set times.
  const CHATS = ['Messages & email'], REACH = ['Social media', 'Sales & business'], TIMES = 15;
  function chats(w) {
    const all = new Map();
    w.days.forEach(d => {
      let last = null;
      d.rows.forEach(r => {
        const p = all.get(r.place) || { place: r.place, minutes: 0, chat: 0, reach: 0, work: 0, visits: 0 };
        all.set(r.place, p);
        p.minutes += size(r);
        if (CHATS.includes(r.topic)) p.chat += size(r);
        if (REACH.includes(r.topic)) p.reach += size(r);
        if (r.kind === 'work') p.work += size(r);
        if (!last || last.place !== r.place || r.start - last.end > 1) p.visits += 1;
        last = r;
      });
    });
    const places = [...all.values()].filter(p => p.visits >= 5 * w.seen && (p.chat * 2 >= p.minutes || (p.reach * 2 >= p.minutes && p.work >= p.minutes * .2)))
      .sort((a, b) => b.visits - a.visits).slice(0, 3);
    const visits = sum(places.map(p => p.visits)) / w.seen, minutes = sum(places.map(p => p.minutes)) / w.seen;
    return w.seen >= 3 && visits >= TIMES ? { places: places.map(p => p.place), visits, minutes, slot: Math.min(45, Math.max(15, Math.round(minutes / 30) * 15)) } : null;
  }

  // Two times for them: the first half hour after the deep work, as long as that is not in
  // the weak hours, and the calmest one that is 3 hours or more away. Without deep hours to
  // go by, the two calmest. Calm is where the least deep work is, while at the Mac.
  function chatTimes(seen, length, deep, weak) {
    const rows = seen.map(d => ({ all: d.rows, deep: deepWork(d.rows).flatMap(s => s.rows) })), all = [];
    const meets = (at, w) => w && at < w.to && at + length > w.from;
    for (let at = 9 * 60; at <= 21 * 60; at += 30) {
      if (meets(at, deep) || meets(at, weak) || rows.filter(d => minutesIn(d.all, at, at + length) >= length / 3).length * 2 < rows.length) continue;
      all.push({ at, cost: sum(rows.map(d => minutesIn(d.deep, at, at + length))) });
    }
    const after = all.find(x => deep && x.at === deep.to), pairs = [];
    (after ? [after] : all).forEach(a => all.forEach(b => { if (Math.abs(a.at - b.at) >= 180) pairs.push({ times: [a.at, b.at].sort((x, y) => x - y), cost: a.cost + b.cost }); }));
    return pairs.sort((a, b) => a.cost - b.cost)[0]?.times || null;
  }

  // The work of one week in four parts that add up to it: deep work, the same kind of work in
  // pieces too short for that, the `chats` places, and the rest.
  function workParts(w, chatPlaces = []) {
    const stretches = w.days.flatMap(d => deepWork(d.rows).map(s => ({ ...s, day: d.day }))), deep = new Set(stretches.flatMap(s => s.rows));
    const other = w.days.flatMap(d => d.rows).filter(r => r.kind === 'work' && !deep.has(r));
    const part = keep => { const rows = other.filter(keep); return { minutes: sum(rows.map(size)), places: biggest(rows, r => r.place, size) }; };
    const isChat = r => chatPlaces.includes(r.place), isShort = r => !isChat(r) && FOCUS.includes(r.topic) && !PLANNERS.includes(r.key);
    return { stretches, deep: sum(stretches.map(s => s.minutes)), short: part(isShort), chats: part(isChat), rest: part(r => !isChat(r) && !isShort(r)) };
  }
  // What the Week page says to do and an AI is told to plan with. `past` holds whole days.
  // On a Sunday the week is as good as over, so that is the one to look back on.
  function advice(past, today) {
    const monday = new Date(`${today}T12:00:00Z`), back = (monday.getUTCDay() + 6) % 7, isSunday = back === 6;
    monday.setUTCDate(monday.getUTCDate() - back - (isSunday ? 0 : 7));
    const now = week(past, monday.toISOString().slice(0, 10)), { seen } = counted(past, today), { bad, worst } = hours(find(past).habits, past);
    const deepest = bestDeep(seen), quick = chats(now);
    return { isSunday, now, seen, deepest, weak: bad, sure: !!worst, chats: quick, times: quick && chatTimes(seen, quick.slot, deepest, bad), work: workParts(now, quick?.places) };
  }
  return { find, tell, deepWork, week, against, advice, lean, whole, counted, atLeast, HANDS_OFF_SEEN, median, bestDeep, chats, chatTimes, workParts, NEEDS, slipsOf };
})();
