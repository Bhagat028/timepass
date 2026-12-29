// A fixed local week, separate from the user's clock, calendar and planner.
const RealDate = Date;
let sampleTime = new RealDate(2026, 11, 28, 9).getTime();
window.Date = class extends RealDate {
  constructor(...args) { super(...(args.length ? args : [sampleTime])); }
  static now() { return sampleTime; }
};
document.documentElement.classList.add('embed', 'framed');
// Include widths beyond the drag range to stress layout and mini mode.
window.TIMEPASS_LIMITS = {minWidth:150, minHeight:150, maxWidth:720, maxHeight:720, mini:150};
window.TIMEPASS_PROPS = {dayStartMin: 420, dayEndMin: 1380, visualCue: false};
window.errors = [];
window.addEventListener('error', e => errors.push(e.message));

const week = [
  ['09:14', 'Read a book', 'Team catch-up', '16 min left'],
  ['19:12', '', 'Write down today’s work and plan tomorrow', '18 min until next task'],
  ['14:54', 'Sketch the next version of the dashboard', 'Take a walk', '6 min left'],
  ['11:38', 'Edit photos', 'Lunch', '22 min left', 1],
  ['16:40', 'Review the week', 'Call home', '20 min left', 2],
  ['18:25', 'Water the plants', '', '5 min left'],
  ['23:05', '', '', '']
];
window.sample = (index, width, height) => {
  const [time, current, next, timer, warning = 0] = week[index];
  const [h, m] = time.split(':').map(Number), minute = h * 60 + m;
  sampleTime = new RealDate(2026, 11, 28 + index, h, m).getTime();
  const tasks = [];
  if (index === 6) [45, 30, 45, 50, 20].forEach((duration, i) => {
    tasks.push({id:'done'+i, name:'Task '+i, start:435+i*90, duration, done:true});
  });
  if (index && index < 6) tasks.push({id:'earlier', name:'Morning walk',start:440,duration:30,done:true});
  if (current) tasks.push({id:'current', name:current, start:minute-24, duration:24+parseInt(timer)});
  if (next) tasks.push({id:'next', name:next, start:minute+(current ? 35 : 18),duration:25});
  __tpSetPanel(width, false, height);
  __tpSetTasks(tasks);
  __tpSetActivity({warning, grown:index === 6 ? Array.from({length:42}, (_,i) => ['Plant '+i, 40, false]) : [],
    distractedFor:warning === 2 ? 600 : warning*120, distractedBy:'YouTube'});
  const el = id => document.getElementById(id), rect = id => el(id).getBoundingClientRect();
  const scroller = el('dayOverview').parentElement;
  scroller.scrollTop = 0;
  const issues = errors.splice(0);
  function expect(id, text) {
    if (el(id).textContent !== text) issues.push(id + ' expected ' + text + ', got ' + el(id).textContent);
  }
  expect('clockTime', (h%12 || 12) + time.slice(2) + (h < 12 ? ' AM' : ' PM'));
  const complete = index === 6;
  expect('gardenDoing', complete ? (height < 219 ? 'Day complete' : 'Your day is complete') : current || 'Free time');
  if (complete !== document.documentElement.hasAttribute('data-complete')) issues.push('wrong completion state');
  if (complete) {
    if (rect('gardenNext').width || rect('gardenTimer').width) issues.push('redundant task information');
    const ring = rect('gardenFace'), add = rect('gardenAdd'), title = rect('gardenDoing');
    if (!ring.width || Math.abs(ring.height - ring.width) > 1 || ring.bottom > height) issues.push('ring clipped');
    if (height >= 303 && Math.abs(ring.x + ring.width / 2 - width / 2) > 1) issues.push('ring off centre');
    if (add.bottom > height || add.top < title.bottom - 1) issues.push('add task overlaps title or edge');
    if (height >= 260 && (!rect('gardenHours').width || rect('gardenHours').bottom > height)) issues.push('day strip missing');
    if (!document.querySelector('.garden-animal') || document.querySelectorAll('.garden-tree').length !== 5)
      issues.push('plants or animal missing');
  }
  expect('gardenTimer', height < 235 && width < 320 ? timer.replace('until next task','until next') : timer);
  expect('gardenNext', next || (height < 235 ? 'None today' : 'Nothing else scheduled today'));
  if (current) expect('gardenNow', ['I am growing','Come back to me','Go back, or I will wither'][warning]);
  const panel = document.querySelector('.panel');
  if (panel.offsetHeight !== height || panel.offsetWidth !== width) issues.push('size changed');
  for (const id of ['gardenAdd','resizeGrip','resizeLeft','gardenMenuButton']) {
    const box = rect(id);
    if (document.elementFromPoint(box.x+box.width/2, box.y+box.height/2) !== el(id)) issues.push(id + ' unreachable');
  }
  for (const id of ['resizeLeft', 'resizeGrip']) {
    const cue = getComputedStyle(el(id), '::after');
    if (rect(id).width !== 32 || rect(id).height !== 30) issues.push(id + ' target size');
    if (!el(id).matches(':hover, :active') && cue.opacity !== '0') issues.push(id + ' visible at rest');
    if (cue.backgroundImage !== 'none' || !parseFloat(cue.borderBottomRightRadius)) issues.push(id + ' missing curve');
  }
  const bottom = scroller.getBoundingClientRect().bottom + 1;
  if (timer && rect('gardenTimer').bottom > bottom) issues.push('timer below fold');
  if (rect('gardenNext').bottom > bottom) issues.push('next below fold');
  if (width === 380 && height >= 380 && rect('gardenHours').bottom > bottom) issues.push('day strip below fold');
  if (current && !rect('gardenNow').width) issues.push('plant message missing');
  const expectedRing = warning === 2 ? '#ff4b4b' : warning ? '#ffc800' : parseInt(timer) <= 10 ? '#ffffff' : '#a9d46a';
  if (getComputedStyle(el('dayOverview')).getPropertyValue('--left').trim() !== expectedRing) issues.push('ring colour');
  return issues;
};
// Flush one captured pointer movement per frame, then reverse the same path.
// No native resize or synthetic event is sent to the user's desktop.
window.sweep = () => {
  const original = window.requestAnimationFrame;
  const el = id => document.getElementById(id);
  const panel = document.querySelector('.panel');
  const failures = [];
  let flush;
  window.requestAnimationFrame = fn => { flush = fn; return 1; };
  try {
    for (const side of ['resizeLeft','resizeGrip']) {
      const sign = side === 'resizeLeft' ? -1 : 1;
      const grip = el(side);
      grip.setPointerCapture = () => {};
      sample(2, 227, 150);
      if (sign < 0) __tpSetActivity({breakUntil:sampleTime + 420000});
      const pointer = {pointerId:42, button:0, preventDefault(){}, screenX:0, screenY:0};
      grip.onpointerdown(pointer);
      const path = [];
      for (let x = 0; x <= 170; x += 2) path.push([227+x,150+x]);
      for (let y = 321; y <= 460; y++) path.push([397,y]);
      for (const [w,h] of [...path, ...path.reverse()]) {
        grip.onpointermove({...pointer,screenX:sign*(w-227),screenY:h-150});
        flush();
        const add = el('gardenAdd').getBoundingClientRect();
        const handle = grip.getBoundingClientRect();
        if (panel.offsetWidth !== w || panel.offsetHeight !== h ||
            (sign < 0 && (el('gardenDoing').textContent !== 'Break' || el('gardenTimer').textContent !== '7 min left')) ||
            Math.abs(add.x + add.width/2 - w/2) > 1 || Math.abs(add.bottom - (h-3)) > 1 ||
            handle.bottom !== h || (sign < 0 ? handle.left !== 0 : handle.right !== w)) {
          failures.push(side + ' lost pointer or add button at ' + w + '×' + h);
          break;
        }
      }
      grip.onpointerup({...pointer,type:'pointerup'});
      delete grip.setPointerCapture;
    }
  } finally { window.requestAnimationFrame = original; }
  return failures;
};

// Keep the real plan running while the break owns the face. Run these checks
// with a fixed clock so a slow machine cannot change the expected number.
window.checkBreak = (width, height) => {
  const failures = sample(0, width, height);
  const el = id => document.getElementById(id);
  const positions = ['clockTime', 'gardenDoing', 'gardenTimer', 'gardenNext', 'gardenFace', 'gardenAdd', 'gardenHours']
    .map(id => [id, el(id).getBoundingClientRect()]);
  const until = sampleTime + 600000;
  __tpSetActivity({warning:1, distractedBy:'YouTube', distractedFor:120});
  const takeBreak = [...el('gardenResponses').children].find(b => b.textContent === 'A break');
  if (!takeBreak) return [...failures, 'break button missing'];
  takeBreak.click();
  function check(timer, next, fraction) {
    const button = el('endBreak').getBoundingClientRect();
    if (el('gardenDoing').textContent !== 'Break' || el('gardenTimer').textContent !== timer ||
        el('gardenNext').textContent !== next || el('gardenStatus').textContent ||
        parseFloat(el('faceLeft').getAttribute('stroke-dasharray')) !== fraction)
      failures.push('wrong break state at ' + timer);
    if (!el('endBreak').contains(document.elementFromPoint(button.x+button.width/2, button.y+button.height/2)) ||
        el('gardenNext').getBoundingClientRect().bottom > el('dayOverview').parentElement.getBoundingClientRect().bottom + 1)
      failures.push('break controls do not fit at ' + timer);
  }
  check('10 min left', 'Read a book', 101);
  for (const [id, before] of positions) {
    const after = el(id).getBoundingClientRect();
    if (Math.abs(before.x - after.x) > 0.5 || Math.abs(before.y - after.y) > 0.5)
      failures.push(id + ' moved on break');
  }
  if (el('clockTime').getBoundingClientRect().right > el('endBreak').getBoundingClientRect().left)
    failures.push('clock overlaps End break');
  sampleTime += 180000;
  __tpSetActivity({breakUntil:until});
  check('7 min left', 'Read a book', 70);
  el('endBreak').click();
  if (!el('endBreak').hidden || el('gardenDoing').textContent !== 'Read a book' ||
      el('gardenTimer').textContent !== '13 min left') failures.push('early return');
  __tpSetActivity({breakUntil:until});
  sampleTime = until - 30000;
  __tpRepaint();
  check('30 sec left', 'Read a book', 5);
  sampleTime = until;
  __tpRepaint();
  if (!el('endBreak').hidden || el('gardenTimer').textContent !== '6 min left' ||
      el('gardenNext').textContent !== 'Team catch-up') failures.push('automatic return');
  // The short task finishes before this second break is over.
  sample(2, width, height);
  __tpSetActivity({breakUntil:sampleTime + 600000});
  check('10 min left', 'Take a walk', 101);
  return failures;
};

// A day boundary is separate from the end of the last task. Exercise the real
// form without submitting anything to a planner.
window.checkDayEnd = () => {
  const failures = [], el = id => document.getElementById(id);
  const completed = () => document.documentElement.hasAttribute('data-complete');
  const expect = (condition, label) => { if (!condition) failures.push(label); };
  for (const [width, height] of [[150,150], [227,150], [230,230], [320,320], [539,452], [380,640]]) {
    sample(6, width, height);
    const form = el('addTask');
    el('gardenAdd').click();
    expect(!form.hidden && form.offsetHeight > 0, 'form not visible');
    expect(form.querySelector('[data-add="days"]').lastElementChild.getAttribute('aria-pressed') === 'true', 'tomorrow not selected');
    expect(form.querySelector('[data-add="start"]').value === '07:00', 'wrong day start');
    form.querySelector('[data-add="cancel"]').click();
    const panel = document.querySelector('.panel');
    expect(completed() && panel.offsetWidth === width && panel.offsetHeight === height, 'cancel changed size');
  }
  sampleTime = new RealDate(2027, 0, 3, 22, 59).getTime();
  __tpSetTasks([]);
  expect(!completed(), 'finished too early');
  sampleTime += 60000;
  __tpRepaint();
  expect(completed(), 'missed end of day');
  __tpSetActivity({breakUntil: sampleTime + 420000});
  expect(!completed() && !el('endBreak').hidden && el('gardenTimer').textContent === '7 min left', 'late break hidden');
  el('endBreak').click();
  expect(completed(), 'did not return from break');
  __tpSetTasks([{id:'late', name:'Evening walk', start:1390, duration:20}]);
  expect(!completed() && el('gardenNext').textContent === 'Evening walk', 'late plan hidden');
  sampleTime += 600000;
  __tpRepaint();
  expect(!completed() && el('gardenDoing').textContent === 'Evening walk', 'late task hidden');
  sampleTime += 1200000;
  __tpRepaint();
  expect(completed(), 'did not return from late task');
  sampleTime += 1800000;
  __tpRepaint();
  expect(!completed(), 'completion carried over at midnight');
  return failures.concat(errors.splice(0));
};
