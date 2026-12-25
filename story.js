// The day told in order, from what the Mac saw. The time map (time-map.html)
// lists it, and the panel (index.html) reads from it since when an app is in use.
window.Story = (() => {
  // Eight colours out of Forest's own trees and flowers. Topics of one family share
  // one and are told apart by their icon. Lost time has the grey-brown of a dead tree.
  const TOPIC_COLOR = {
    'Coding': '#4a9fa6', 'AI tools': '#8c9fdc', 'Learning': '#74ad33', 'Design': '#9d79cc',
    'Writing & planning': '#de8a4f', 'Messages & email': '#35657a', 'Meetings': '#35657a',
    'Sales & business': '#79bd99', 'Social media': '#dd8fa0', 'Video & films': '#dd8fa0',
    'Music': '#dd8fa0', 'Shopping & travel': '#dd8fa0', 'News & reading': '#74ad33',
    'Games': '#dd8fa0', 'Mac & files': '#79bd99', 'Other': '#79bd99'
  };
  const KINDS = ['work', 'break', 'personal', 'distraction', 'unsorted'], STEP = 5;
  const list = value => Array.isArray(value) ? value : [];

  // "youtube.com" is an address; "YouTube" is what a person calls it.
  const SPELLED = { youtube: 'YouTube', linkedin: 'LinkedIn', github: 'GitHub', gitlab: 'GitLab', whatsapp: 'WhatsApp', tiktok: 'TikTok',
    chatgpt: 'ChatGPT', openai: 'OpenAI', deepseek: 'DeepSeek', soundcloud: 'SoundCloud', stackoverflow: 'Stack Overflow', primevideo: 'Prime Video' };
  // Parts of one site that people know by a name of their own.
  const HOSTS = { 'mail.google.com': 'Gmail', 'docs.google.com': 'Google Docs', 'calendar.google.com': 'Google Calendar',
    'drive.google.com': 'Google Drive', 'meet.google.com': 'Google Meet', 'gemini.google.com': 'Gemini', 'maps.google.com': 'Google Maps' };
  function placeName(name) {
    // WhatsApp's own name starts with a mark that cannot be seen.
    const plain = name.split(' · ')[0].replace(/[\u200e\u200f]/g, '').replace(/ \((site unknown|Alpha|Beta)\)$/, '');
    // What someone is building shows up as the address of their own Mac.
    if (/^localhost(:\d+)?$/.test(plain)) return 'Your local site';
    if (/\s/.test(plain) || !/^[^.]+(\.[^.]+)+$/.test(plain)) return plain;
    if (Object.hasOwn(HOSTS, plain)) return HOSTS[plain];
    const labels = plain.split('.');
    const site = labels.at(labels.length > 2 && /^(com|co|org|net|ac|gov)$/.test(labels.at(-2)) ? -3 : -2);
    return Object.hasOwn(SPELLED, site) ? SPELLED[site] : site[0].toUpperCase() + site.slice(1);
  }

  const readItem = i => ({ key: String(i.key), name: String(i.name || i.key), kind: KINDS.includes(i.kind) ? i.kind : 'unsorted',
    topic: Object.hasOwn(TOPIC_COLOR, i.topic) ? i.topic : 'Other', app: String(i.app || '') });
  // Rows of [start, end, place in `logKeys`], in minutes since midnight, and where the
  // page has a name, that too.
  function readLog(data) {
    const items = list(data.logKeys).map(readItem);
    return list(data.log).filter(x => Array.isArray(x) && items[x[2]] && x[1] > x[0]).map(x => ({ ...items[x[2]], title: typeof x[3] === 'string' ? x[3] : '', start: x[0], end: x[1] }));
  }

  const AWAY = 'away', UNSAVED = 'unsaved';
  const addTo = (map, key, amount) => map.set(key, (map.get(key) || 0) + amount);
  const ranked = map => [...map].sort((a, b) => b[1] - a[1]);
  const sum = values => [...values].reduce((a, b) => a + b, 0);
  // Whole minutes that add up to `total`, each as near to its own amount as can be.
  function wholeMinutes(exact, total) {
    const all = sum(exact), amounts = all ? exact.map(amount => amount * total / all) : exact;
    const whole = amounts.map(Math.floor), order = amounts.map((_, index) => index).sort((a, b) => amounts[b] % 1 - amounts[a] % 1);
    for (let index = 0, over = total - sum(whole); over > 0 && order.length; index++, over--) whole[order[index % order.length]]++;
    return whole;
  }

  // Tells the day as rows without a hole between them: each runs from its start to its
  // end, is named after the app or site that filled it, and its parts add up to its
  // length. `all` is what the Mac saw, `unsaved` the stretches [start, end] the user kept
  // out of it, and `lost` the day's lost minutes as told elsewhere, so that no page differs.
  function tellDay(all, nowMin, { rows: most = 18, shortest = 8, longGap = 10, speck = 3, lost: allLost, unsaved = [] } = {}) {
    const log = [...all.map(x => ({ ...x, place: placeName(x.name) })), ...unsaved.map(([start, end]) => ({ start, end, kind: UNSAVED, place: UNSAVED, title: '' }))]
      .filter(x => x.end > 0 && x.start < nowMin).map(x => ({ ...x, start: Math.max(0, x.start), end: Math.min(x.end, nowMin) })).sort((a, b) => a.start - b.start);
    // Stretches at the Mac, cut where nothing was touched for long. A minute or
    // two in the middle of such a gap is not a stretch of its own.
    let blocks = [];
    log.forEach(x => {
      const block = blocks.at(-1);
      if (block && x.start - block.end < longGap) block.end = Math.max(block.end, x.end); else blocks.push({ start: x.start, end: x.end });
    });
    blocks = blocks.filter((block, index) => block.end - block.start >= speck || (index === blocks.length - 1 && nowMin - block.end < longGap));
    if (!blocks.length) return [];
    if (nowMin - blocks.at(-1).end < longGap) blocks.at(-1).end = nowMin;
    blocks.forEach(block => { block.start = Math.floor(block.start); block.end = Math.max(block.start + 1, Math.floor(block.end)); });

    const within = (start, end) => log.map(x => ({ x, shared: Math.min(x.end, end) - Math.max(x.start, start) })).filter(({ shared }) => shared > 0);
    const sumBy = (found, name) => { const sums = new Map(); found.forEach(({ x, shared }) => addTo(sums, name(x), shared)); return sums; };
    // What took most of a stretch. Null if nothing was seen.
    const mostly = (start, end) => ranked(sumBy(within(start, end), x => x.place))[0]?.[0] ?? null;
    const join = rows => rows.reduce((kept, row) => {
      const before = kept.at(-1);
      if (before && before.block === row.block && (row.key === null || before.key === row.key)) before.end = row.end; else kept.push(row);
      return kept;
    }, []);
    let rows = [];
    blocks.forEach((block, index) => {
      const cells = [];
      for (let at = block.start; at < block.end; at = Math.min(block.end, (Math.floor(at / STEP) + 1) * STEP)) {
        const end = Math.min(block.end, (Math.floor(at / STEP) + 1) * STEP);
        cells.push({ block: index, start: at, end, key: mostly(at, end) });
      }
      rows.push(...join(cells));
    });
    // Short stretches join the longer one beside them, the shortest first, until the
    // day fits on the page. The neighbour is named after what the two were together.
    const size = row => row.end - row.start;
    for (;;) {
      const able = rows.filter(row => rows.some(other => other !== row && other.block === row.block));
      if (!able.length) break;
      const least = able.reduce((a, b) => size(b) < size(a) ? b : a);
      if (size(least) >= shortest && rows.length <= most) break;
      const at = rows.indexOf(least), beside = [rows[at - 1], rows[at + 1]].filter(row => row && row.block === least.block);
      const into = beside.reduce((a, b) => size(b) > size(a) ? b : a);
      const start = Math.min(into.start, least.start), end = Math.max(into.end, least.end);
      rows = join(rows.filter(row => row !== least).map(row => row === into ? { ...row, start, end, key: mostly(start, end) } : row));
    }
    // The long gaps between the stretches are rows too.
    const told = [];
    rows.forEach(row => {
      const before = told.at(-1);
      if (before && row.start > before.end) told.push({ key: AWAY, start: before.end, end: row.start });
      told.push(row);
    });
    const end = Math.floor(nowMin);
    if (end - told.at(-1).end >= longGap) told.push({ key: AWAY, start: told.at(-1).end, end });

    told.forEach(row => {
      const found = within(row.start, row.end), own = found.filter(({ x }) => x.place === row.key);
      row.minutes = size(row);
      // A place can be lost at one time and work at another, so each is a part.
      row.sums = sumBy(found, x => `${x.kind === 'distraction' ? 'lost' : 'fine'} ${x.place}`);
      row.lostExact = sum([...row.sums].filter(([key]) => key.startsWith('lost ')).map(([, minutes]) => minutes));
      // What the row is about, as its longest visit has it.
      const total = sum(own.map(({ shared }) => shared)), kinds = sumBy(own, x => x.key);
      row.item = own.length ? own.find(({ x }) => x.key === ranked(kinds)[0][0]).x : null;
      row.isLost = sum(own.filter(({ x }) => x.kind === 'distraction').map(({ shared }) => shared)) * 2 > total;
      const [page] = ranked(sumBy(own.filter(({ x }) => x.title), x => x.title));
      row.page = page && page[1] * 2 >= total ? page[0] : '';
    });
    // Rounded so that the rows add up to the day's lost time to the minute.
    const lost = wholeMinutes(told.map(row => row.lostExact), allLost ?? Math.round(sum(told.map(row => row.lostExact))));
    told.forEach((row, index) => {
      row.lost = Math.min(lost[index], row.minutes);
      const parts = ranked(row.sums).map(([key, minutes]) => ({ place: key.slice(5), lost: key.startsWith('lost '), minutes }));
      const bad = parts.filter(part => part.lost), fine = parts.filter(part => !part.lost);
      const free = Math.max(0, row.minutes - sum(parts.map(part => part.minutes)));
      const wholeBad = wholeMinutes(bad.map(part => part.minutes), row.lost), whole = wholeMinutes([...fine.map(part => part.minutes), free], row.minutes - row.lost);
      row.handsOff = whole.pop();
      bad.forEach((part, at) => { part.minutes = wholeBad[at]; });
      fine.forEach((part, at) => { part.minutes = whole[at]; });
      row.parts = parts.filter(part => part.minutes > 0).sort((a, b) => b.minutes - a.minutes);
      delete row.sums; delete row.lostExact; delete row.block;
    });
    return told;
  }

  // Since when the app or site in front has been in use, short visits elsewhere aside.
  function sinceWhen(log, name) {
    const place = placeName(name);
    let since = null, edge = null;
    for (const x of [...log].reverse()) {
      if (edge !== null && edge - x.end > 5) break;
      if (placeName(x.name) === place) since = edge = x.start;
      else if (edge === null) edge = x.end;
    }
    return since;
  }

  return { TOPIC_COLOR, AWAY, UNSAVED, placeName, readItem, readLog, addTo, ranked, tellDay, sinceWhen };
})();
