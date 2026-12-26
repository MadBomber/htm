// Vega and Vega-Lite charts in the Atlas's colours.
//
//   const chart = await draw(el, spec, { click: (datum, view) => …, signals: { name: value => … } });
//   chart.view   the Vega view;  chart.stop()  call it in unmount
//
// spec is Vega-Lite unless its $schema says Vega. Give data inline
// ({ data: { values } }); width "container" fills el.

let loaded;
function load() {
  const script = file => new Promise((done, fail) => {
    const tag = Object.assign(document.createElement('script'), { src: `/vendor/${file}`, onload: done, onerror: () => fail(new Error(`${file} did not load.`)) });
    document.head.append(tag);
  });
  return loaded ??= script('vega.js').then(() => script('vega-lite.js'))
    .then(() => Promise.all([import('/vendor/vega-interpreter.js?v=1'), script('vega-embed.js')])).then(([{ expressionInterpreter }]) => expressionInterpreter);
}

export const COLORS = ['#338ced', '#e76624', '#00a888', '#d28e05', '#e24d8b', '#0aac23', '#9887ef', '#eb6263'];
export const RAMP = ['#12233d', '#0f4a96', '#1b64be', '#257de0', '#519ced', '#84b9f3', '#cce3fd']; // little to much
const INK = '#e9eef6', INK2 = '#a3b1c6', LINE = '#24324a', FONT = 'Archivo, system-ui, sans-serif';

export const THEME = {
  background: 'transparent', font: FONT, padding: 0,
  view: { stroke: 'transparent' },
  title: { color: INK, font: FONT, fontSize: 14, fontWeight: 600, anchor: 'start', subtitleColor: INK2, subtitleFont: FONT, subtitleFontSize: 12, offset: 12 },
  axis: { labelColor: INK2, titleColor: INK2, gridColor: LINE, domainColor: LINE, tickColor: LINE, labelFont: FONT, titleFont: FONT,
          labelFontSize: 12, titleFontSize: 12, titleFontWeight: 400, gridWidth: 1, tickSize: 4, labelPadding: 6 },
  axisBand: { grid: false, ticks: false, domain: false },
  legend: { labelColor: INK2, titleColor: INK2, labelFont: FONT, titleFont: FONT, labelFontSize: 12, titleFontSize: 12, titleFontWeight: 400, symbolSize: 90, symbolStrokeWidth: 0 },
  header: { labelColor: INK, titleColor: INK2, labelFont: FONT, titleFont: FONT, labelFontSize: 12 },
  text: { color: INK, font: FONT, fontSize: 12 },
  bar: { color: COLORS[0], cornerRadiusEnd: 3 }, line: { color: COLORS[0], strokeWidth: 2 }, area: { color: COLORS[0] },
  point: { color: COLORS[0], filled: true, size: 70 }, circle: { color: COLORS[0], size: 70 }, rule: { color: LINE },
  rect: { color: COLORS[0] }, arc: { stroke: '#0e1522', strokeWidth: 1 },
  range: { category: COLORS, ramp: RAMP, heatmap: RAMP, ordinal: RAMP }
};

export async function draw(el, spec, { click, signals = {}, actions = false } = {}) {
  const interpreter = await load();
  el.classList.add('chart');
  const vega = /\/vega\//.test(spec.$schema || '');
  const result = await vegaEmbed(el, spec, {
    mode: vega ? 'vega' : 'vega-lite', renderer: 'svg', actions, config: THEME, theme: undefined,
    ast: true, expr: interpreter, // no eval: see POLICY in app.rb
    tooltip: { theme: 'atlas' }
  });
  const { view } = result;
  if (click) view.addEventListener('click', (_event, item) => { if (item?.datum) click(item.datum, view, item); });
  for (const [name, handler] of Object.entries(signals)) view.addSignalListener(name, (_name, value) => handler(value));
  // Vega measures a "container" width again only when the window changes, not when the drawer opens
  let width = el.clientWidth;
  const watcher = new ResizeObserver(() => {
    if (el.clientWidth === width || !el.clientWidth) return;
    width = el.clientWidth;
    dispatchEvent(new Event('resize'));
  });
  watcher.observe(el);
  return { view, stop() { watcher.disconnect(); result.finalize(); } };
}
