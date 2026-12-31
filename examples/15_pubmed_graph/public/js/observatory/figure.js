// The frame around a chart: its question, what it says, the table, and a menu.
import { draw } from '../charts.js';
import { h, toast } from '../ui.js';
import { lighten } from './parts.js';

function save(name, href) {
  h('a', { href, download: name }).click();
}

async function picture(chart, name, type) {
  if (type === 'svg') {
    const url = URL.createObjectURL(new Blob([await chart.view.toSVG()], { type: 'image/svg+xml' }));
    save(`${name}.svg`, url);
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  } else {
    // Light ink needs its dark field; the SVG stays transparent
    const own = chart.view.background();
    try { save(`${name}.png`, await chart.view.background('#070b13').toImageURL('png', 2)); } finally { chart.view.background(own); }
  }
}

function showSpec(name, spec) {
  // What it draws comes first, then the rows
  const { datasets, data, ...rest } = spec, text = JSON.stringify({ ...rest, data, datasets }, null, 2);
  const dialog = h('dialog.spec', { 'aria-label': `Specification of ${name}`, onclose: () => dialog.remove() },
    h('header', h('h2', 'Vega specification'), h('button.btn', { onclick: () => navigator.clipboard.writeText(text).then(() => toast('Copied.'), () => toast('The browser did not allow copying.', true)) }, 'Copy'),
      h('button.btn', { onclick: () => dialog.close() }, 'Close')), h('pre.mono', { tabIndex: 0 }, text));
  document.querySelector('.view-observatory').append(dialog);
  dialog.showModal();
}

function tableOf({ head, rows, note }, title) {
  const numeric = head.map((_name, i) => rows.length && rows.every(row => typeof row[i] === 'number' || row[i] === '' || /^[+−]?[\d.]+%?$/.test(row[i])));
  const cell = (tag, value, i) => h(numeric[i] ? `${tag}.num` : tag, tag === 'th' ? { scope: 'col' } : {}, value instanceof Node ? value : String(value));
  return h('div.table', { tabIndex: 0, role: 'region', 'aria-label': `${title} as a table` }, h('table.data', h('thead', h('tr', head.map((name, i) => cell('th', name, i)))),
    h('tbody', rows.map(row => h('tr', row.map((value, i) => cell('td', value, i)))))), note && h('p.quiet', note));
}

export class Figure {
  constructor(chart) {
    this.chart = chart;
    this.says = h('p.says');
    this.extra = h('div.extra');
    this.el = h('div.plot');
    this.aside = chart.aside && h('aside');
    this.toggle = h('button.btn.bare', { type: 'button', 'aria-pressed': 'false', onclick: () => this.flip() }, 'Table');
    const act = work => async event => { event.currentTarget.closest('details').open = false; try { await work(); } catch (error) { toast(error.message, true); } };
    this.menu = h('details.menu', { onkeydown: event => { if (event.key === 'Escape' && this.menu.open) { event.stopPropagation(); this.menu.open = false; this.menu.firstChild.focus(); } } },
      h('summary.btn.bare', { 'aria-label': `Save “${chart.title}”` }, 'Save'), h('div',
        h('button', { type: 'button', onclick: act(() => picture(this.live, `atlas-${chart.name}`, 'svg')) }, 'Save as SVG'),
        h('button', { type: 'button', onclick: act(() => picture(this.live, `atlas-${chart.name}`, 'png')) }, 'Save as PNG'),
        h('button', { type: 'button', onclick: act(() => showSpec(chart.title, this.spec)) }, 'Show the Vega spec')));
    this.root = h('section', { id: `chart-${chart.name}`, 'aria-label': chart.title },
      h('header', h('h2', chart.title), this.says, h('div.tools', this.toggle, this.menu)),
      this.extra, h('div.body', this.el, this.aside), h('p.about', chart.about));
    this.width = 0;
  }

  /** New numbers: writes the words now; the caller draws. */
  fill(data) {
    const { chart } = this;
    this.data = data;
    this.gone = chart.empty(data);
    this.root.classList.remove('waiting');
    this.root.classList.toggle('without', this.gone);
    this.says.replaceChildren(...(this.gone ? [chart.none?.(data) || 'Too few articles pass the filters to draw this.'] : chart.says(data)));
    this.extra.replaceChildren(...(!this.gone && chart.controls ? [chart.controls(data, { redraw: () => { this.fill(data); this.draw(); }, chart: () => this.live })] : []));
    this.aside?.replaceChildren(...(this.gone ? [] : chart.beside(data)));
    if (this.table && !this.gone) this.show();
  }

  show() {
    this.table?.remove();
    this.table = tableOf(this.chart.table(this.data), this.chart.title);
    this.root.querySelector('.body').after(this.table);
  }

  flip() {
    if (!this.data || this.gone) return;
    const on = !this.table;
    if (on) this.show(); else { this.table.remove(); this.table = null; }
    this.root.classList.toggle('as-table', on);
    this.toggle.setAttribute('aria-pressed', String(on));
    if (!on) this.draw();
  }

  async draw() {
    if (!this.data || this.table) return;
    const turn = this.turn = (this.turn || 0) + 1;
    if (this.gone) { this.stop(); this.el.replaceChildren(); return; }
    const { chart, data } = this, width = this.width = Math.floor(this.el.clientWidth);
    if (width < 80) return;
    this.el.style.minHeight = `${this.el.offsetHeight}px`; // so that the page does not jump
    this.stop();
    const spec = this.spec = chart.spec({ data, width });
    const live = await draw(this.el, spec, { click: (datum, view, item) => chart.click?.(datum, view, item) });
    this.el.style.minHeight = '';
    if (turn !== this.turn || this.left) { live.stop(); return; }
    this.live = live;
    chart.drawn?.({ view: live.view, data, width });
  }

  /** The focus changed: only brightness does, the chart stays. */
  relight() {
    if (!this.live) return;
    for (const [name, rows] of Object.entries(this.chart.datasets({ data: this.data, width: this.width }))) this.live.view.data(name, lighten(rows));
    this.chart.relit?.(this.live.view);
    this.live.view.runAsync();
  }

  stop() { if (this.live) { this.live.stopped = true; this.live.stop(); this.live = null; } }
  leave() { this.left = true; this.stop(); }
}
