// The land and its trees, drawn the same way by the panel (index.html) and by the
// time map (time-map.html), so a task has the same plant everywhere.
window.Garden = (() => {
  const clamp = (value, low, high) => Math.max(low, Math.min(high, value));

  // Every plant there is, in the order they open: its name, its place in
  // garden-trees.webp and how many plants must have been kept alive before it.
  const PLANTS = [['Pine', 0, 0], ['Daisy', 18, 0], ['Cherry blossom', 1, 1], ['Sunflower', 19, 2],
    ['Shade tree', 4, 3], ['Azalea', 20, 5], ['Lilac tree', 2, 7], ['Wildflower', 21, 9],
    ['Blue pine', 5, 12], ['Magnolia', 22, 15], ['Snow tree', 7, 20], ['Birch', 24, 25],
    ['Lotus', 23, 32], ['Apple tree', 25, 40], ['Palm', 26, 55], ['Plum tree', 11, 70],
    ['Tall fir', 6, 85], ['Ginkgo', 27, 100]]
    .map(([name, sprite, need]) => ({name, sprite, need, flower: sprite >= 18 && sprite <= 23}));
  const SPROUT = 13, DEAD_TREE = 14, DEAD_FLOWER = 28;
  // A shorter task grows a flower, a longer one a tree.
  const TREE_MINUTES = 25;
  const isFlower = minutes => minutes < TREE_MINUTES;
  const deadSprite = minutes => isFlower(minutes) ? DEAD_FLOWER : DEAD_TREE;
  // Which plant each task grew, from the first task ever to the last. A plant that
  // has just opened goes to the next task that fits; otherwise a task grows the
  // plant it had last time. Every page must ask with the whole past, or they differ.
  // One that is still growing is not counted as kept alive yet.
  function growPlants(tasks) {
    const planted = new Set(), own = new Map();
    let alive = 0;
    const plants = tasks.map(({name, minutes, dead, growing}) => {
      const flower = isFlower(minutes), id = `${flower} ${name}`;
      const open = PLANTS.filter(plant => plant.flower === flower && plant.need <= alive);
      const owners = plant => [...own.values()].filter(each => each === plant).length;
      const plant = (!dead && open.find(each => !planted.has(each))) || own.get(id)
        || open.reduce((best, each) => owners(each) < owners(best) ? each : best);
      own.set(id, plant);
      if (!dead) planted.add(plant);
      if (!dead && !growing) alive++;
      return plant;
    });
    return {plants, alive};
  }

  // The animals that come to live here: name, place in garden-animals.webp and how
  // many plants must have been kept alive. They come with the stages.
  const ANIMALS = [['Butterfly', 0, 1], ['Rabbit', 1, 3], ['Owl', 2, 12], ['Deer', 3, 32], ['Fox', 4, 85]]
    .map(([name, picture, need]) => ({name, picture, need}));
  const LEAVES_AFTER = 3;
  // Who lives here now. The newest one goes away while the last three plants in a
  // row are dead, and is back with the next one kept alive.
  function herd(tasks) {
    const over = tasks.filter(task => !task.growing), alive = over.filter(task => !task.dead).length;
    const here = ANIMALS.filter(animal => animal.need <= alive);
    const lost = over.length - 1 - over.findLastIndex(task => !task.dead);
    return {here, away: lost >= LEAVES_AFTER && here.length ? here.pop() : null};
  }

  const SLOT_MINUTES = 10;
  // A tree is gone for good once this share of its task went to distractions.
  const DEADLY_SHARE = .25;
  const slotAt = (slots, minute) => slots?.[Math.floor(minute / SLOT_MINUTES)] || '.';
  function lostShare(task, slots) {
    let lost = 0;
    for (let at = task.start + SLOT_MINUTES / 2; at < task.start + task.duration; at += SLOT_MINUTES) {
      if (slotAt(slots, at) === 'd') lost++;
    }
    return lost * SLOT_MINUTES / task.duration;
  }
  const seenAtMac = (task, slots) => {
    for (let at = task.start + SLOT_MINUTES / 2; at < task.start + task.duration; at += SLOT_MINUTES) if (slotAt(slots, at) !== '.') return true;
    return false;
  };
  const treeSize = minutes => .74 + .26 * Math.min(1, minutes / 90);
  // One plant for each task that has begun, in the order of the day. A task spent
  // away from the Mac was not seen, so it has one only once it is ticked off.
  // `past` holds every plant of the days before, first to last.
  function plantings({minute, list, past = [], current, slots, isDone}) {
    const things = list.filter(task => task === current || isDone(task) || (task.start <= minute && seenAtMac(task, slots))).map(task =>
      ({name: task.name, start: task.start, end: task.start + task.duration, minutes: task.duration,
        dead: lostShare(task, slots) >= DEADLY_SHARE, current: task === current, growing: task === current}));
    // The one still growing comes last, as the time map does not have it yet.
    const order = [...things.filter(thing => !thing.growing), ...things.filter(thing => thing.growing)];
    const {plants} = growPlants([...past, ...order]);
    return things.map(thing => {
      const sprite = thing.dead ? deadSprite(thing.minutes) : plants[past.length + order.indexOf(thing)].sprite, flower = isFlower(thing.minutes);
      if (!thing.current) return {...thing, flower, sprite, size: treeSize(thing.minutes)};
      const grown = clamp((minute - thing.start) / thing.minutes, 0, 1), sprout = !thing.dead && grown < .12;
      return {...thing, flower, sprite: sprout ? SPROUT : sprite, size: thing.dead ? 1 : sprout ? .7 : .55 + .6 * grown};
    });
  }

  // The land is drawn on a 200 by 200 field: a diamond of tiles with earth below.
  const LAND_TOP = 60, LAND_DEPTH = 20, SLOPE = .5774;
  function groundMarkup(tiles) {
    const point = (across, down) => `${(100 + across).toFixed(1)} ${(LAND_TOP + down).toFixed(1)}`;
    const half = 100 / tiles, bottom = 200 * SLOPE, middle = 100 * SLOPE;
    let checks = '', tufts = '';
    for (let row = 0; row < tiles; row++) {
      for (let column = 0; column < tiles; column++) {
        const x = (column - row) * half, y = (column + row) * half * SLOPE;
        if ((row + column) % 2) checks += `M${point(x, y)}L${point(x + half, y + half * SLOPE)}L${point(x, y + 2 * half * SLOPE)}L${point(x - half, y + half * SLOPE)}Z`;
        const tx = x + ((row * 7 + column * 3) % 5 - 2) * half * .16, ty = y + half * SLOPE * 1.45;
        tufts += `M${point(tx - 2, ty - 2.6)}L${point(tx, ty)}L${point(tx + 2, ty - 3)}M${point(tx, ty)}L${point(tx, ty - 3.8)}`;
      }
    }
    // The grass hangs over the earth in uneven blades.
    const fringe = side => {
      let path = `M${point(-100 * side, middle)}L${point(0, bottom)}`;
      for (let step = 0; step <= 20; step++) {
        const along = step / 20, drop = step % 2 ? 4 + (step * 5 % 4) : 7.5 + (step * 3 % 5);
        path += `L${point(-100 * side * along, bottom - (bottom - middle) * along + drop)}`;
      }
      return path + 'Z';
    };
    const wall = side => `M${point(-100 * side, middle)}L${point(0, bottom)}L${point(0, bottom + LAND_DEPTH)}L${point(-100 * side, middle + LAND_DEPTH)}Z`;
    const stones = [[-78, 13], [-55, 15], [-34, 12.5], [-14, 15], [18, 14], [41, 12.5], [62, 15], [83, 13]]
      .map(([x, down]) => `<ellipse cx="${100 + x}" cy="${(LAND_TOP + bottom - (bottom - middle) * Math.abs(x) / 100 + down).toFixed(1)}" rx="4" ry="2.2"/>`).join('');
    return `<path fill="#563c1f" d="${wall(1)}"/><path fill="#7a5631" d="${wall(-1)}"/><g fill="#94704a" opacity=".6">${stones}</g>` +
      `<path fill="#72972c" d="${fringe(1)}"/><path fill="#85ae36" d="${fringe(-1)}"/>` +
      `<path fill="#9dcc43" d="M${point(0, 0)}L${point(100, middle)}L${point(0, bottom)}L${point(-100, middle)}Z"/>` +
      `<path fill="#a9d54e" d="${checks}"/><path fill="none" stroke="#7f9f37" stroke-width=".9" stroke-linecap="round" d="${tufts}"/>`;
  }
  // The tile of the task that is on now.
  function tileMarkup([x, y], half) {
    const wide = half * .93, deep = wide * SLOPE;
    return `<path fill="#d6eba0" stroke="#ffffff" stroke-width="1.6" stroke-linejoin="round" d="M${x} ${y - deep}L${x + wide} ${y}L${x} ${y + deep}L${x - wide} ${y}Z"/>`;
  }
  function setSprite(element, sprite) {
    element.style.backgroundPosition = `${sprite % 6 * 20}% ${Math.floor(sprite / 6) * 25}%`;
  }
  function setAnimal(element, picture) { element.style.backgroundPosition = `${picture * 25}% 0%`; }
  const drawn = new WeakMap();
  // Draws into a box that holds an <svg> for the ground and a <div> for the trees.
  // Returns where the top of the plant that speaks is, for its bubble.
  function renderLand(box, things, {mood = 'calm', small = false, animals = []} = {}) {
    const plants = things.slice(small ? -9 : -100), least = small ? 2 : 3;
    // Animals stand on the first tiles in front of the plants. On the smallest
    // land one only comes where a tile is free, so that the plants stay large.
    const free = small ? Math.max(least, Math.ceil(Math.sqrt(plants.length))) ** 2 - plants.length : animals.length;
    const shown = [...plants, ...animals.slice(0, free).map(({name, picture}) => ({animal: true, sprite: picture, size: .82, label: name}))];
    const tiles = Math.max(least, Math.ceil(Math.sqrt(shown.length)));
    const half = 100 / tiles, room = Math.min(half * 2.5, 72);
    const cells = [];
    for (let sum = 0; sum <= 2 * (tiles - 1); sum++) {
      for (let row = Math.max(0, sum - tiles + 1); row <= Math.min(sum, tiles - 1); row++) cells.push([row, sum - row]);
    }
    let speaker = null, tile = null;
    const placed = shown.map((thing, index) => {
      const [row, column] = cells[index];
      const x = 100 + (column - row) * half, y = LAND_TOP + (column + row + 1) * half * SLOPE;
      const state = thing.dead ? 'dead' : thing.current && mood !== 'calm' ? 'drying' : 'alive';
      const size = Math.min(room * thing.size, 78);
      if (thing.current) tile = [x, y];
      if (thing.speaks) speaker = {x, y: y - size * .93};
      return {x, y, size, sprite: thing.sprite, state, label: thing.label, animal: !!thing.animal};
    });
    const key = JSON.stringify([tiles, placed.map(({x, y, size, sprite, state, label, animal}) => [x, y, Math.round(size), sprite, state, label, animal])]);
    if (key === drawn.get(box)) return speaker;
    drawn.set(box, key);
    const shade = placed.map(({x, y, size}) => `<ellipse cx="${x}" cy="${y}" rx="${size * .27}" ry="${size * .11}" fill="#5c7d26" opacity=".5"/>`).join('');
    box.querySelector('svg').innerHTML = groundMarkup(tiles) + (tile ? tileMarkup(tile, half) : '') + shade;
    const trees = box.querySelector('div');
    while (trees.children.length > placed.length) trees.lastElementChild.remove();
    while (trees.children.length < placed.length) trees.append(document.createElement('i'));
    placed.forEach(({x, y, size, sprite, state, animal}, index) => {
      const tree = trees.children[index];
      tree.className = animal ? 'garden-animal' : 'garden-tree';
      tree.dataset.state = state;
      Object.assign(tree.style, {left: `${(x - size / 2) / 2}%`, top: `${(y - size * .945) / 2}%`, width: `${size / 2}%`, height: `${size / 2}%`});
      (animal ? setAnimal : setSprite)(tree, sprite);
      tree.title = placed[index].label || '';
    });
    return speaker;
  }

  return {ANIMALS, PLANTS, deadSprite, growPlants, herd, plantings, renderLand, setAnimal, setSprite, treeSize};
})();
