// Day and Week charts for the time map. The pure maths is on window.Dashboard
// so node can test it; the page paints only when document exists.
(function (root) {
  'use strict';

  const KIND_ORDER = ['coding', 'writing', 'research', 'communication', 'break', 'distraction', 'other'];
  const KIND_LABEL = {
    coding: 'Coding', writing: 'Writing', research: 'Research', communication: 'Communication',
    break: 'Planned break', distraction: 'Distracted', other: 'Other'
  };
  // Each colour is a name dashboard.css fills in, once for a light card and once for a dark one.
  const KIND_COLOR = {
    coding: 'var(--coding)', writing: 'var(--writing)', research: 'var(--research)', communication: 'var(--communication)',
    break: 'var(--break)', distraction: 'var(--distraction)', other: 'var(--other)'
  };
  const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
  const HOST_BRAND = {
    'mail.google.com': 'gmail', 'docs.google.com': 'googledocs', 'calendar.google.com': 'googlecalendar',
    'drive.google.com': 'googledrive', 'meet.google.com': 'googlemeet', 'chatgpt.com': 'openai',
    'twitter.com': 'x', 'x.com': 'x'
  };

  const pad2 = n => (n < 10 ? '0' : '') + n;
  const num = v => { const n = Number(v); return Number.isFinite(n) ? n : 0; };
  const list = v => Array.isArray(v) ? v : [];

  function parts(iso) {
    const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(iso || ''));
    return m ? { y: +m[1], m: +m[2], d: +m[3] } : null;
  }

  function addDays(iso, n) {
    const p = parts(iso);
    if (!p) return String(iso || '');
    const dt = new Date(p.y, p.m - 1, p.d + n);
    return dt.getFullYear() + '-' + pad2(dt.getMonth() + 1) + '-' + pad2(dt.getDate());
  }

  function mondayOf(iso) {
    const p = parts(iso);
    if (!p) return String(iso || '');
    const day = new Date(p.y, p.m - 1, p.d).getDay();
    return addDays(iso, day === 0 ? -6 : 1 - day);
  }

  function todayISO() {
    const dt = new Date();
    return dt.getFullYear() + '-' + pad2(dt.getMonth() + 1) + '-' + pad2(dt.getDate());
  }

  function dayTitle(iso, today) {
    const p = parts(iso);
    if (!p) return '';
    const month = MONTHS[p.m - 1] + ' ' + p.d;
    if (today) return 'Today, ' + month;
    return WEEKDAYS[new Date(p.y, p.m - 1, p.d).getDay()] + ', ' + month;
  }

  function weekTitle(start, end) {
    const a = parts(start), b = parts(end);
    if (!a || !b) return '';
    if (a.m === b.m && a.y === b.y) return MONTHS[a.m - 1] + ' ' + a.d + ' – ' + b.d;
    return MONTHS[a.m - 1] + ' ' + a.d + ' – ' + MONTHS[b.m - 1] + ' ' + b.d;
  }

  function fmtDur(seconds) {
    const minutes = Math.max(0, Math.round(num(seconds) / 60));
    if (minutes < 60) return minutes + 'm';
    const h = Math.floor(minutes / 60), rem = minutes % 60;
    return rem ? h + 'h ' + rem + 'm' : h + 'h';
  }

  function fmtLong(seconds) {
    const minutes = Math.max(0, Math.round(num(seconds) / 60));
    const h = Math.floor(minutes / 60), m = minutes % 60;
    const hours = h + (h === 1 ? ' hour' : ' hours');
    const mins = m + (m === 1 ? ' minute' : ' minutes');
    return { hours: hours, minutes: mins, text: hours + ' ' + mins };
  }

  function fmtClock(min) {
    let m = Math.round(num(min));
    m = ((m % 1440) + 1440) % 1440;
    let h = Math.floor(m / 60);
    const minute = m % 60;
    const ap = h >= 12 ? 'pm' : 'am';
    h = h % 12;
    if (h === 0) h = 12;
    return h + ':' + pad2(minute) + ' ' + ap.toUpperCase();
  }

  function fmtHour(min) {
    let h = Math.floor(num(min) / 60);
    const ap = h >= 12 && h < 24 ? 'pm' : 'am';
    h = ((h % 24) + 24) % 24;
    const ap2 = h >= 12 ? 'pm' : 'am';
    let hour = h % 12;
    if (hour === 0) hour = 12;
    return hour + ' ' + (min >= 1440 ? ap : ap2).toUpperCase();
  }

  function fmtChange(seconds) {
    if (seconds === null || seconds === undefined || !Number.isFinite(Number(seconds))) return null;
    const n = Number(seconds);
    if (Math.abs(n) < 60) return 'same';
    return (n < 0 ? '↓ ' : '↑ ') + fmtDur(Math.abs(n));
  }

  function fmtSpan(start, end) {
    return fmtClock(start) + ' – ' + fmtClock(end);
  }

  // Previous is disabled at the first saved day, next at the last. Both stay
  // disabled when nothing has been saved (earliest and latest are null).
  function atBound(date, earliest, latest, dir) {
    if (dir < 0) return !earliest || String(date) <= String(earliest);
    return !latest || String(date) >= String(latest);
  }

  function hourRange(blocks) {
    let start = 7 * 60, end = 23 * 60;
    list(blocks).forEach(b => {
      if (b && typeof b.start === 'number' && b.start < start) start = Math.floor(b.start / 60) * 60;
      if (b && typeof b.end === 'number' && b.end > end) end = Math.ceil(b.end / 60) * 60;
    });
    start = Math.max(0, start);
    end = Math.min(24 * 60, Math.max(end, start + 60));
    return { start: start, end: end };
  }

  function overlapMinutes(block, start, end) {
    if (!block) return 0;
    const a = Math.max(num(block.start), start);
    const c = Math.min(num(block.end), end);
    return c > a ? c - a : 0;
  }

  function squares(blocks, kind, range) {
    const span = range && range.end > range.start ? range : hourRange(blocks);
    const out = [];
    for (let t = span.start; t < span.end; t += 15) {
      let mins = 0;
      list(blocks).forEach(b => { if (b && b.kind === kind) mins += overlapMinutes(b, t, t + 15); });
      out.push({ start: t, end: t + 15, frac: Math.min(1, mins / 15), seconds: Math.round(mins * 60) });
    }
    return out;
  }

  function frontSquares(blocks, range) {
    const span = range && range.end > range.start ? range : hourRange(blocks);
    const out = [];
    for (let t = span.start; t < span.end; t += 15) {
      const mins = {};
      list(blocks).forEach(b => {
        if (!b || !b.kind) return;
        const hit = overlapMinutes(b, t, t + 15);
        if (hit) mins[b.kind] = (mins[b.kind] || 0) + hit;
      });
      let kind = '', best = 0;
      KIND_ORDER.forEach(name => { if ((mins[name] || 0) > best) { best = mins[name]; kind = name; } });
      out.push({ start: t, end: t + 15, kind: kind, frac: best / 15, seconds: Math.round(best * 60) });
    }
    return out;
  }

  function heatCells(blocks, range) {
    const span = range && range.end > range.start ? range : hourRange(blocks);
    const out = [];
    for (let t = span.start; t < span.end; t += 5) {
      const mins = {};
      list(blocks).forEach(b => {
        if (!b || !b.kind) return;
        const hit = overlapMinutes(b, t, t + 5);
        if (hit) mins[b.kind] = (mins[b.kind] || 0) + hit;
      });
      let kind = '', best = 0;
      KIND_ORDER.forEach(name => { if ((mins[name] || 0) > best) { best = mins[name]; kind = name; } });
      let tone = '';
      if (kind === 'distraction') tone = 'drift';
      else if (kind === 'communication' || kind === 'other') tone = 'mid';
      else if (kind === 'coding' || kind === 'writing' || kind === 'research') tone = 'deep';
      out.push({ start: t, end: t + 5, kind: kind, tone: tone, frac: best / 5, seconds: Math.round(best * 60) });
    }
    return out;
  }

  function distractionSpans(blocks, range) {
    const span = range && range.end > range.start ? range : hourRange(blocks);
    return list(blocks).filter(b => b && b.kind === 'distraction' && b.end > b.start).map(b => ({
      start: Math.max(span.start, b.start),
      end: Math.min(span.end, b.end),
      place: b.place || null
    })).filter(b => b.end > b.start);
  }

  const WORKING = { coding: true, writing: true, research: true, communication: true };

  // When a day began and ended, and how much of it was counted.
  function dayEdges(blocks) {
    const rows = list(blocks).filter(b => b && b.end > b.start);
    if (!rows.length) return null;
    return {
      start: Math.min(...rows.map(b => b.start)), end: Math.max(...rows.map(b => b.end)),
      seconds: rows.reduce((sum, b) => sum + (b.end - b.start) * 60, 0)
    };
  }

  // Work against drift, in whole percent of the two. Breaks and the rest take no side.
  function focusShare(blocks) {
    let work = 0, drift = 0;
    list(blocks).forEach(b => {
      if (!b || !(b.end > b.start)) return;
      if (WORKING[b.kind]) work += b.end - b.start;
      else if (b.kind === 'distraction') drift += b.end - b.start;
    });
    return work + drift > 0 ? Math.round(work / (work + drift) * 100) : null;
  }

  // Minutes of work and of drift in each hour of the clock, over all the days given.
  function hourFocus(days) {
    const hours = [];
    for (let h = 0; h < 24; h++) hours.push({ hour: h, work: 0, drift: 0 });
    list(days).forEach(day => list(day && day.blocks).forEach(b => {
      if (!b || !(b.end > b.start)) return;
      const side = WORKING[b.kind] ? 'work' : b.kind === 'distraction' ? 'drift' : '';
      if (!side) return;
      for (let h = Math.max(0, Math.floor(b.start / 60)); h < 24 && h * 60 < b.end; h++) hours[h][side] += overlapMinutes(b, h * 60, h * 60 + 60);
    }));
    return hours;
  }

  // The two hours in a row with the largest share of `side`, among those with an hour or more to judge by.
  function bestWindow(hours, side) {
    let best = null;
    for (let h = 0; h + 1 < list(hours).length; h++) {
      const work = hours[h].work + hours[h + 1].work, drift = hours[h].drift + hours[h + 1].drift;
      if (work + drift < 60) continue;
      const share = (side === 'drift' ? drift : work) / (work + drift);
      if (!best || share > best.share) best = { from: h, to: h + 2, share: share, percent: Math.round(share * 100) };
    }
    return best;
  }

  function median(values) {
    const sorted = list(values).filter(Number.isFinite).sort((a, b) => a - b);
    if (!sorted.length) return null;
    const mid = sorted.length >> 1;
    return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
  }

  // Largest remainder, so the parts of a donut add to 100.
  function percents(values) {
    const nums = list(values).map(num);
    const sum = nums.reduce((s, n) => s + n, 0);
    if (!(sum > 0)) return nums.map(() => 0);
    const raw = nums.map(n => n / sum * 100);
    const floors = raw.map(n => Math.floor(n));
    let left = 100 - floors.reduce((s, n) => s + n, 0);
    const order = raw.map((n, i) => [n - floors[i], i]).sort((a, b) => b[0] - a[0] || a[1] - b[1]);
    const out = floors.slice();
    for (let i = 0; i < left; i++) out[order[i % order.length][1]] += 1;
    return out;
  }

  function donut(kinds) {
    const rows = list(kinds).filter(k => k && num(k.seconds) > 0);
    const total = rows.reduce((s, k) => s + num(k.seconds), 0);
    const pct = percents(rows.map(k => num(k.seconds)));
    // A hair between the parts. More than that and a small kind shrinks to a dot.
    const gap = 0.035;
    let angle = -Math.PI / 2;
    return rows.map((k, i) => {
      const span = total ? num(k.seconds) / total * Math.PI * 2 : 0;
      const start = angle + Math.min(gap, span) / 2;
      const end = angle + span - Math.min(gap, span) / 2;
      angle += span;
      return { kind: k.kind, seconds: num(k.seconds), percent: pct[i], start: start, end: end };
    });
  }

  function tileShows(w, h) {
    if (h < 22 && w < 48) return 'logo';
    if (h < 36 || w < 70) return 'name';
    return 'full';
  }

  function worst(row, side) {
    if (!row.length || !(side > 0)) return Infinity;
    const area = row.reduce((s, it) => s + it.area, 0);
    const thick = area / side;
    let score = 0;
    row.forEach(it => {
      const extent = thick > 0 ? it.area / thick : 0;
      const ratio = extent > 0 ? Math.max(thick / extent, extent / thick) : Infinity;
      if (ratio > score) score = ratio;
    });
    return score;
  }

  function paintRow(row, x, y, w, h, out) {
    const area = row.reduce((s, it) => s + it.area, 0);
    const wide = w >= h;
    const side = wide ? h : w;
    let thick = side > 0 ? area / side : 0;
    thick = Math.min(thick, wide ? w : h);
    let offset = 0;
    row.forEach((it, i) => {
      const extent = i === row.length - 1 ? Math.max(0, side - offset) : (thick > 0 ? it.area / thick : 0);
      const safe = Math.max(0, extent);
      if (wide) out.push({ key: it.key, value: it.value, x: x, y: y + offset, w: Math.max(0, thick), h: safe });
      else out.push({ key: it.key, value: it.value, x: x + offset, y: y, w: safe, h: Math.max(0, thick) });
      offset += safe;
    });
    if (wide) return { x: x + thick, y: y, w: Math.max(0, w - thick), h: h };
    return { x: x, y: y + thick, w: w, h: Math.max(0, h - thick) };
  }

  function squarify(rest, row, x, y, w, h, out) {
    if (!(w > 0) || !(h > 0)) return;
    if (!rest.length) {
      if (row.length) paintRow(row, x, y, w, h, out);
      return;
    }
    const side = Math.min(w, h);
    if (!row.length) {
      squarify(rest.slice(1), [rest[0]], x, y, w, h, out);
      return;
    }
    const score = worst(row, side);
    const grown = row.concat([rest[0]]);
    if (worst(grown, side) <= score) {
      squarify(rest.slice(1), grown, x, y, w, h, out);
      return;
    }
    const next = paintRow(row, x, y, w, h, out);
    squarify(rest, [], next.x, next.y, next.w, next.h, out);
  }

  // items: [{key, value}] in the order to keep. box: {x, y, w, h}.
  // A week of real use holds dozens of places, most of them a minute or two. Each kind
  // keeps its largest few; the rest become one row that says how many they are.
  const TREE_KEEP = 6, TREE_LEAST = 0.04, FLOW_KEEP = 4, FLOW_LEAST = 0.02;

  // One row per name and kind: "in.pinterest.com" and "pinterest.com" are one place to a person.
  function tidyPlaces(places, nameOf) {
    const rows = new Map();
    list(places).forEach(row => {
      if (!row || !row.place || !(num(row.seconds) > 0)) return;
      const name = (nameOf ? nameOf(row.place) : row.place.name) || 'Somewhere';
      const key = row.kind + '\n' + name;
      const got = rows.get(key);
      if (!got) {
        rows.set(key, { place: Object.assign({}, row.place, { name: name }), kind: row.kind, seconds: num(row.seconds),
          change: row.change === null || row.change === undefined ? null : num(row.change) });
        return;
      }
      got.seconds += num(row.seconds);
      // The week before is known for the place only when it is known for every part of it.
      got.change = got.change === null || row.change === null || row.change === undefined ? null : got.change + num(row.change);
    });
    return [...rows.values()].sort((a, b) => b.seconds - a.seconds);
  }

  // The largest `keep` rows that are each at least `least` seconds, then one row for the rest.
  function fewer(rows, keep, least) {
    const sorted = list(rows).filter(row => row && num(row.seconds) > 0).sort((a, b) => num(b.seconds) - num(a.seconds));
    let cut = 0;
    while (cut < sorted.length && cut < keep && num(sorted[cut].seconds) >= least) cut++;
    // The largest always shows, and "1 more" would hide a name to save nothing.
    if (!cut && sorted.length) cut = 1;
    if (sorted.length - cut <= 1) return sorted;
    const rest = sorted.slice(cut);
    return sorted.slice(0, cut).concat([{
      more: rest.length, kind: rest[0].kind, change: null,
      seconds: rest.reduce((sum, row) => sum + num(row.seconds), 0),
      place: { name: rest.length + ' more', app: null, site: null }
    }]);
  }

  function treemap(items, box) {
    const listIn = list(items).filter(it => it && num(it.value) > 0).map(it => ({ key: it.key, value: num(it.value) }));
    const sum = listIn.reduce((s, it) => s + it.value, 0);
    if (!listIn.length || !box || !(box.w > 0) || !(box.h > 0) || !(sum > 0)) return [];
    const scale = box.w * box.h / sum;
    const out = [];
    squarify(listIn.map(it => ({ key: it.key, value: it.value, area: it.value * scale })), [], box.x, box.y, box.w, box.h, out);
    return out;
  }

  function flow(input, height) {
    const empty = { left: null, mid: [], right: [], links: [] };
    const source = input || {};
    const kinds = list(source.kinds).filter(k => k && k.kind !== 'break' && num(k.seconds) > 0);
    const total = kinds.reduce((s, k) => s + num(k.seconds), 0);
    if (!(total > 0) || !(height > 0)) return empty;

    const byName = new Map();
    const shown = [];
    kinds.forEach(k => {
      const mine = list(source.places).filter(row => row && row.place && row.kind === k.kind && num(row.seconds) > 0);
      fewer(mine, FLOW_KEEP, total * FLOW_LEAST).forEach(row => shown.push(row));
    });
    shown.forEach(row => {
      const name = row.place.name || 'Somewhere';
      const key = row.more ? 'more:' + row.kind : name;
      const got = byName.get(key) || { key: key, name: name, place: row.more ? null : row.place, more: row.more || 0, byKind: {} };
      got.byKind[row.kind] = (got.byKind[row.kind] || 0) + num(row.seconds);
      byName.set(key, got);
    });
    kinds.forEach(k => {
      let sum = 0;
      byName.forEach(row => { sum += row.byKind[k.kind] || 0; });
      if (!(sum > 0)) return;
      const scale = num(k.seconds) / sum;
      byName.forEach(row => { if (row.byKind[k.kind]) row.byKind[k.kind] *= scale; });
    });
    byName.forEach(row => {
      row.seconds = Object.keys(row.byKind).reduce((s, key) => s + row.byKind[key], 0);
    });

    const rights = [...byName.values()].filter(row => row.seconds > 0).sort((a, b) => {
      const primary = row => {
        let best = '', bestN = -1, bestAt = 999;
        kinds.forEach((k, i) => {
          const n = row.byKind[k.kind] || 0;
          if (n > bestN) { bestN = n; best = k.kind; bestAt = i; }
        });
        return [bestAt, best];
      };
      const pa = primary(a), pb = primary(b);
      if (pa[0] !== pb[0]) return pa[0] - pb[0];
      // The rest of a kind closes its group, however large it adds up to.
      if (!a.more !== !b.more) return a.more ? 1 : -1;
      return b.seconds - a.seconds;
    });

    const gap = 8;
    const maxN = Math.max(1, kinds.length, rights.length);
    const scale = Math.max(0, height - gap * (maxN - 1)) / total;
    const stack = rows => {
      let y = 0;
      return rows.map(row => {
        const h = row.seconds * scale;
        const node = Object.assign({}, row, { y: y, h: h });
        y += h + gap;
        return node;
      });
    };
    const mid = stack(kinds.map(k => ({ kind: k.kind, seconds: num(k.seconds) }))).map(n => Object.assign(n, {
      percent: Math.round(n.seconds / total * 100)
    }));
    const right = stack(rights).map(n => Object.assign(n, { percent: Math.round(n.seconds / total * 100) }));
    const left = { name: 'All tracked work and drift', seconds: total, y: 0, h: total * scale, percent: 100 };
    const links = mid.map(n => ({ from: 'all', to: n.kind, kind: n.kind, seconds: n.seconds, y0: n.y, y1: n.y, h: n.h }));
    const fromY = {}, toY = {};
    mid.forEach(n => { fromY[n.kind] = n.y; });
    right.forEach(n => { toY[n.key] = n.y; });
    mid.forEach(n => {
      right.forEach(r => {
        const seconds = r.byKind[n.kind] || 0;
        if (!(seconds > 0)) return;
        const h = seconds * scale;
        links.push({ from: n.kind, to: r.key, kind: n.kind, seconds: seconds, y0: fromY[n.kind], y1: toY[r.key], h: h });
        fromY[n.kind] += h;
        toY[r.key] += h;
      });
    });
    return { left: left, mid: mid, right: right, links: links };
  }

  // Fritsch–Carlson monotone cubic, so a peak does not overshoot.
  function monotonePath(points) {
    const pts = list(points).filter(p => p && Number.isFinite(p.x) && Number.isFinite(p.y));
    if (!pts.length) return '';
    if (pts.length === 1) return 'M ' + pts[0].x + ' ' + pts[0].y;
    const n = pts.length, d = [], m = [];
    for (let i = 0; i < n - 1; i++) {
      const dx = pts[i + 1].x - pts[i].x;
      d.push(dx === 0 ? 0 : (pts[i + 1].y - pts[i].y) / dx);
    }
    m.push(d[0]);
    for (let i = 1; i < n - 1; i++) m.push(d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2);
    m.push(d[n - 2]);
    for (let i = 0; i < n - 1; i++) {
      if (d[i] === 0) { m[i] = 0; m[i + 1] = 0; continue; }
      const a = m[i] / d[i], b = m[i + 1] / d[i], s = a * a + b * b;
      if (s > 9) {
        const t = 3 / Math.sqrt(s);
        m[i] = t * a * d[i];
        m[i + 1] = t * b * d[i];
      }
    }
    let path = 'M ' + pts[0].x + ' ' + pts[0].y;
    for (let i = 0; i < n - 1; i++) {
      const dx = pts[i + 1].x - pts[i].x;
      path += ' C ' + (pts[i].x + dx / 3) + ' ' + (pts[i].y + m[i] * dx / 3)
        + ', ' + (pts[i + 1].x - dx / 3) + ' ' + (pts[i + 1].y - m[i + 1] * dx / 3)
        + ', ' + pts[i + 1].x + ' ' + pts[i + 1].y;
    }
    return path;
  }

  const api = {
    KIND_ORDER: KIND_ORDER, KIND_LABEL: KIND_LABEL, KIND_COLOR: KIND_COLOR,
    addDays: addDays, mondayOf: mondayOf, todayISO: todayISO, dayTitle: dayTitle, weekTitle: weekTitle,
    fmtDur: fmtDur, fmtLong: fmtLong, fmtClock: fmtClock, fmtHour: fmtHour, fmtChange: fmtChange, fmtSpan: fmtSpan,
    atBound: atBound, hourRange: hourRange, squares: squares, frontSquares: frontSquares, heatCells: heatCells,
    distractionSpans: distractionSpans, percents: percents, donut: donut, tileShows: tileShows, treemap: treemap,
    flow: flow, monotonePath: monotonePath, tidyPlaces: tidyPlaces, fewer: fewer,
    dayEdges: dayEdges, focusShare: focusShare, hourFocus: hourFocus, bestWindow: bestWindow, median: median
  };

  function install() {
    const NS = 'http://www.w3.org/2000/svg';
    ['dashDay', 'dashWeek'].forEach(id => {
      const node = document.getElementById(id);
      if (node) node.classList.add('dash');
    });
    const el = (tag, cls, text) => {
      const node = document.createElement(tag);
      if (cls) node.className = cls;
      if (text != null && text !== '') node.textContent = text;
      return node;
    };
    const svgEl = (tag, attrs) => {
      const node = document.createElementNS(NS, tag);
      Object.keys(attrs || {}).forEach(key => {
        const value = String(attrs[key]);
        // A colour named in the stylesheet goes in as style: var() is not read in every attribute.
        if (value.indexOf('var(') === 0) node.style.setProperty(key, value);
        else node.setAttribute(key, attrs[key]);
      });
      return node;
    };

    let tab = 'today';
    let dayDate = '';
    let weekStart = '';
    let dayLock = '';
    let weekLock = '';
    let dayPayload = null;
    let weekPayload = null;
    let dayBounds = { earliest: null, latest: null };
    let weekBounds = { earliest: null, latest: null };
    let timer = 0;

    function post(name, body) {
      const handlers = root.webkit && root.webkit.messageHandlers;
      const handler = handlers && handlers[name];
      if (handler) handler.postMessage(body);
    }

    function ask(view, date) {
      post('screenTime', { action: 'dashboard', view: view, date: date });
    }

    function live() {
      if (tab === 'today') return dayDate === todayISO();
      if (tab === 'rules') return weekStart === mondayOf(todayISO());
      return false;
    }

    function arm() {
      if (timer) clearInterval(timer);
      timer = 0;
      if (!live() || document.visibilityState === 'hidden') return;
      timer = setInterval(() => {
        if (document.visibilityState === 'hidden' || !live()) return;
        if (tab === 'today') ask('day', dayDate);
        else if (tab === 'rules') ask('week', weekStart);
      }, 60000);
    }

    function putNav(rootNode, node) {
      const slot = document.getElementById('dashNav');
      if (slot) slot.replaceChildren(node);
      else rootNode.append(node);
    }

    function shown(name) {
      tab = name;
      const on = name === 'today' || name === 'rules';
      document.body.classList.toggle('dash-on', on);
      if (!on) {
        const slot = document.getElementById('dashNav');
        if (slot) slot.replaceChildren();
        if (timer) clearInterval(timer);
        timer = 0;
        return;
      }
      if (name === 'today') {
        if (!dayDate) dayDate = todayISO();
        dayLock = dayDate;
        paintDay();
        ask('day', dayDate);
      } else {
        if (!weekStart) weekStart = mondayOf(todayISO());
        weekLock = weekStart;
        paintWeek();
        ask('week', weekStart);
      }
      arm();
    }

    // "youtube.com" is an address; "YouTube" is what a person calls it. The other pages say it this way too.
    function nameOf(place) {
      const name = place && place.name ? String(place.name) : '';
      return name && root.Story && root.Story.placeName ? root.Story.placeName(name) : name;
    }
    function rename(place) { if (place && place.name) place.name = nameOf(place); }

    function onData(payload) {
      if (!payload || (payload.view !== 'day' && payload.view !== 'week')) return;
      if (payload.view === 'day' && payload.day) {
        list(payload.day.blocks).forEach(block => rename(block && block.place));
        list(payload.day.drifts).forEach(drift => rename(drift && drift.place));
        rename(payload.day.pattern && payload.day.pattern.longest && payload.day.pattern.longest.place);
      } else if (payload.view === 'week' && payload.week) {
        list(payload.week.days).forEach(day => list(day && day.blocks).forEach(block => rename(block && block.place)));
        payload.week.places = tidyPlaces(payload.week.places, nameOf);
        const detail = payload.week.detail || {};
        list(detail.pulls).forEach(pull => rename(pull && pull.place));
        rename(detail.first && detail.first.place);
      }
      if (payload.view === 'day' && payload.day) {
        if (dayLock && payload.day.date !== dayLock) return;
        dayPayload = payload;
        dayBounds = { earliest: payload.day.earliest || null, latest: payload.day.latest || null };
        if (tab === 'today') paintDay();
      } else if (payload.view === 'week' && payload.week) {
        if (weekLock && payload.week.start !== weekLock) return;
        weekPayload = payload;
        weekBounds = { earliest: payload.week.earliest || null, latest: payload.week.latest || null };
        if (tab === 'rules') paintWeek();
      }
    }

    // A day picked on the Week page opens on the Day page.
    function openDay(date) {
      dayDate = date;
      dayLock = date;
      if (!dayPayload || dayPayload.day.date !== date) dayPayload = null;
      const button = document.getElementById('tabToday');
      if (button) button.click();
      else shown('today');
    }

    function shiftDay(dir) {
      if (atBound(dayDate, dayBounds.earliest, dayBounds.latest, dir)) return;
      dayDate = addDays(dayDate, dir);
      dayLock = dayDate;
      if (!dayPayload || dayPayload.day.date !== dayDate) dayPayload = null;
      paintDay();
      ask('day', dayDate);
      arm();
    }

    function shiftWeek(dir) {
      const end = weekPayload && weekPayload.week && weekPayload.week.start === weekStart ? weekPayload.week.end : addDays(weekStart, 6);
      if (dir < 0 && atBound(weekStart, weekBounds.earliest, weekBounds.latest, -1)) return;
      if (dir > 0 && atBound(end, weekBounds.earliest, weekBounds.latest, 1)) return;
      weekStart = addDays(weekStart, dir * 7);
      weekLock = weekStart;
      if (!weekPayload || weekPayload.week.start !== weekStart) weekPayload = null;
      paintWeek();
      ask('week', weekStart);
      arm();
    }

    function brandOf(place) {
      const icons = root.Icons && root.Icons.brands;
      if (!place || !icons) return null;
      const host = String(place.site || '').toLowerCase();
      let slug = HOST_BRAND[host] || '';
      if (!slug && host && root.Story && root.Story.placeName) slug = String(root.Story.placeName(host)).toLowerCase().replace(/[^a-z0-9]/g, '');
      if (!slug && place.name) slug = String(place.name).toLowerCase().replace(/[^a-z0-9]/g, '');
      return icons[slug] || null;
    }

    function logo(place, px) {
      const box = el('span', 'dash-logo');
      box.style.width = px + 'px';
      box.style.height = px + 'px';
      const name = place && place.name ? String(place.name) : '';
      const letter = () => {
        box.classList.add('letter');
        box.textContent = (name.replace(/^The /, '').trim()[0] || '?').toUpperCase();
      };
      const brand = () => {
        const found = brandOf(place);
        if (!found) { letter(); return; }
        box.classList.add('brand');
        const node = svgEl('svg', { viewBox: '0 0 24 24', 'aria-hidden': 'true' });
        node.append(svgEl('path', { d: found[1], fill: found[0] }));
        box.replaceChildren(node);
      };
      if (place && place.app) {
        const img = el('img');
        img.alt = '';
        img.width = px;
        img.height = px;
        img.onerror = () => { img.onerror = null; brand(); };
        img.src = 'timepass-icon://app/' + encodeURIComponent(place.app);
        box.append(img);
        return box;
      }
      if (brandOf(place)) brand();
      else letter();
      return box;
    }

    function nav(label, prevLabel, nextLabel, prevOff, nextOff, onPrev, onNext) {
      const row = el('div', 'dash-nav');
      const prev = el('button', 'dash-arrow');
      prev.type = 'button';
      prev.setAttribute('aria-label', prevLabel);
      prev.disabled = prevOff;
      prev.append(chevron(-1));
      prev.onclick = onPrev;
      const next = el('button', 'dash-arrow');
      next.type = 'button';
      next.setAttribute('aria-label', nextLabel);
      next.disabled = nextOff;
      next.append(chevron(1));
      next.onclick = onNext;
      row.append(prev, el('h2', 'dash-date', label), next);
      return row;
    }

    function chevron(dir) {
      const node = svgEl('svg', { viewBox: '0 0 16 16', 'aria-hidden': 'true' });
      node.append(svgEl('path', {
        d: dir < 0 ? 'M10 3 L5 8 L10 13' : 'M6 3 L11 8 L6 13',
        fill: 'none', stroke: 'currentColor', 'stroke-width': '1.8', 'stroke-linecap': 'round', 'stroke-linejoin': 'round'
      }));
      return node;
    }

    function waiting(text) {
      return el('p', 'dash-wait', text);
    }

    function blank(text) {
      return el('p', 'dash-blank', text);
    }

    function hours(range) {
      const row = el('div', 'dash-hours');
      const span = range.end - range.start;
      // A whole day of hour labels runs into itself; every second one reads.
      const step = span > 10 * 60 ? 120 : 60;
      for (let t = range.start; t <= range.end; t += step) {
        const pct = span ? (t - range.start) / span * 100 : 0;
        const label = el('span', '', fmtHour(t === 1440 ? 0 : t));
        label.style.left = pct + '%';
        if (pct > 96) label.style.transform = 'translateX(-100%)';
        else if (pct > 4) label.style.transform = 'translateX(-50%)';
        row.append(label);
      }
      return row;
    }

    function kindDot(kind) {
      const dot = el('i', 'dash-dot');
      dot.style.background = KIND_COLOR[kind] || 'var(--other)';
      return dot;
    }

    function squareTitle(start, end, label, seconds, frac) {
      if (!(frac > 0)) return fmtSpan(start, end) + ' · ' + label + ' · none';
      return fmtSpan(start, end) + ' · ' + label + ' · ' + fmtDur(seconds);
    }

    function paintSquares(blocks, range, perKind) {
      const wrap = el('div', 'dash-wf');
      const present = {};
      const took = {};
      list(blocks).forEach(b => {
        if (!b || !b.kind) return;
        present[b.kind] = true;
        took[b.kind] = (took[b.kind] || 0) + Math.max(0, num(b.end) - num(b.start)) * 60;
      });
      const rows = perKind
        ? KIND_ORDER.filter(kind => kind !== 'distraction' && (kind !== 'other' || present.other))
        : null;
      if (perKind) {
        rows.forEach(kind => {
          const slots = squares(blocks, kind, range);
          const row = el('div', 'dash-wf-row');
          const name = el('span', 'dash-wf-name');
          name.append(kindDot(kind), document.createTextNode(KIND_LABEL[kind]));
          const grid = el('div', 'dash-sqs');
          grid.style.setProperty('--n', String(slots.length));
          slots.forEach(slot => {
            const cell = el('i', 'dash-sq' + (slot.frac >= 0.999 ? ' on' : slot.frac > 0 ? ' part' : ''));
            if (slot.frac > 0) cell.style.background = slot.frac >= 0.999 ? KIND_COLOR[kind] : mix(KIND_COLOR[kind], 0.45);
            cell.title = squareTitle(slot.start, slot.end, KIND_LABEL[kind], slot.seconds, slot.frac);
            grid.append(cell);
          });
          row.append(name, grid, el('span', 'dash-wf-end', took[kind] ? fmtDur(took[kind]) : ''));
          wrap.append(row);
        });
        const spans = distractionSpans(blocks, range);
        const row = el('div', 'dash-wf-row');
        const name = el('span', 'dash-wf-name');
        name.append(kindDot('distraction'), document.createTextNode(KIND_LABEL.distraction));
        const track = el('div', 'dash-track');
        const spanMin = range.end - range.start;
        spans.forEach(span => {
          const bar = el('i');
          const left = (span.start - range.start) / spanMin * 100;
          const width = Math.max(0.4, (span.end - span.start) / spanMin * 100);
          bar.style.left = left + '%';
          bar.style.width = width + '%';
          const who = span.place && span.place.name ? span.place.name : 'Distraction';
          bar.title = who + ' · ' + fmtSpan(span.start, span.end) + ' · ' + fmtDur((span.end - span.start) * 60);
          track.append(bar);
        });
        row.append(name, track, el('span', 'dash-wf-end', took.distraction ? fmtDur(took.distraction) : ''));
        wrap.append(row);
      }
      const axis = el('div', 'dash-wf-row dash-wf-axis');
      axis.append(el('span', 'dash-wf-name'), hours(range));
      if (perKind) axis.append(el('span', 'dash-wf-end'));
      wrap.append(axis);
      return wrap;
    }

    function barRow(label, segments, range, emptyText) {
      const row = el('div', 'dash-bar-row');
      row.append(el('span', 'dash-bar-label', label));
      const bar = el('div', 'dash-bar');
      const span = range.end - range.start;
      if (!segments.length && emptyText) bar.append(el('em', '', emptyText));
      segments.forEach(seg => {
        if (!(seg.end > seg.start)) return;
        const mark = el('i');
        mark.style.left = (seg.start - range.start) / span * 100 + '%';
        mark.style.width = Math.max(0.35, (seg.end - seg.start) / span * 100) + '%';
        mark.style.background = KIND_COLOR[seg.kind] || 'var(--other)';
        mark.title = seg.title;
        bar.append(mark);
      });
      row.append(bar);
      return row;
    }

    function taskMeta(task) {
      const said = 'planned ' + fmtDur(task.said);
      if (task.state === 'later') return said;
      if (task.state === 'now') return said + ' · ' + fmtDur(task.did) + ' so far';
      const verb = task.kind === 'break' && task.state === 'done' ? 'took' : 'did';
      return said + ' · ' + verb + ' ' + fmtDur(task.did);
    }

    // A list that opens under its own line. What is open stays open while the page
    // redraws itself, which it does every minute on today.
    const opened = {};
    function fold(key, title, meta, body) {
      const box = el('details', 'dash-fold');
      box.open = !!opened[key];
      box.addEventListener('toggle', () => { opened[key] = box.open; });
      const top = el('summary');
      const words = el('span', 'dash-fold-text');
      words.append(el('b', '', title), el('span', 'dash-fold-meta', meta), chevron(1));
      top.append(el('i', 'dash-badge ' + key), words);
      const inside = el('div', 'dash-fold-body');
      inside.append(body);
      box.append(top, inside);
      return box;
    }

    function taskCard(day) {
      const card = el('div', 'dash-list');
      const plan = list(day.plan);
      if (!plan.length) {
        card.append(el('p', 'dash-blank', 'No plan for this day'));
        return card;
      }
      const listNode = el('ol', 'dash-tasks');
      plan.forEach(task => {
        const state = task.state || 'later';
        const item = el('li', 'is-' + state);
        const dot = el('i', 'dash-mark ' + state);
        const when = el('span', 'dash-when', fmtClock(task.start));
        const name = el('span', 'dash-name');
        name.append(el('span', 'dash-clip', task.name || ''));
        const meta = el('span', 'dash-meta', taskMeta(task));
        item.title = (task.name || 'Task') + ' · ' + fmtSpan(task.start, task.end) + ' · ' + taskMeta(task);
        item.append(dot, when, name, meta);
        listNode.append(item);
      });
      card.append(listNode);
      return card;
    }

    function driftCard(day) {
      const card = el('div', 'dash-list');
      const drifts = list(day.drifts);
      if (!drifts.length) {
        card.append(el('p', 'dash-blank', 'No drifting. Well done.'));
        return card;
      }
      const listNode = el('ul', 'dash-drifts');
      drifts.forEach(drift => {
        const item = el('li');
        const who = drift.place && drift.place.name ? drift.place.name : 'Somewhere';
        const main = el('span', 'dash-name');
        main.append(logo(drift.place, 18), el('span', 'dash-clip', who + ', ' + fmtDur(drift.seconds)));
        const where = drift.task && drift.when && drift.when !== 'none' ? drift.when + ' ' + drift.task : '';
        item.title = who + ' · ' + fmtClock(drift.start) + ' · ' + fmtDur(drift.seconds) + (where ? ' · ' + where : '');
        item.append(el('i', 'dash-mark short'), el('span', 'dash-when', fmtClock(drift.start)), main, el('span', 'dash-meta', where));
        listNode.append(item);
      });
      card.append(listNode);
      const line = day.pattern && day.pattern.line;
      if (line) {
        const note = el('p', 'dash-pattern');
        note.append(el('b', '', 'Pattern'), document.createTextNode(' — ' + line));
        card.append(note);
      }
      return card;
    }

    function driftMeta(day, totals) {
      const times = num(day.pattern && day.pattern.times) || list(day.drifts).length;
      if (!times) return 'None';
      return fmtDur(totals.drifted) + ' · ' + times + (times === 1 ? ' time' : ' times');
    }

    function paintDay() {
      const rootNode = document.getElementById('dashDay');
      if (!rootNode) return;
      rootNode.replaceChildren();
      const payload = dayPayload && dayPayload.day && dayPayload.day.date === dayDate ? dayPayload : null;
      const heading = payload ? dayTitle(dayDate, !!payload.day.today) : dayTitle(dayDate, dayDate === todayISO());
      putNav(rootNode, nav(
        heading, 'Previous day', 'Next day',
        atBound(dayDate, dayBounds.earliest, dayBounds.latest, -1),
        atBound(dayDate, dayBounds.earliest, dayBounds.latest, 1),
        () => shiftDay(-1), () => shiftDay(1)
      ));
      if (!payload) { rootNode.append(waiting('Reading your day…')); return; }
      const day = payload.day;
      const blocks = list(day.blocks);
      if (!blocks.length) {
        rootNode.append(blank('Nothing was counted on this day.'));
        if (list(day.plan).length) {
          const menu = el('section', 'dash-block dash-menu');
          menu.append(fold('tasks', day.today ? "Today's tasks" : 'Tasks', list(day.plan).length + ' planned', taskCard(day)));
          rootNode.append(menu);
        }
        return;
      }
      const range = hourRange(blocks.concat(list(day.plan).map(task => ({ start: task.start, end: task.end }))));
      const plan = list(day.plan);
      const totals = day.totals || {};
      const tracked = num(totals.deep) + num(totals.shallow) + num(totals.drifted) + num(totals.break)
        || blocks.reduce((sum, block) => sum + Math.max(0, num(block.end) - num(block.start)) * 60, 0);
      const card = el('section', 'dash-block');
      const top = el('div', 'dash-sum');
      const total = el('div', 'dash-sum-main');
      total.append(el('span', 'dash-sum-k', 'Time tracked'), el('strong', 'dash-sum-n', fmtDur(tracked)));
      top.append(total);
      [['Deep work', totals.deep, 'var(--focus)'], ['Shallow work', totals.shallow, 'var(--shift)'],
        ['Distracted', totals.drifted, 'var(--distraction)'], ['Planned break', totals.break, 'var(--break)']].forEach(part => {
        const item = el('div', 'dash-sum-part');
        const name = el('span', 'dash-sum-k');
        const dot = el('i', 'dash-dot');
        dot.style.background = part[2];
        name.append(dot, document.createTextNode(part[0]));
        item.append(name, el('strong', '', fmtDur(part[1])));
        top.append(item);
      });
      card.append(top);

      const head = el('div', 'dash-head dash-rule');
      head.append(el('h2', 'dash-h', 'Time by activity'), el('span', 'dash-aside', '15 min per block'));
      card.append(head, paintSquares(blocks, range, true));

      const bars = el('div', 'dash-bars dash-rule');
      bars.append(barRow('Planned', plan.map(task => ({
        start: task.start, end: task.end, kind: task.kind,
        title: (task.name || 'Task') + ' · ' + fmtSpan(task.start, task.end) + ' · planned ' + fmtDur(task.said)
      })), range, plan.length ? '' : 'No plan for this day'));
      bars.append(barRow('Actual', blocks.map(block => ({
        start: block.start, end: block.end, kind: block.kind,
        title: ((block.place && block.place.name) || KIND_LABEL[block.kind] || 'Time') + ' · ' + fmtSpan(block.start, block.end) + ' · ' + fmtDur((block.end - block.start) * 60)
      })), range, ''));
      // On today, a line across both bars at the time it is now.
      const now = new Date();
      const nowMin = now.getHours() * 60 + now.getMinutes();
      if (dayDate === todayISO() && nowMin > range.start && nowMin < range.end) {
        const mark = el('i', 'dash-now');
        mark.style.setProperty('--at', String((nowMin - range.start) / (range.end - range.start)));
        mark.title = 'Now, ' + fmtClock(nowMin);
        bars.append(mark);
      }
      const axis = el('div', 'dash-bar-row dash-bar-axis');
      axis.append(el('span', 'dash-bar-label'), hours(range));
      bars.append(axis);
      card.append(bars);
      rootNode.append(card);

      const menu = el('section', 'dash-block dash-menu');
      const longest = day.pattern && day.pattern.longest;
      if (longest && longest.place && num(longest.seconds) >= 60) {
        const line = el('p', 'dash-finding');
        const words = el('span');
        words.append('Your longest distraction was ', strong(fmtDur(longest.seconds) + ' on ' + (longest.place.name || 'somewhere')), '.');
        line.append(logo(longest.place, 18), words);
        menu.append(line);
      }
      menu.append(
        fold('tasks', day.today ? "Today's tasks" : 'Tasks', plan.length ? plan.length + ' planned' : 'No plan', taskCard(day)),
        fold('drifts', 'Distractions', driftMeta(day, totals), driftCard(day))
      );
      rootNode.append(menu);
    }

    function arc(cx, cy, r, start, end) {
      const p1 = [cx + r * Math.cos(start), cy + r * Math.sin(start)];
      const p2 = [cx + r * Math.cos(end), cy + r * Math.sin(end)];
      const large = end - start > Math.PI ? 1 : 0;
      return 'M ' + p1[0] + ' ' + p1[1] + ' A ' + r + ' ' + r + ' 0 ' + large + ' 1 ' + p2[0] + ' ' + p2[1];
    }

    function paintDonut(week) {
      const card = el('section', 'dash-block');
      card.append(el('h2', 'dash-h', 'Weekly distribution'));
      const rows = list(week.kinds).filter(k => k && num(k.seconds) > 0);
      const total = num(week.total) || rows.reduce((s, k) => s + num(k.seconds), 0);
      // The one split that matters first: of the time that took a side, how much was work.
      const sum = pick => rows.reduce((s, k) => s + (pick(k.kind) ? num(k.seconds) : 0), 0);
      const work = sum(kind => WORKING[kind]), drift = sum(kind => kind === 'distraction');
      if (total > 0) {
        const parts = percents([work, drift, Math.max(0, total - work - drift)]);
        const line = el('p', 'dash-cap');
        line.append(el('b', 'good', parts[0] + '%'), ' work · ', el('b', 'bad', parts[1] + '%'), ' drift · ', el('b', '', parts[2] + '%'), ' breaks');
        card.append(line);
      }
      const segs = donut(rows);
      const row = el('div', 'dash-donut-row');
      const node = svgEl('svg', { viewBox: '0 0 220 220', role: 'img', 'aria-label': fmtLong(total).text });
      segs.forEach(seg => {
        if (!(seg.end > seg.start)) return;
        const path = svgEl('path', {
          d: arc(110, 110, 82, seg.start, seg.end),
          fill: 'none', stroke: KIND_COLOR[seg.kind] || 'var(--other)', 'stroke-width': '26'
        });
        const tip = svgEl('title', {});
        tip.textContent = (KIND_LABEL[seg.kind] || seg.kind) + ' · ' + fmtDur(seg.seconds) + ' · ' + seg.percent + '%';
        path.append(tip);
        node.append(path);
      });
      const words = fmtLong(total);
      const days = list(week.days).filter(day => list(day && day.blocks).length).length;
      [['Total', 92, 'dash-donut-k'], [words.hours, 114, 'dash-donut-n'], [words.minutes, 136, 'dash-donut-n'],
        [days > 1 ? fmtDur(total / days) + ' a day' : '', 156, 'dash-donut-d']].forEach(line => {
        if (!line[0]) return;
        const text = svgEl('text', { x: '110', y: String(line[1]), 'text-anchor': 'middle', class: line[2] });
        text.textContent = line[0];
        node.append(text);
      });
      const key = el('ul', 'dash-key');
      const pct = percents(rows.map(k => num(k.seconds)));
      rows.forEach((k, i) => {
        const item = el('li');
        const known = k.before !== null && k.before !== undefined;
        const change = known ? fmtChange(num(k.seconds) - num(k.before)) : '';
        item.title = (KIND_LABEL[k.kind] || k.kind) + ' · ' + fmtDur(k.seconds) + ' · ' + pct[i] + '%' + (known ? ' · ' + fmtDur(k.before) + (week.sofar ? ' by this time last week' : ' the week before') : '');
        item.append(kindDot(k.kind), el('span', 'dash-key-name', KIND_LABEL[k.kind] || k.kind), el('span', 'dash-key-time', fmtDur(k.seconds)), el('b', '', pct[i] + '%'));
        // More work is good news and more drift is not: the pill takes its colour from the kind.
        const more = num(k.seconds) - num(k.before) > 0, same = Math.abs(num(k.seconds) - num(k.before)) < 60;
        const good = same ? null : k.kind === 'distraction' ? !more : WORKING[k.kind] ? more : null;
        item.append(change ? el('span', 'dash-pill ' + (good === null ? 'flat' : good ? 'up' : 'down'), change) : el('span', 'dash-pill none', ''));
        key.append(item);
      });
      row.append(node, key);
      card.append(row);
      if (week.before !== null && week.before !== undefined && num(week.before) > 0) {
        const diff = total - num(week.before);
        const line = el('p', 'dash-cap');
        // A week that is still going is held against the same days and hour of the last one.
        line.append(el('b', '', fmtDur(Math.abs(diff)) + (diff >= 0 ? ' more' : ' less')), week.sofar
          ? ' tracked than by this time last week. The arrows compare each kind the same way.'
          : ' tracked than the week before. The arrows compare each kind.');
        card.append(line);
      }
      return card;
    }

    function paintLines(week) {
      const card = el('section', 'dash-block');
      const head = el('div', 'dash-head');
      head.append(el('h2', 'dash-h', 'Interruptions by day'));
      const slots = list(week.days).slice(0, 7);
      const today = todayISO();
      const ahead = day => !!(day && day.date && String(day.date) > today);
      const days = slots.filter(day => !ahead(day));
      const shifts = days.map(d => num(d.shifts));
      const lost = days.map(d => num(d.distractions));
      const peak = Math.max(4, ...shifts, ...lost);
      const top = Math.ceil(peak * 1.15);
      const w = 640, h = 220, left = 36, right = 28, topPad = 33, bottom = 32;
      const innerW = w - left - right, innerH = h - topPad - bottom;
      const xAt = i => left + (slots.length <= 1 ? innerW / 2 : innerW * i / (slots.length - 1));
      const yAt = v => topPad + innerH - (v / top) * innerH;
      const node = svgEl('svg', { viewBox: '0 0 ' + w + ' ' + h, class: 'dash-lines', role: 'img' });
      const count = svgEl('text', { x: String(left), y: '16', class: 'dash-axis' });
      count.textContent = 'Count';
      node.append(count);
      for (let tick = 0; tick <= top; tick += Math.max(1, Math.round(top / 4))) {
        const y = yAt(tick);
        node.append(svgEl('line', { x1: String(left), x2: String(w - right), y1: String(y), y2: String(y) }));
        const label = svgEl('text', { x: '0', y: String(y + 4), class: 'dash-axis' });
        label.textContent = String(tick);
        node.append(label);
      }
      const series = [
        [shifts, 'var(--shift)', 'work type changes'],
        [lost, 'var(--lost)', 'times distracted']
      ];
      series.forEach(serie => {
        const pts = serie[0].map((v, i) => ({ x: xAt(i), y: yAt(v) }));
        const path = svgEl('path', { d: monotonePath(pts), fill: 'none', stroke: serie[1], 'stroke-width': '2.5', 'stroke-linejoin': 'round', 'stroke-linecap': 'round' });
        node.append(path);
        pts.forEach((pt, i) => {
          const dot = svgEl('circle', { cx: String(pt.x), cy: String(pt.y), r: '4', fill: serie[1] });
          const day = days[i] || {};
          const tip = svgEl('title', {});
          tip.textContent = (day.label || '') + ' · ' + serie[0][i] + ' ' + serie[2];
          dot.append(tip);
          node.append(dot);
        });
      });
      slots.forEach((day, i) => {
        const label = svgEl('text', { x: String(xAt(i)), y: String(h - 8), 'text-anchor': 'middle', class: 'dash-axis' + (ahead(day) ? ' ahead' : '') });
        label.textContent = day.label || '';
        node.append(label);
      });
      card.append(node);
      const key = el('div', 'dash-legend');
      [['var(--lost)', 'Times distracted'], ['var(--shift)', 'Work type changes']].forEach(item => {
        const bit = el('span');
        const dot = el('i', 'dash-dot');
        dot.style.background = item[0];
        bit.append(dot, document.createTextNode(item[1]));
        key.append(bit);
      });
      head.append(key);
      card.insertBefore(head, node);
      if (week.note) {
        card.append(el('p', 'dash-cap', week.note));
      }
      return card;
    }

    // Small things a total hides. Each is one line: what it is, then the number.
    function fact(label, value) {
      const item = el('li', 'dash-fact');
      const line = el('span', 'dash-fact-v');
      list(value).forEach(part => line.append(part));
      item.append(el('span', 'dash-fact-k', label), line);
      return item;
    }
    function strong(text) { return el('b', '', text); }
    function hourSpan(from, to) { return fmtHour(from * 60) + ' – ' + fmtHour((to % 24) * 60); }

    function paintDetails(week) {
      const detail = week.detail;
      if (!detail) return null;
      const rows = [];
      const dayOf = date => { const found = list(week.days).find(day => day && day.date === date); return found ? found.label : ''; };
      if (detail.stay) rows.push(fact('You stay on one kind of work for', [strong(fmtDur(detail.stay)), ' before it changes']));
      if (detail.longest) {
        const run = detail.longest;
        rows.push(fact('Longest unbroken run', [strong(fmtDur(run.seconds)), ' of ' + (KIND_LABEL[run.kind] || run.kind).toLowerCase() + ' · ' + dayOf(run.date) + ' ' + fmtClock(run.start)]));
      }
      const pair = list(detail.pairs)[0];
      if (pair) rows.push(fact('You switch most between', [kindDot(pair.a), (KIND_LABEL[pair.a] || pair.a) + ' and ', kindDot(pair.b), (KIND_LABEL[pair.b] || pair.b) + ' · ', strong(pair.times + (pair.times === 1 ? ' time' : ' times'))]));
      const hours = list(detail.hours);
      if (hours.length) {
        const busy = hours.reduce((best, h) => num(h.shifts) + num(h.drifts) > num(best.shifts) + num(best.drifts) ? h : best, hours[0]);
        const peak = Math.max(1, ...hours.map(h => num(h.shifts) + num(h.drifts)));
        const from = Math.min(...hours.map(h => num(h.hour))), to = Math.max(...hours.map(h => num(h.hour)));
        const spark = el('span', 'dash-spark');
        for (let h = from; h <= to; h++) {
          const at = hours.find(row => num(row.hour) === h);
          const n = at ? num(at.shifts) + num(at.drifts) : 0;
          const bar = el('i', at === busy ? 'top' : '');
          bar.style.height = Math.max(2, n / peak * 18) + 'px';
          bar.title = hourSpan(h, h + 1) + ' · ' + (at ? num(at.shifts) : 0) + ' shifts, ' + (at ? num(at.drifts) : 0) + ' drifts';
          spark.append(bar);
        }
        rows.push(fact('The restless hour', [strong(hourSpan(num(busy.hour), num(busy.hour) + 1)), ' · ' + num(busy.shifts) + ' shifts, ' + num(busy.drifts) + ' drifts ', spark]));
      }
      const pull = list(detail.pulls)[0];
      if (pull && num(detail.drifts) > 0) rows.push(fact('What pulls you away first', [logo(pull.place, 16), ' ' + (pull.place.name || 'Somewhere') + ' · ', strong(pull.times + ' of ' + detail.drifts), ' drifts']));
      const from = list(detail.from)[0];
      if (from) rows.push(fact('You drift most from', [kindDot(from.kind), (KIND_LABEL[from.kind] || from.kind) + ' · ', strong(from.times + (from.times === 1 ? ' time' : ' times'))]));
      if (detail.back) rows.push(fact('After a drift, work is back in', [strong(fmtDur(detail.back))]));
      if (detail.first) rows.push(fact('The day starts with', [logo(detail.first.place, 16), ' ' + (detail.first.place.name || 'Somewhere') + ' · ', strong(detail.first.days + ' of ' + detail.first.of), ' days']));
      if (!rows.length) return null;
      const card = el('section', 'dash-block');
      card.append(el('h2', 'dash-h', 'In the details'));
      const listNode = el('ul', 'dash-facts');
      rows.forEach(row => listNode.append(row));
      card.append(listNode);
      return card;
    }

    function paintWeekFlow(week, range) {
      const card = el('section', 'dash-block');
      card.append(el('h2', 'dash-h', 'Your workflow this week'));
      card.append(el('p', 'dash-cap', 'Each square shows the main activity for 15 minutes. Select a day to see its timeline.'));
      const wrap = el('div', 'dash-wf');
      const edges = [];
      list(week.days).forEach(day => {
        const slots = frontSquares(day.blocks, range);
        const edge = dayEdges(day.blocks);
        if (edge) edges.push({ day: day, edge: edge });
        const has = list(day.blocks).length > 0;
        const row = el(has ? 'button' : 'div', 'dash-wf-row' + (has ? ' dash-open' : ''));
        const dated = parts(day.date);
        const word = (day.label || '') + (dated ? ' ' + dated.d : '');
        if (has) {
          row.type = 'button';
          row.setAttribute('aria-label', 'Open ' + word);
          row.onclick = () => openDay(day.date);
        }
        row.append(el('span', 'dash-wf-name dash-day', word));
        const grid = el('div', 'dash-sqs');
        grid.style.setProperty('--n', String(slots.length));
        slots.forEach(slot => {
          const cell = el('i', 'dash-sq' + (slot.frac >= 0.999 ? ' on' : slot.frac > 0 ? ' part' : ''));
          if (slot.kind && slot.frac > 0) cell.style.background = slot.frac >= 0.85 ? KIND_COLOR[slot.kind] : mix(KIND_COLOR[slot.kind], 0.45);
          cell.title = (day.label || day.date || '') + ' · ' + squareTitle(slot.start, slot.end, slot.kind ? KIND_LABEL[slot.kind] : 'Nothing', slot.seconds, slot.frac);
          grid.append(cell);
        });
        const tail = el('span', 'dash-wf-end wide', edge ? fmtClock(edge.start) + ' – ' + fmtClock(edge.end) : '');
        if (edge) tail.title = (day.label || '') + ' · ' + fmtDur(edge.seconds) + ' counted';
        row.append(grid, tail);
        wrap.append(row);
      });
      const axis = el('div', 'dash-wf-row dash-wf-axis');
      axis.append(el('span', 'dash-wf-name'), hours(range), el('span', 'dash-wf-end wide'));
      wrap.append(axis);
      card.append(wrap);
      const totals = el('div', 'dash-totals');
      list(week.kinds).filter(k => k && num(k.seconds) > 0).forEach(k => {
        const item = el('span');
        item.title = (KIND_LABEL[k.kind] || k.kind) + ' · ' + fmtDur(k.seconds);
        item.append(kindDot(k.kind), document.createTextNode((KIND_LABEL[k.kind] || k.kind) + ' ' + fmtDur(k.seconds)));
        totals.append(item);
      });
      card.append(totals);
      if (edges.length > 1) {
        const early = edges.reduce((a, b) => b.edge.start < a.edge.start ? b : a), late = edges.reduce((a, b) => b.edge.end > a.edge.end ? b : a);
        const long = edges.reduce((a, b) => b.edge.seconds > a.edge.seconds ? b : a);
        const line = el('p', 'dash-cap');
        line.append('You usually start at ', strong(fmtClock(Math.round(median(edges.map(e => e.edge.start))))),
          ' · earliest ', strong((early.day.label || '') + ' ' + fmtClock(early.edge.start)),
          ' · latest finish ', strong((late.day.label || '') + ' ' + fmtClock(late.edge.end)),
          ' · fullest day ', strong((long.day.label || '') + ', ' + fmtDur(long.edge.seconds)));
        card.append(line);
      }
      return card;
    }

    function heatColor(cell) {
      const tint = (name, pct) => 'color-mix(in srgb, var(--' + name + ') ' + pct + '%, var(--sheet))';
      if (cell.tone === 'drift') return cell.frac >= 0.5 ? 'var(--drift)' : tint('drift', 50);
      if (cell.tone === 'mid') return tint('focus', 24);
      if (cell.tone === 'deep') {
        if (cell.frac >= 0.85) return 'var(--focus)';
        if (cell.frac >= 0.45) return tint('focus', 72);
        return tint('focus', 46);
      }
      return 'var(--wash)';
    }

    function paintHeat(week, range) {
      const card = el('section', 'dash-block');
      card.append(el('h2', 'dash-h', 'Focus and drift heat map'));
      card.append(el('p', 'dash-cap', 'Each mark spans 5 minutes. The percentages compare work with distractions and exclude breaks.'));
      const wrap = el('div', 'dash-wf');
      const heatRow = (label, cells, endText, endTitle, name) => {
        const row = el('div', 'dash-wf-row' + (name ? ' ' + name : ''));
        row.append(el('span', 'dash-wf-name dash-day', label));
        const grid = el('div', 'dash-heat');
        grid.style.setProperty('--n', String(cells.length));
        cells.forEach(cell => {
          const mark = el('i');
          mark.style.background = heatColor(cell);
          const tone = cell.tone === 'drift' ? 'Drifted' : cell.tone === 'deep' ? 'Deep work' : cell.tone === 'mid' ? 'Shallow work' : 'Nothing';
          mark.title = label + ' · ' + fmtSpan(cell.start, cell.end) + ' · ' + tone + (cell.seconds ? ' · ' + fmtDur(cell.seconds) : '');
          grid.append(mark);
        });
        const tail = el('span', 'dash-wf-end', endText);
        if (endTitle) tail.title = endTitle;
        row.append(grid, tail);
        wrap.append(row);
      };
      const days = list(week.days);
      days.forEach(day => {
        const share = focusShare(day.blocks);
        heatRow(day.label || '', heatCells(day.blocks, range), share === null ? '' : share + '% work', share === null ? '' : (100 - share) + '% drift');
      });
      // Every day laid over the others: the shape the week has by the clock.
      const withData = days.filter(day => list(day.blocks).length);
      if (withData.length > 1) {
        const every = withData.reduce((all, day) => all.concat(list(day.blocks)), []);
        const usual = heatCells(every, range).map(cell => Object.assign(cell, { frac: Math.min(1, cell.frac / withData.length * 2) }));
        const share = focusShare(every);
        heatRow('Usual', usual, share === null ? '' : share + '% work', 'All ' + withData.length + ' days together', 'dash-usual');
      }
      const axis = el('div', 'dash-wf-row dash-wf-axis');
      axis.append(el('span', 'dash-wf-name'), hours(range), el('span', 'dash-wf-end'));
      wrap.append(axis);
      card.append(wrap);
      const scale = el('div', 'dash-scale');
      scale.append(el('span', '', 'Deep work'), el('i', 'dash-scale-bar'), el('span', '', 'Drifted'));
      card.append(scale);
      const byHour = hourFocus(days), clear = bestWindow(byHour, 'work'), lost = bestWindow(byHour, 'drift');
      if (clear && lost && clear.from !== lost.from) {
        const line = el('p', 'dash-cap');
        line.append('Your clearest hours: ', strong(hourSpan(clear.from, clear.to)), ', ' + clear.percent + '% work · most drift: ',
          strong(hourSpan(lost.from, lost.to)), ', ' + lost.percent + '% drift');
        card.append(line);
      }
      return card;
    }

    function paintTree(week) {
      const card = el('section', 'dash-block');
      card.append(el('h2', 'dash-h', 'Apps and sites by activity'));
      const workKinds = list(week.kinds).filter(k => k && k.kind !== 'break' && num(k.seconds) > 0);
      const box = { x: 0, y: 0, w: 1000, h: 360 };
      const kindRects = treemap(workKinds.map(k => ({ key: k.kind, value: num(k.seconds) })), box);
      const canvas = el('div', 'dash-tree');
      kindRects.forEach(rect => {
        const kind = workKinds.find(k => k.kind === rect.key);
        const frame = el('div', 'dash-kind');
        place(frame, rect, 3);
        frame.style.setProperty('--k', KIND_COLOR[rect.key] || 'var(--other)');
        const head = el('div', 'dash-kind-head');
        // A narrow box has room for the name or the time, not both. The name says more.
        head.append(el('span', '', KIND_LABEL[rect.key] || rect.key));
        if (rect.w >= 150) head.append(el('span', '', fmtDur(kind ? kind.seconds : rect.value)));
        frame.title = (KIND_LABEL[rect.key] || rect.key) + ' · ' + fmtDur(kind ? kind.seconds : rect.value);
        frame.append(head);
        const gutter = 5;
        const headH = 26;
        const inner = {
          x: rect.x + gutter,
          y: rect.y + headH,
          w: Math.max(0, rect.w - gutter * 2),
          h: Math.max(0, rect.h - headH - gutter)
        };
        const all = list(week.places).filter(p => p && p.kind === rect.key && num(p.seconds) > 0);
        const places = fewer(all, TREE_KEEP, all.reduce((sum, p) => sum + num(p.seconds), 0) * TREE_LEAST);
        treemap(places.map((p, i) => ({ key: String(i), value: num(p.seconds) })), inner).forEach(tile => {
          const placeRow = places[+tile.key];
          const node = el('div', 'dash-tile');
          place(node, tile, 3);
          node.style.setProperty('--k', KIND_COLOR[rect.key] || 'var(--other)');
          const mode = tileShows(tile.w, tile.h);
          const name = placeRow.place && placeRow.place.name ? placeRow.place.name : 'Somewhere';
          const change = fmtChange(placeRow.change);
          node.title = name + ' · ' + fmtDur(placeRow.seconds) + (change ? ' · ' + change : '');
          if (placeRow.more) {
            // Many small places: how many, and what they add up to. No logo stands for them.
            node.classList.add('more');
            node.title = placeRow.more + ' smaller ones · ' + fmtDur(placeRow.seconds);
            if (mode !== 'logo') node.append(el('span', 'dash-tile-name', name));
            if (mode === 'full') node.append(el('span', 'dash-tile-time', fmtDur(placeRow.seconds)));
          } else if (mode === 'logo') {
            node.classList.add('logo-only');
            node.append(logo(placeRow.place, 16));
          } else if (mode === 'name') {
            const line = el('span', 'dash-tile-name');
            if (tile.h >= 24) line.append(logo(placeRow.place, 14));
            line.append(el('span', 'dash-clip', name));
            node.append(line);
          } else {
            const line = el('span', 'dash-tile-name');
            line.append(logo(placeRow.place, 16), el('span', 'dash-clip', name));
            node.append(line, el('span', 'dash-tile-time', fmtDur(placeRow.seconds)));
            if (change) {
              const pill = el('span', 'dash-pill ' + (Math.abs(num(placeRow.change)) < 60 ? 'flat' : num(placeRow.change) < 0 ? 'down' : 'up'), change);
              node.append(pill);
            }
          }
          canvas.append(node);
        });
        canvas.append(frame);
      });
      // Tiles were appended before frames; frames must sit behind their tiles.
      [...canvas.querySelectorAll('.dash-tile')].forEach(node => canvas.append(node));
      card.append(canvas);
      return card;
    }

    function place(node, rect, inset) {
      const n = inset || 0;
      node.style.left = (rect.x + n) / 10 + '%';
      node.style.top = (rect.y + n) / 360 * 100 + '%';
      node.style.width = Math.max(0, rect.w - n * 2) / 10 + '%';
      node.style.height = Math.max(0, rect.h - n * 2) / 360 * 100 + '%';
    }

    function ribbon(x1, y1, x2, y2, h) {
      const c = (x2 - x1) / 2;
      return 'M ' + x1 + ' ' + y1
        + ' C ' + (x1 + c) + ' ' + y1 + ', ' + (x2 - c) + ' ' + y2 + ', ' + x2 + ' ' + y2
        + ' L ' + x2 + ' ' + (y2 + h)
        + ' C ' + (x2 - c) + ' ' + (y2 + h) + ', ' + (x1 + c) + ' ' + (y1 + h) + ', ' + x1 + ' ' + (y1 + h) + ' Z';
    }

    function paintSankey(week) {
      const card = el('section', 'dash-block');
      card.append(el('h2', 'dash-h', 'Where your time went'));
      const height = 520;
      const laid = flow(week, height);
      const host = el('div', 'dash-sankey');
      host.style.height = height + 'px';
      card.append(host);
      let tries = 0;
      // One flow, as in the Week design: the whole week fans out to its kinds of work,
      // and each kind runs on into its apps. The words sit on the ribbons, right of each bar.
      const draw = () => {
        if (!host.isConnected) { if (tries++ < 4) requestAnimationFrame(draw); return; }
        const width = host.clientWidth || 1000;
        host.replaceChildren();
        const bar = 7, labelH = 34, slotGap = 8, midGap = 20;
        const rightW = Math.min(190, Math.max(128, width * 0.2));
        const rightX = width - rightW - bar;
        const midX = Math.round(rightX * 0.46);
        // Ribbons keep their proportional thickness. A short node grows to a label slot,
        // and its ribbon is centered in that slot so the line meets the words.
        const column = (nodes, gap) => {
          let y = 0;
          return nodes.map(node => {
            const slotH = Math.max(labelH, node.h);
            const row = { node: node, y: y, slotH: slotH, ribbonY: y + (slotH - node.h) / 2 };
            y += slotH + gap;
            return row;
          });
        };
        const columnBottom = rows => rows.reduce((n, row) => Math.max(n, row.y + row.slotH), 0);
        const midRows = column(laid.mid, midGap);
        const rightRows = column(laid.right, slotGap);
        const leftH = laid.left ? laid.left.h : 0;
        const bottom = Math.max(leftH, labelH, columnBottom(midRows), columnBottom(rightRows), 1);
        // The shorter columns sit in the middle of the tallest, so the ribbons fan out both ways.
        const center = (rows) => {
          const shift = (bottom - columnBottom(rows)) / 2;
          rows.forEach(row => { row.y += shift; row.ribbonY += shift; });
        };
        center(midRows);
        center(rightRows);
        const leftY = (bottom - leftH) / 2;
        const midBy = {};
        const rightBy = {};
        midRows.forEach(row => { midBy[row.node.kind] = row; });
        rightRows.forEach(row => { rightBy[row.node.key] = row; });
        const drawn = [];
        let leftCursor = leftY;
        laid.links.forEach(link => {
          let y0, y1;
          if (link.from === 'all') {
            y0 = leftCursor;
            leftCursor += link.h;
            const row = midBy[link.to];
            y1 = row ? row.ribbonY : link.y1;
          } else {
            const from = midBy[link.from];
            const to = rightBy[link.to];
            y0 = from ? from.ribbonY + (link.y0 - from.node.y) : link.y0;
            y1 = to ? to.ribbonY + (link.y1 - to.node.y) : link.y1;
          }
          drawn.push({ link: link, y0: y0, y1: y1 });
        });
        host.style.height = bottom + 'px';
        const svg = svgEl('svg', { viewBox: '0 0 ' + width + ' ' + bottom, class: 'dash-ribbons', width: width, height: bottom });
        const defs = svgEl('defs', {});
        drawn.forEach((item, i) => {
          const link = item.link;
          const id = 'dashg' + i;
          const to = KIND_COLOR[link.kind] || 'var(--other)';
          const grad = svgEl('linearGradient', { id: id, x1: '0', y1: '0', x2: '1', y2: '0' });
          // The Penpot gradient: stronger at both bars, lightest in the middle of the ribbon.
          const stops = link.from === 'all'
            ? [[0, 0.18, 0.34], [0.25, 0.16, 0.36], [0.5, 0.12, 0.44], [0.75, 0.2, 0.58], [1, 0.32, 0.78]]
            : [[0, 0.2, 0.66], [0.25, 0.11, 0.48], [0.5, 0.05, 0.38], [0.75, 0.12, 0.48], [1, 0.27, 0.7]];
          // Each stop carries a light and a dark strength. A weak tint turns muddy on a dark card,
          // so the dark strengths are high enough for a ribbon to read as its colour.
          stops.forEach((stop, at) => {
            const node = svgEl('stop', { offset: String(stop[0]), 'stop-color': to });
            if (link.from === 'all' && at < 2) node.setAttribute('class', 'root');
            node.style.setProperty('--o', String(stop[1]));
            node.style.setProperty('--od', String(stop[2]));
            grad.append(node);
          });
          defs.append(grad);
          const x1 = link.from === 'all' ? bar : midX + bar;
          const x2 = link.from === 'all' ? midX : rightX;
          const path = svgEl('path', { d: ribbon(x1, item.y0, x2, item.y1, Math.max(1, link.h)), fill: 'url(#' + id + ')' });
          const fromName = link.from === 'all' ? 'All tracked work and drift' : (KIND_LABEL[link.from] || link.from);
          const tip = svgEl('title', {});
          tip.textContent = fromName + ' → ' + (KIND_LABEL[link.to] || link.to) + ' · ' + fmtDur(link.seconds);
          path.append(tip);
          svg.append(path);
        });
        svg.insertBefore(defs, svg.firstChild);
        host.append(svg);
        const addBar = (x, y, h, color) => {
          const mark = el('i', 'dash-node-bar');
          mark.style.left = x + 'px';
          mark.style.width = bar + 'px';
          mark.style.top = y + 'px';
          mark.style.height = Math.max(h, 2) + 'px';
          mark.style.background = color;
          host.append(mark);
        };
        const addLabel = (x, w, y, name, meta, place) => {
          const box = el('div', 'dash-node');
          box.style.left = x + 'px';
          box.style.width = Math.max(0, w) + 'px';
          box.style.top = y + 'px';
          box.style.height = labelH + 'px';
          const label = el('span', 'dash-node-name');
          if (place) label.append(logo(place, 16));
          label.append(el('span', 'dash-clip', name));
          box.title = name + ' · ' + meta;
          box.append(label, el('span', 'dash-node-meta', meta));
          host.append(box);
        };
        const pad = 9;
        if (laid.left) {
          const meta = fmtDur(laid.left.seconds) + ' · ' + laid.left.percent + '%';
          addBar(0, leftY, leftH, 'var(--faint, #AFAFAF)');
          addLabel(bar + pad, Math.min(200, midX - bar - pad * 2), leftY + leftH / 2 - labelH / 2, laid.left.name, meta, null);
        }
        midRows.forEach(row => {
          const color = KIND_COLOR[row.node.kind] || 'var(--other)';
          const name = KIND_LABEL[row.node.kind] || row.node.kind;
          const meta = fmtDur(row.node.seconds) + ' · ' + row.node.percent + '%';
          addBar(midX, row.ribbonY, row.node.h, color);
          addLabel(midX + bar + pad, Math.min(190, rightX - midX - bar - pad * 2), row.y + (row.slotH - labelH) / 2, name, meta, null);
        });
        rightRows.forEach(row => {
          let best = 'other', bestN = -1;
          Object.keys(row.node.byKind || {}).forEach(key => {
            if (row.node.byKind[key] > bestN) { bestN = row.node.byKind[key]; best = key; }
          });
          const meta = fmtDur(row.node.seconds) + ' · ' + row.node.percent + '%';
          addBar(rightX, row.ribbonY, row.node.h, KIND_COLOR[best] || 'var(--other)');
          addLabel(rightX + bar + pad, rightW - pad, row.y + (row.slotH - labelH) / 2, row.node.name, meta, row.node.place);
        });
      };
      // The window is wider on this page than on the Garden, and the flow follows it.
      if (root.ResizeObserver) {
        let lastWidth = 0;
        const watch = new ResizeObserver(() => {
          if (!host.isConnected) { if (lastWidth) watch.disconnect(); return; }
          if (lastWidth !== host.clientWidth) { lastWidth = host.clientWidth; draw(); }
        });
        watch.observe(host);
      }
      requestAnimationFrame(draw);
      return card;
    }

    function paintWeek() {
      const rootNode = document.getElementById('dashWeek');
      if (!rootNode) return;
      rootNode.replaceChildren();
      const payload = weekPayload && weekPayload.week && weekPayload.week.start === weekStart ? weekPayload : null;
      const end = payload ? payload.week.end : addDays(weekStart, 6);
      putNav(rootNode, nav(
        payload ? weekTitle(payload.week.start, payload.week.end) : weekTitle(weekStart, end),
        'Previous week', 'Next week',
        atBound(weekStart, weekBounds.earliest, weekBounds.latest, -1),
        atBound(end, weekBounds.earliest, weekBounds.latest, 1),
        () => shiftWeek(-1), () => shiftWeek(1)
      ));
      if (!payload) { rootNode.append(waiting('Reading your week…')); return; }
      const week = payload.week;
      const any = num(week.total) > 0 || list(week.days).some(day => list(day.blocks).length);
      if (!any) { rootNode.append(blank('Nothing was counted this week.')); return; }
      const range = hourRange(list(week.days).reduce((all, day) => all.concat(list(day.blocks)), []));
      const split = el('div', 'dash-split');
      split.append(paintDonut(week), paintLines(week));
      rootNode.append(split);
      const details = paintDetails(week);
      if (details) rootNode.append(details);
      rootNode.append(paintWeekFlow(week, range), paintHeat(week, range), paintTree(week), paintSankey(week));
    }

    function mix(hex, towardWhite) {
      return 'color-mix(in srgb, ' + (hex || 'var(--other)') + ' calc(' + Math.round((1 - towardWhite) * 100) + '% * var(--tint-boost, 1)), var(--sheet))';
    }

    api.shown = shown;
    root.__tpSetDashboard = onData;
    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') arm(); });
  }

  root.Dashboard = api;
  if (root.document) install();
})(typeof window !== 'undefined' ? window : globalThis);
