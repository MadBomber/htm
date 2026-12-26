// The small card beside a citation or a mark, shown while the pointer or the
// keyboard is on it. One for the whole view.
import { h } from '../ui.js';

export function popover(root) {
  const card = h('div.source-card', { id: 'source-card', role: 'tooltip', hidden: true });
  root.append(card);
  let anchor = null, timer = 0;

  function show(on, content) {
    clearTimeout(timer);
    anchor?.removeAttribute('aria-describedby');
    anchor = on;
    card.replaceChildren(...content);
    card.hidden = false;
    on.setAttribute('aria-describedby', card.id);
    const at = on.getBoundingClientRect(), { width, height } = card.getBoundingClientRect();
    const left = Math.max(8, Math.min(at.left - 12, innerWidth - width - 8));
    // Below, so that the statement above it can still be read
    const below = at.bottom + 8;
    card.style.left = `${left}px`;
    card.style.top = `${below + height < innerHeight - 8 ? below : Math.max(8, at.top - height - 8)}px`;
  }
  function hide() {
    clearTimeout(timer);
    anchor?.removeAttribute('aria-describedby');
    anchor = null;
    card.hidden = true;
  }
  const later = () => { clearTimeout(timer); timer = setTimeout(hide, 120); };
  card.addEventListener('pointerenter', () => clearTimeout(timer));
  card.addEventListener('pointerleave', later);
  const keys = event => { if (event.key === 'Escape' && !card.hidden) { hide(); event.stopPropagation(); } };
  root.addEventListener('keydown', keys);
  // Safari gives a tapped button no focus, so there is no blur to close the card
  root.addEventListener('pointerdown', event => { if (anchor && !anchor.contains(event.target) && !card.contains(event.target)) hide(); });

  return {
    /** Shows content() for el; content gives an array of nodes. With click also when it is clicked or tapped. */
    attach(el, content, { click = false } = {}) {
      el.addEventListener('pointerenter', event => { if (event.pointerType !== 'touch') show(el, content()); });
      el.addEventListener('pointerleave', event => { if (event.pointerType !== 'touch') later(); });
      el.addEventListener('focus', () => { if (el.matches(':focus-visible')) show(el, content()); });
      el.addEventListener('blur', hide);
      if (click) el.addEventListener('click', event => {
        const touched = event.pointerType === 'touch';
        if (touched && anchor === el) hide(); else show(el, content());
      });
      return el;
    },
    hide
  };
}
