// The widget's own form for a new task, and what became of it in Structured.
function makeAddTask({holder, told, post, dayStart, tasksOn, dateKey, fmt, add, opened, closed}) {
  // From the approved topic colours, so tasks of one day differ.
  const COLORS = ['#4a9fa9', '#9d79cb', '#8d9ddb', '#76ab2f', '#de8e9f', '#7bbd98', '#33647d'];
  const LENGTHS = [[15, '15m'], [30, '30m'], [45, '45m'], [60, '1h'], [90, '1½h'], [120, '2h'], [180, '3h']];
  const TOLD_FOR_MS = 8000;
  const $ = name => holder.querySelector(`[data-add="${name}"]`);
  const two = n => String(n).padStart(2, '0');
  holder.innerHTML = `
    <h2>Add a task</h2>
    <label><span>What will you do?</span><input data-add="name" maxlength="64" autocomplete="off"></label>
    <div role="group" aria-label="Day"><span>Day</span><div data-add="days"><button type="button">Today</button><button type="button">Tomorrow</button></div></div>
    <div role="group" aria-label="Starts at"><span>Starts at</span><div class="add-time"><button type="button" data-add="earlier" aria-label="15 minutes earlier"></button><input data-add="start" type="time" aria-label="Starts at"><button type="button" data-add="later" aria-label="15 minutes later"></button></div></div>
    <div role="group" aria-label="How long"><span>How long</span><div data-add="lengths"></div></div>
    <p data-add="ends"></p>
    <div class="garden-answers"><button class="main" data-add="send">Add to Structured</button><button type="button" data-add="cancel">Cancel</button></div>`;
  let opensOn = new Date(), ahead = 0, start = 0, length = 60, hide = 0;

  // Counted from the day the form was opened, so midnight does not move the task.
  const day = () => { const date = new Date(opensOn); date.setDate(date.getDate() + ahead); return date; };
  // Never half an emoji: such text can't be saved.
  const whole = text => { const cut = [...String(text || '').trim()].slice(0, 64).join('').trim(); return cut.toWellFormed ? cut.toWellFormed() : cut; };
  const press = (buttons, index) => [...buttons].forEach((button, i) => button.setAttribute('aria-pressed', i === index));
  function paint() {
    press($('days').children, ahead);
    press($('lengths').children, LENGTHS.findIndex(([minutes]) => minutes === length));
    if (document.activeElement !== $('start')) $('start').value = `${two(Math.floor(start / 60))}:${two(start % 60)}`;
    const end = start + length, tasks = tasksOn(day()).sort((a, b) => a.start - b.start), now = new Date();
    const past = dateKey(day()) < dateKey(now) || (dateKey(day()) === dateKey(now) && end <= now.getHours() * 60 + now.getMinutes());
    const clash = tasks.find(task => task.start < end && task.start + task.duration > start);
    const next = tasks.find(task => task.start >= end);
    $('ends').textContent = past ? `This time is over. It ended at ${fmt(end)}.` : clash ? `Ends at ${fmt(end)}. ${clash.name} is planned from ${fmt(clash.start)} to ${fmt(clash.start + clash.duration)}.`
      : next?.start === end ? `Ends at ${fmt(end)}, when your next task starts.` : next ? `Ends at ${fmt(end)}, before your next task at ${fmt(next.start)}.` : `Ends at ${fmt(end)}.`;
    $('send').disabled = !whole($('name').value) || !$('start').value;
  }
  const move = step => { start = Math.min(1425, Math.max(0, (Math.floor(start / 15) + (step < 0 && start % 15 ? 0 : step < 0 ? -1 : 1)) * 15)); $('start').blur(); paint(); };

  LENGTHS.forEach(([minutes, label]) => {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = label;
    button.onclick = () => { length = minutes; paint(); };
    $('lengths').append(button);
  });
  [...$('days').children].forEach((button, index) => { button.onclick = () => { ahead = index; paint(); }; });
  $('earlier').onclick = () => move(-1);
  $('later').onclick = () => move(1);
  $('start').oninput = () => {
    const [hours, minutes] = $('start').value.split(':').map(Number);
    if (Number.isFinite(hours) && Number.isFinite(minutes)) start = hours * 60 + minutes;
    paint();
  };
  $('start').onblur = paint;
  $('name').oninput = paint;
  $('cancel').onclick = close;
  holder.onkeydown = event => { if (event.key === 'Escape') close(); };
  holder.onsubmit = event => {
    event.preventDefault();
    const name = whole($('name').value);
    if (!name || !$('start').value || holder.hidden) return;
    const date = day(), used = tasksOn(date).map(task => String(task.color).toLowerCase());
    const task = add({name, start, duration: length, date: dateKey(date), color: COLORS.find(color => !used.includes(color)) || COLORS[used.length % COLORS.length]});
    close();
    show({state: 'sending', id: task.id});
    post('structuredTask', {action: 'send', id: task.id});
  };

  function open(draft = {}) {
    opensOn = new Date();
    const minute = opensOn.getHours() * 60 + opensOn.getMinutes();
    ahead = draft.tomorrow ? 1 : 0;
    start = draft.start ?? (ahead ? dayStart() : (Math.floor(minute / 15) + 1) * 15);
    // Nothing starts today any more, so the form begins with tomorrow.
    if (start >= 1440) { ahead = 1; start = dayStart(); }
    length = 60;
    $('name').value = whole(draft.name);
    holder.hidden = false;
    told.hidden = true;
    opened();
    paint();
    requestAnimationFrame(() => $('name').focus());
  }
  function close() {
    if (holder.hidden) return;
    holder.hidden = true;
    told.hidden = !told.childElementCount;
    closed();
  }

  // One line for what became of the task, and a button only where one helps.
  function show(news) {
    clearTimeout(hide);
    if (!news || news.state === 'gone') { told.replaceChildren(); told.hidden = true; return; }
    const again = () => { show({state: 'sending', id: news.id}); post('structuredTask', {action: 'send', id: news.id}); };
    const keep = () => { show(null); post('structuredTask', {action: 'keep', id: news.id}); };
    const [title, line, ...buttons] = {
      sending: ['Adding to Structured', 'This takes a moment.'],
      signin: ['Sign in to Structured', 'The page is open in your browser. Your task waits here.', ['Not now', () => post('structuredTask', {action: 'stop'})]],
      sent: ['Added to Structured', ''],
      failed: ['Not in Structured yet', `${news.why === 'offline' ? 'There is no internet. ' : ''}Your task is safe here in Timepass.`, ['Try again', again], ['Keep here', keep]],
    }[news.state] || [];
    if (!title) return;
    const strong = document.createElement('strong'), p = document.createElement('p'), row = document.createElement('div');
    strong.textContent = title;
    p.textContent = line;
    row.className = 'garden-answers';
    row.append(...buttons.map(([label, act]) => {
      const button = document.createElement('button');
      button.type = 'button';
      button.textContent = label;
      button.onclick = act;
      return button;
    }));
    told.replaceChildren(strong, ...(line ? [p] : []), ...(buttons.length ? [row] : []));
    told.hidden = !holder.hidden;
    // An older task that did not arrive is told again once this one has.
    if (news.state === 'sent') hide = setTimeout(() => show(news.next ? {state: 'failed', id: news.next} : null), TOLD_FOR_MS);
  }
  return {open, close, show, get isOpen() { return !holder.hidden; }};
}
